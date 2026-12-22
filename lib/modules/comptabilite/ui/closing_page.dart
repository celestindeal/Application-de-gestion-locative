import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../../domain/compta/accounts.dart';
import '../../depenses/ui/expenses_page.dart' show ReasonDialog;
import '../../patrimoine/models/building.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../comptabilite_providers.dart';
import '../logic/bank_match.dart';
import '../logic/closing_checks.dart';
import '../logic/fiscal_build.dart';
import '../logic/ledger_build.dart';
import '../logic/ledger_reports.dart';
import '../models/fiscal_closing.dart';
import '../models/journal_entry.dart';
import 'ledger_page.dart' show IssueList;

/// Assistant de clôture : les dix étapes du cahier des charges, sur une page.
class ClosingPage extends ConsumerWidget {
  const ClosingPage({super.key, required this.companyId});
  final String companyId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ledger = ref.watch(ledgerProvider(companyId));
    final crumbs = [('Comptabilité', '/comptabilite/$companyId')];
    if (ledger == null) {
      return PageScaffold(
        title: 'Clôture',
        breadcrumbs: crumbs,
        body: const AppLoading(),
      );
    }
    final s = ledger.sources;
    final endMonth = s.company.fiscalYearEndMonth;
    var year = fiscalYearOf(s.book.startDate, endMonth);
    while (ledger.build.closedYears.contains(year)) {
      year++;
    }
    final title = "Clôture de l'exercice $year";
    final closing = s.closings
        .where((c) => c.companyId == companyId && c.year == year)
        .firstOrNull;
    final repo = ref.read(closingRepositoryProvider);
    if (closing == null) {
      return PageScaffold(
        title: title,
        breadcrumbs: crumbs,
        body: EmptyState(
          icon: AppIcons.simulation,
          title: "Préparer l'exercice $year",
          message:
              "L'application propose les régularisations et les "
              "amortissements, puis vérifie tout. Rien n'est définitif avant "
              'la dernière étape.',
          action: FilledButton(
            onPressed: () =>
                repo.save(FiscalClosing(companyId: companyId, year: year)),
            child: const Text('Commencer'),
          ),
        ),
      );
    }
    final end = fiscalYearEnd(year, endMonth);
    final checks = closingChecks(s, ledger.build, year);
    final entries = yearEntries(s, ledger.build, year);
    final result = summarize(entries).total;
    final fiscal = fiscalYears(s, ledger.build, year).lastOrNull;
    final unavailable = closingUnavailable(s, ledger.build, year);
    final items = ledger.build.items.where((i) => i.year == year).toList();
    final blocking = checks.where((c) => c.blocking).length;
    Widget issues(int step) {
      final l = checks.where((c) => closingStep(c) == step).toList();
      return l.isEmpty
          ? const SizedBox.shrink()
          : IssueList(ledger: ledger, issues: l);
    }

