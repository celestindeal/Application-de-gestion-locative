import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../comptabilite/comptabilite_providers.dart';
import '../../comptabilite/logic/ledger_build.dart';
import '../../comptabilite/models/accounting_book.dart';
import '../../comptabilite/models/journal_entry.dart';
import '../../comptabilite/ui/book_pages.dart' show PasteDialog;
import '../../depenses/depenses_providers.dart';
import '../../depenses/models/expense.dart';
import '../../depenses/models/expense_category.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../../societes/models/company.dart';
import '../financement_providers.dart';
import '../loan_tracking.dart';
import '../models/loan.dart';
import '../models/loan_operation.dart';

/// Ce qui a réellement été prélevé ou débloqué sur le prêt.
class LoanOperationsSection extends ConsumerWidget {
  const LoanOperationsSection({super.key, required this.loan});
  final Loan loan;

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref, {
    LoanOperation? operation,
    LoanOperationKind kind = LoanOperationKind.echeance,
    List<Expense> expenses = const [],
  }) async {
    final result = await showDialog<LoanOperation>(
      context: context,
      builder: (_) => _OperationDialog(
        loan: loan,
        operation: operation,
        kind: operation?.kind ?? kind,
        expenses: expenses,
      ),
    );
    if (result == null) return;
    final repo = ref.read(loanOperationRepositoryProvider);
    // Changement de mois : l'échéance change d'identifiant.
    if (operation != null && operation.id != result.id) {
      await repo.delete(operation.id);
    }
    await repo.save(result);
  }

  Future<void> _paste(BuildContext context, WidgetRef ref) async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => const PasteDialog(
        title: 'Tableau de la banque',
        hint:
            'Copiez le tableau d’amortissement avec sa ligne de titres : Date, '
            'Capital, Intérêts, Assurance. Il remplace le calcul pour les '
            'échéances prévues.',
      ),
    );
    if (text == null || !context.mounted) return;
    try {
      final rows = parseBankSchedule(text);
      await ref.read(loanRepositoryProvider).save(loan.withSchedule(rows));
      if (context.mounted) {
        showMessage(context, '${rows.length} échéances lues');
      }
    } on FormatException catch (e) {
      if (context.mounted) showMessage(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final companyId =
        loan.companyId ??
        (loan.buildingId == null
            ? null
            : ref.watch(buildingProvider(loan.buildingId!))?.companyId) ??
        Company.personalId;
    final book = ref.watch(bookProvider(companyId));
    final today = DateUtils.dateOnly(DateTime.now());
    final from = book?.startDate ?? DateTime(today.year);
    final expenses = (ref.watch(expensesProvider).value ?? const <Expense>[])
        .where((e) => e.companyId == companyId && !e.isCancelled)
        .toList();
    final all =
        (ref.watch(loanOperationsProvider).value ?? const <LoanOperation>[])
            .where((o) => o.loanId == loan.id)
            .toList();
    final insured = {
      for (final e in expenses)
        if (e.lines.any(
          (l) =>
              l.category == ExpenseCategory.assuranceEmprunteur &&
              (l.buildingId == null || l.buildingId == loan.buildingId),
        ))
          e.effectiveDate.year * 12 + e.effectiveDate.month,
    };
    final pending = pendingInstallments(
      loan,
      all,
      from: from,
      until: today,
      withoutInsurance: insured,
    );
    final locked = {
      for (final e in activeEntries(
        ref.watch(validatedEntriesProvider).value ?? const <JournalEntry>[],
      ))
        if (e.origin == EntryOrigin.emprunt) e.originId,
    };
    // Capital réel : solde de départ, ou déblocages enregistrés.
    final opening = [
      for (final l in book?.opening ?? const <OpeningLine>[])
        if (l.loanId == loan.id && l.account == '164000')
          l.creditCents - l.debitCents,
    ];
    final known = opening.isNotEmpty || all.any((o) => o.isDrawdown);
    final real = realRemaining(
      opening.fold(0, (s, c) => s + c),
      all,
      from: from,
      at: today,
    );
    // Comparer n'a de sens qu'une fois les échéances passées confirmées.
    final gap = pending.isEmpty ? real - loan.remainingAt(today) : 0;
    final shown = all.reversed.toList();
    return AppSection(
      title: 'Échéances réelles',
      trailing: AppMenuButton<String>(
        items: [
          AppMenuItem(
            value: 'echeance',
            icon: AppIcons.add,
            label: 'Ajouter une échéance',
          ),
          AppMenuItem(
            value: 'deblocage',
            icon: AppIcons.bankCard,
            label: 'Ajouter un déblocage',
          ),
          AppMenuItem(
            value: 'tableau',
            icon: AppIcons.upload,
            label: 'Coller le tableau de la banque',
          ),
        ],
        onSelected: (v) => switch (v) {
          'tableau' => _paste(context, ref),
          'deblocage' => _edit(
            context,
            ref,
            kind: LoanOperationKind.deblocage,
            expenses: expenses,
          ),
          _ => _edit(context, ref),
        },
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppHint(
            'Seul ce qui a vraiment été prélevé compte en comptabilité, même '
            "si cela s'écarte du tableau.",
          ),
          if (known)
            AppNotice(
              'Capital restant dû réel : ${Money.format(real)}.'
              '${gap == 0 ? '' : ' Écart de ${Money.format(gap.abs())} avec le '
                        'tableau : à vérifier avec la banque.'}',
              tone: gap == 0 ? AppTone.ok : AppTone.warn,
            ),
          if (pending.isNotEmpty) ...[
            const SizedBox(height: AppSpace.s),
            AppNotice(
              '${pending.length} échéance${pending.length > 1 ? 's' : ''} '
              'prévue${pending.length > 1 ? 's' : ''} depuis le '
              '${Dates.day(pending.first.date)}. Conformes à votre relevé ?',
              action: TextButton(
                onPressed: () async {
                  final repo = ref.read(loanOperationRepositoryProvider);
                  for (final o in pending) {
                    await repo.save(o);
                  }
                },
                child: Text('Confirmer (${pending.length})'),
              ),
            ),
          ],
          const SizedBox(height: AppSpace.s),
          for (final (i, o) in shown.indexed)
            AppListRow(
              first: i == 0,
              icon: o.isDrawdown ? AppIcons.bankCard : AppIcons.date,
              title:
                  '${o.kind.label} du ${Dates.day(o.date)}'
                  '${locked.contains(o.id) ? ' · comptabilisée' : ''}',
              subtitle: o.isDrawdown
                  ? o.expenseIds.isEmpty
                        ? 'Fonds versés'
                        : '${o.expenseIds.length} facture(s) présentée(s)'
                  : [
                      'intérêts ${Money.format(o.interestCents)}',
                      if (o.principalCents > 0)
                        'capital ${Money.format(o.principalCents)}',
                      if (o.insuranceCents > 0)
                        'assurance ${Money.format(o.insuranceCents)}',
                      if (o.capitalizedCents > 0)
                        'reportés ${Money.format(o.capitalizedCents)}',
                    ].join(' · '),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AmountText(Money.format(o.paidCents)),
                  if (!locked.contains(o.id))
                    IconButton(
                      tooltip: 'Retirer',
                      icon: const Icon(AppIcons.close),
                      onPressed: () => ref
                          .read(loanOperationRepositoryProvider)
                          .delete(o.id),
                    ),
                ],
              ),
              onTap: locked.contains(o.id)
                  ? null
                  : () => _edit(context, ref, operation: o, expenses: expenses),
            ),
        ],
      ),
    );
  }
}