    Widget adjustments(List<AdjustmentKind> kinds) => _Adjustments(
      closing: closing,
      kinds: kinds,
      items: items.where((i) => kinds.contains(i.kind)).toList(),
    );
    AppSection step(int n, String title, List<Widget> children) => AppSection(
      title: '$n. $title',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
    Widget ok(int step, String text) =>
        checks.any((c) => closingStep(c) == step)
        ? const SizedBox.shrink()
        : AppNotice(text, tone: AppTone.ok);
    final depreciation = entries.where((e) => e.origin == EntryOrigin.dotation);
    final loans = auxiliaryBalances(entries, Accounts.loan);
    final bank = trialBalance(entries)
        .where((x) => x.account == Accounts.bank)
        .firstOrNull;
    final imported = statementBalance(
      s.bankLines.where((l) => l.companyId == companyId),
      end,
    );
    return PageScaffold(
      title: title,
      breadcrumbs: crumbs,
      primary: PrimaryAction(
        label: 'Clôturer $year',
        icon: AppIcons.check,
        onPressed: unavailable != null || checks.isNotEmpty
            ? null
            : () => showDialog<void>(
                context: context,
                barrierDismissible: false,
                builder: (_) => _CloseDialog(companyId: companyId, year: year),
              ),
      ),
      body: PageContent(
        spacing: context.sectionGap,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MetricsLine([
                Metric('Loyers et charges', moneyShort(result.incomeCents)),
                Metric(
                  'Dépenses et intérêts',
                  moneyShort(result.expenseCents + result.interestCents),
                ),
                Metric('Amortissements', moneyShort(result.depreciationCents)),
                Metric(
                  'Résultat comptable',
                  moneyShort(result.resultCents),
                  caption: blocking == 0
                      ? null
                      : '$blocking point(s) bloquant(s)',
                ),
              ]),
              const SizedBox(height: AppSpace.s),
              if (unavailable != null) AppNotice(unavailable),
            ],
          ),
          step(1, 'Dépenses', [
            issues(1),
            ok(1, 'Aucune dépense à compléter, en double ou manquante.'),
          ]),
          step(2, 'Banque et prêts', [
            for (final (i, l) in s.loans.where((l) => belongs(l, s)).indexed)
              AppListRow(
                first: i == 0,
                icon: AppIcons.loan,
                title: l.label,
                subtitle:
                    'Comptabilité : ${Money.format(-(loans[l.id]?.cents ?? 0))}',
                trailing: AmountText(
                  closing.loanBalances[l.id] == null
                      ? 'À saisir'
                      : Money.format(closing.loanBalances[l.id]!),
                ),
                onTap: () async {
                  final v = await _askAmount(
                    context,
                    'Capital restant dû au ${Dates.day(end)}',
                    "D'après l'attestation ou le tableau de la banque.",
                    closing.loanBalances[l.id],
                  );
                  if (v == null) return;
                  await repo.save(
                    closing.copyWith(
                      loanBalances: {...closing.loanBalances, l.id: v},
                    ),
                  );
                },
              ),
            if (bank != null)
              AppListRow(
                icon: AppIcons.bankCard,
                title: 'Compte bancaire',
                subtitle:
                    'Comptabilité : ${Money.format(bank.balanceCents)}'
                    '${imported == null ? '' : ' · Relevé importé : ${Money.format(imported)}'}',
                trailing: AmountText(
                  closing.bankCents == null
                      ? 'À saisir'
                      : Money.format(closing.bankCents!),
                ),
                onTap: () async {
                  final v = await _askAmount(
                    context,
                    'Solde au ${Dates.day(end)}',
                    "D'après le relevé bancaire.",
                    closing.bankCents ?? imported,
                  );
                  if (v == null) return;
                  await repo.save(closing.copyWith(bankCents: () => v));
                },
              ),
            issues(2),
            ok(2, 'La comptabilité et la banque sont d’accord.'),
          ]),
          step(3, 'Factures non payées', [
            adjustments(const [AdjustmentKind.factureARecevoir]),
          ]),
          step(4, "Dépenses qui couvrent l'année suivante", [
            adjustments(const [AdjustmentKind.chargeAvance]),
          ]),
          step(5, 'Loyers et dépôts', [
            if (s.book.isSci)
              const AppHint(
                'En SCI, les loyers sont déjà comptés quand ils sont dus.',
              ),
            adjustments(const [
              AdjustmentKind.loyerDu,
              AdjustmentKind.loyerAvance,
            ]),
            issues(5),
          ]),
          step(6, 'Intérêts courus', [
            adjustments(const [AdjustmentKind.interetsCourus]),
          ]),
          step(7, 'Amortissements', [
            for (final (i, e) in depreciation.indexed)
              AppListRow(
                first: i == 0,
                icon: AppIcons.building,
                title: e.label,
                trailing: AmountText(Money.format(e.debitCents)),
                onTap: () => context.go(
                  '/comptabilite/$companyId/immobilisations/'
                  '${e.originId.split(':').first}',
                ),
              ),
            if (depreciation.isEmpty)
              const AppHint('Aucun amortissement cette année.'),
            issues(7),
          ]),
          step(8, 'Résultat fiscal', [
            if (ledger.build.sciYears[year] case final tax?)
              AppListRow(
                first: true,
                icon: AppIcons.simulation,
                title: tax.result.newDeficitCents > 0
                    ? 'Déficit à reporter'
                    : 'Impôt sur les sociétés',
                subtitle: 'Voir le calcul et la déclaration',
                trailing: AmountText(
                  Money.format(
                    tax.result.newDeficitCents > 0
                        ? tax.result.newDeficitCents
                        : tax.result.taxCents,
                  ),
                ),
                onTap: () =>
                    context.go('/comptabilite/$companyId/fiscal?annee=$year'),
              ),
            if (fiscal != null)
              AppListRow(
                first: true,
                icon: AppIcons.simulation,
                title: fiscal.result.newDeficitCents > 0
                    ? 'Déficit à reporter'
                    : 'Bénéfice imposable',
                subtitle: 'Voir le calcul et la déclaration',
                trailing: AmountText(
                  Money.format(
                    fiscal.result.newDeficitCents > 0
                        ? fiscal.result.newDeficitCents
                        : fiscal.result.taxableCents,
                  ),
                ),
                onTap: () =>
                    context.go('/comptabilite/$companyId/fiscal?annee=$year'),
              ),
            issues(8),
          ]),
          step(9, 'Derniers contrôles', [
            AppCheck(
              title: "J'ai relu les règles fiscales de $year",
              subtitle:
                  'Taux, plafonds et comptes, avec votre comptable ou les '
                  'textes officiels.',
              value: closing.rulesCheckedOn != null,
              onChanged: (v) => repo.save(
                closing.copyWith(
                  rulesCheckedOn: () =>
                      v ? DateUtils.dateOnly(DateTime.now()) : null,
                ),
              ),
            ),
            issues(9),
          ]),
          step(10, 'Clôture', [
            AppHint(
              'Les écritures reçoivent leur numéro définitif et $year est '
              'verrouillé pour toujours. Les soldes passent au '
              '${Dates.day(DateTime(end.year, end.month, end.day + 1))} et les '
              'régularisations des étapes 3 à 6 sont reprises en sens inverse.',
            ),
          ]),
        ],
      ),
    );
  }
}

/// Étape de l'assistant où un contrôle se règle.
int closingStep(LedgerIssue i) {
  bool any(List<String> p) => p.any(i.id.startsWith);
  if (any(['attestation:', 'releve', 'echeances:', 'capital:'])) return 2;
  if (any(['loyer', 'nu:', 'depot'])) return 5;
  if (any(['amortir:', 'immo', 'amortissements:', 'chantier:', 'dotation:'])) {
    return 7;
  }
  if (any(['fiscal:', 'affectation:'])) return 8;
  if (any([
        'a-completer',
        'depense:',
        'anterieure:',
        'dette:',
        'assurance:',
        'justificatifs:',
        'perso:',
      ]) ||
      // Doublons et charges manquantes : identifiants calculés.
      Uuid.isValidUUID(fromString: i.id)) {
    return 1;
  }
  return 9;
}

Future<int?> _askAmount(
  BuildContext context,
  String title,
  String hint,
  int? initial,
) => showDialog<int>(
  context: context,
  builder: (_) => _AmountDialog(title: title, hint: hint, initial: initial),
);

class _AmountDialog extends StatefulWidget {
  const _AmountDialog({required this.title, required this.hint, this.initial});
  final String title;
  final String hint;
  final int? initial;

  @override
  State<_AmountDialog> createState() => _AmountDialogState();
}