class _OperationDialog extends StatefulWidget {
  const _OperationDialog({
    required this.loan,
    required this.kind,
    required this.expenses,
    this.operation,
  });
  final Loan loan;
  final LoanOperationKind kind;
  final LoanOperation? operation;
  final List<Expense> expenses;

  @override
  State<_OperationDialog> createState() => _OperationDialogState();
}

class _OperationDialogState extends State<_OperationDialog> {
  late DateTime _date =
      widget.operation?.date ?? DateUtils.dateOnly(DateTime.now());
  static String _text(int? cents) =>
      cents == null || cents == 0 ? '' : Money.toInput(cents);
  late final _principal = TextEditingController(
    text: _text(widget.operation?.principalCents),
  );
  late final _interest = TextEditingController(
    text: _text(widget.operation?.interestCents),
  );
  late final _insurance = TextEditingController(
    text: _text(widget.operation?.insuranceCents),
  );
  late final _fees = TextEditingController(
    text: _text(widget.operation?.feesCents),
  );
  late final _capitalized = TextEditingController(
    text: _text(widget.operation?.capitalizedCents),
  );
  late final _expenses = {...?widget.operation?.expenseIds};
  String? _error;

  bool get _drawdown => widget.kind == LoanOperationKind.deblocage;

  @override
  void dispose() {
    for (final c in [_principal, _interest, _insurance, _fees, _capitalized]) {
      c.dispose();
    }
    super.dispose();
  }

  void _done() {
    int cents(TextEditingController c) => Money.parse(c.text) ?? 0;
    final o = LoanOperation(
      id: _drawdown
          ? widget.operation?.id ?? const Uuid().v4()
          : LoanOperation.monthId(widget.loan.id, _date),
      loanId: widget.loan.id,
      kind: widget.kind,
      date: _date,
      principalCents: cents(_principal),
      interestCents: _drawdown ? 0 : cents(_interest),
      insuranceCents: _drawdown ? 0 : cents(_insurance),
      feesCents: _drawdown ? 0 : cents(_fees),
      capitalizedCents: _drawdown ? 0 : cents(_capitalized),
      expenseIds: _expenses.toList(),
      notes: widget.operation?.notes ?? '',
      createdAt: widget.operation?.createdAt,
    );
    if (o.paidCents + o.capitalizedCents == 0) {
      setState(() => _error = 'Indiquez au moins un montant.');
      return;
    }
    Navigator.pop(context, o);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.kind.label),
    content: SizedBox(
      width: AppSize.reading,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DateField(
              label: 'Date',
              value: _date,
              onChanged: (d) => setState(() => _date = d ?? _date),
            ),
            MoneyField(
              controller: _principal,
              label: _drawdown ? 'Montant versé' : 'Capital remboursé',
            ),
            if (!_drawdown) ...[
              MoneyField(controller: _interest, label: 'Intérêts'),
              MoneyField(controller: _insurance, label: 'Assurance'),
              MoneyField(controller: _fees, label: 'Frais'),
              MoneyField(
                controller: _capitalized,
                label: 'Intérêts reportés (différé total)',
              ),
            ] else if (widget.expenses.isNotEmpty) ...[
              const SectionTitle('Factures présentées à la banque'),
              for (final e in widget.expenses)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _expenses.contains(e.id),
                  title: Text('${e.title} · ${Money.format(e.totalCents)}'),
                  subtitle: Text(
                    [
                      Dates.day(e.effectiveDate),
                      e.loanClaim,
                    ].where((s) => s.isNotEmpty).join(' · '),
                  ),
                  onChanged: (v) => setState(
                    () => v == true
                        ? _expenses.add(e.id)
                        : _expenses.remove(e.id),
                  ),
                ),
            ],
            if (_error != null) AppIssue(_error!, blocking: true),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(onPressed: _done, child: const Text('Garder')),
    ],
  );
}