class _AmountDialogState extends State<_AmountDialog> {
  late final _amount = TextEditingController(
    text: widget.initial == null ? '' : Money.toInput(widget.initial!),
  );

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final value = Money.parse(_amount.text);
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: AppSize.reading,
        child: AppTextField(
          controller: _amount,
          label: 'Montant',
          suffixText: '€',
          helper: widget.hint,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: value == null ? null : () => Navigator.pop(context, value),
          child: const Text('Garder'),
        ),
      ],
    );
  }
}

/// Régularisations proposées, à garder ou à écarter.
class _Adjustments extends ConsumerWidget {
  const _Adjustments({
    required this.closing,
    required this.kinds,
    required this.items,
  });
  final FiscalClosing closing;
  final List<AdjustmentKind> kinds;
  final List<ClosingItem> items;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(closingRepositoryProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (n, i) in items.indexed)
          AppListRow(
            first: n == 0,
            icon: i.excludedReason == null ? AppIcons.done : AppIcons.todo,
            title: i.title,
            subtitle: i.excludedReason == null
                ? '${i.detail} · ${adjustmentEffect(i.kind)}'
                : 'Écartée : ${i.excludedReason}',
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AmountText(Money.format(i.amountCents)),
                AppMenuButton<String>(
                  items: [
                    if (i.isManual)
                      AppMenuItem(
                        value: 'supprimer',
                        icon: AppIcons.delete,
                        label: 'Supprimer',
                      )
                    else if (i.excludedReason == null)
                      AppMenuItem(
                        value: 'ecarter',
                        icon: AppIcons.close,
                        label: 'Écarter…',
                      )
                    else
                      AppMenuItem(
                        value: 'garder',
                        icon: AppIcons.undo,
                        label: 'Reprendre',
                      ),
                  ],
                  onSelected: (v) async {
                    final excluded = {...closing.excluded};
                    switch (v) {
                      case 'supprimer':
                        await repo.save(
                          closing.copyWith(
                            extra: [
                              for (final x in closing.extra)
                                if (i.key != 'manuel:${x.id}') x,
                            ],
                          ),
                        );
                        return;
                      case 'ecarter':
                        final reason = await showDialog<String>(
                          context: context,
                          builder: (_) =>
                              ReasonDialog(title: i.title, label: 'Motif'),
                        );
                        if (reason == null || reason.isEmpty) return;
                        excluded[i.key] = reason;
                      case 'garder':
                        excluded.remove(i.key);
                    }
                    await repo.save(closing.copyWith(excluded: excluded));
                  },
                ),
              ],
            ),
          ),
        if (items.isEmpty) const AppHint('Rien à régulariser.'),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () async {
              final x = await showDialog<ManualAdjustment>(
                context: context,
                builder: (_) => _AdjustmentDialog(
                  companyId: closing.companyId,
                  kinds: kinds,
                ),
              );
              if (x == null) return;
              await repo.save(closing.copyWith(extra: [...closing.extra, x]));
            },
            icon: const Icon(AppIcons.add),
            label: const Text('Ajouter'),
          ),
        ),
      ],
    );
  }
}

class _AdjustmentDialog extends ConsumerStatefulWidget {
  const _AdjustmentDialog({required this.companyId, required this.kinds});
  final String companyId;
  final List<AdjustmentKind> kinds;

  @override
  ConsumerState<_AdjustmentDialog> createState() => _AdjustmentDialogState();
}

class _AdjustmentDialogState extends ConsumerState<_AdjustmentDialog> {
  final _label = TextEditingController();
  final _amount = TextEditingController();
  late AdjustmentKind _kind = widget.kinds.first;
  late String _account = _accounts.first.number;
  String? _buildingId;

  List<Account> get _accounts {
    final sci = ref.read(bookProvider(widget.companyId))?.isSci ?? false;
    final prefix = switch (_kind) {
      AdjustmentKind.loyerDu || AdjustmentKind.loyerAvance => '706',
      AdjustmentKind.interetsCourus => Accounts.interest,
      _ => '6',
    };
    return [
      for (final a in Accounts.all)
        if (a.number.startsWith(prefix) &&
            Accounts.isAllowed(a.number, sci: sci) &&
            !a.number.startsWith('68') &&
            !a.number.startsWith('69'))
          a,
    ];
  }

  @override
  void dispose() {
    _label.dispose();
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cents = Money.parse(_amount.text) ?? 0;
    final buildings = [
      for (final b in ref.watch(buildingsProvider).value ?? const <Building>[])
        if (b.companyId == widget.companyId && !b.isProject) b,
    ];
    return AlertDialog(
      title: Text(widget.kinds.length == 1 ? _kind.label : 'Régularisation'),
      content: SizedBox(
        width: AppSize.reading,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.kinds.length > 1)
                AppDropdown<AdjustmentKind>(
                  label: 'Type',
                  value: _kind,
                  items: {for (final k in widget.kinds) k: k.label},
                  onChanged: (v) => setState(() {
                    _kind = v!;
                    _account = _accounts.first.number;
                  }),
                ),
              AppTextField(
                controller: _label,
                label: 'Libellé',
                onChanged: (_) => setState(() {}),
              ),
              AppTextField(
                controller: _amount,
                label: 'Montant',
                suffixText: '€',
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) => setState(() {}),
              ),
              AppDropdown<String>(
                key: ValueKey(_kind),
                label: 'Compte',
                value: _account,
                items: {
                  for (final a in _accounts) a.number: '${a.number} ${a.label}',
                },
                onChanged: (v) => setState(() => _account = v!),
              ),
              AppDropdown<String?>(
                label: 'Bien',
                value: _buildingId,
                items: {
                  null: 'Frais généraux',
                  for (final b in buildings) b.id: b.name,
                },
                onChanged: (v) => setState(() => _buildingId = v),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: cents <= 0 || _label.text.trim().isEmpty
              ? null
              : () => Navigator.pop(
                  context,
                  ManualAdjustment(
                    id: const Uuid().v4(),
                    kind: _kind,
                    label: _label.text.trim(),
                    account: _account,
                    amountCents: cents,
                    buildingId: _buildingId,
                  ),
                ),
          child: const Text('Ajouter'),
        ),
      ],
    );
  }
}

class _CloseDialog extends ConsumerStatefulWidget {
  const _CloseDialog({required this.companyId, required this.year});
  final String companyId;
  final int year;

  @override
  ConsumerState<_CloseDialog> createState() => _CloseDialogState();
}

class _CloseDialogState extends ConsumerState<_CloseDialog> {
  bool _busy = false;
  bool _sure = false;
  (int, int)? _progress;
  String? _error;

  Future<void> _run() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(ledgerServiceProvider)
          .close(
            widget.companyId,
            widget.year,
            onProgress: (done, total) {
              if (mounted) setState(() => _progress = (done, total));
            },
          );
      if (!mounted) return;
      showMessage(context, 'Exercice ${widget.year} clos');
      final router = GoRouter.of(context);
      Navigator.pop(context);
      router.go('/comptabilite/${widget.companyId}');
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: Text("Clôturer l'exercice ${widget.year} ?"),
      content: SizedBox(
        width: AppSize.reading,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              "Un exercice clos ne se rouvre pas. Une erreur se corrigera sur "
              "l'exercice suivant.",
            ),
            AppCheck(
              title: "J'ai compris, la clôture est définitive",
              value: _sure,
              onChanged: (v) {
                if (!_busy) setState(() => _sure = v);
              },
            ),
            if (_progress case (final done, final total))
              AppHint('Validation : $done sur $total'),
            if (_error != null) AppIssue(_error!, blocking: true),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Fermer'),
        ),
        FilledButton(
          onPressed: _busy || !_sure ? null : _run,
          child: Text(_busy ? 'Clôture…' : 'Clôturer'),
        ),
      ],
    ),
  );
}
