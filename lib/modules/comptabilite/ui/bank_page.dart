import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../depenses/depenses_providers.dart';
import '../../depenses/models/expense.dart';
import '../../depenses/ui/expense_links.dart';
import '../../depenses/ui/expenses_page.dart' show ReasonDialog;
import '../../financement/financement_providers.dart';
import '../../financement/models/loan_operation.dart';
import '../comptabilite_providers.dart';
import '../logic/bank_match.dart';
import '../models/bank_line.dart';

/// Rapprochement des relevés : ce que dit la banque face à ce qui est saisi.
class BankPage extends ConsumerStatefulWidget {
  const BankPage({super.key, required this.companyId});
  final String companyId;

  @override
  ConsumerState<BankPage> createState() => _BankPageState();
}

class _BankPageState extends ConsumerState<BankPage> {
  bool _showDone = false;
  bool _busy = false;

  String get _base => '/comptabilite/${widget.companyId}';

  /// Relie la ligne, et note au passage ce que la banque confirme : dépense
  /// payée, échéance de prêt prélevée.
  Future<void> _link(BankLine line, List<BankCandidate> chosen) async {
    final expenses = ref.read(expenseRepositoryProvider);
    final operations = ref.read(loanOperationRepositoryProvider);
    final lines = ref.read(bankLineRepositoryProvider);
    for (final c in chosen) {
      if (c.unpaid) {
        final e = await expenses.getById(c.link.id);
        if (e == null) continue;
        final paid = e.copyWith(
          paymentDate: line.date,
          payer: PayerKind.entite,
          payerName: '',
        );
        await expenses.save(
          paid.state == ExpenseState.aCompleter && paid.isComplete
              ? paid.copyWith(state: ExpenseState.validee)
              : paid,
        );
      }
      if (c.installment case final o?) {
        final sameMonth =
            o.date.year == line.date.year && o.date.month == line.date.month;
        await operations.save(
          LoanOperation(
            id: o.id,
            loanId: o.loanId,
            date: sameMonth ? line.date : o.date,
            principalCents: o.principalCents,
            interestCents: o.interestCents,
            insuranceCents: o.insuranceCents,
          ),
        );
      }
    }
    await lines.save(line.copyWith(links: [for (final c in chosen) c.link]));
  }

  Future<void> _confirmAll(Map<BankLine, BankCandidate> proposals) async {
    setState(() => _busy = true);
    try {
      for (final p in proposals.entries) {
        await _link(p.key, [p.value]);
      }
      if (mounted) {
        showMessage(context, '${proposals.length} ligne(s) rapprochée(s)');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(BankLine line, List<BankCandidate> candidates) async {
    final choice = await showDialog<_Choice>(
      context: context,
      builder: (_) => _MatchDialog(line: line, candidates: candidates),
    );
    if (choice == null || !mounted) return;
    final repo = ref.read(bankLineRepositoryProvider);
    switch (choice) {
      case _Linked(:final candidates):
        await _link(line, candidates);
      case _NewExpense():
        context.go(
          expenseFormUrl(bankLineId: line.id, returnTo: '$_base/releve'),
        );
      case _Ignored():
        final reason = await showDialog<String>(
          context: context,
          builder: (_) => const ReasonDialog(
            title: 'Laisser cette ligne de côté',
            label: 'Motif',
            initial: 'Ne concerne pas la location',
          ),
        );
        if (reason == null || reason.isEmpty) return;
        await repo.save(line.copyWith(ignoredReason: reason, links: const []));
      case _Unlinked():
        await repo.save(line.copyWith(links: const [], ignoredReason: ''));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ledger = ref.watch(ledgerProvider(widget.companyId));
    final crumbs = [('Comptabilité', _base)];
    if (ledger == null) {
      return PageScaffold(
        title: 'Relevés bancaires',
        breadcrumbs: crumbs,
        body: const AppLoading(),
      );
    }
    final s = ledger.sources;
    final lines =
        s.bankLines.where((l) => l.companyId == widget.companyId).toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    final import = PrimaryAction(
      label: 'Importer un relevé',
      icon: AppIcons.upload,
      onPressed: () => context.go('$_base/releve/import'),
    );
    if (lines.isEmpty) {
      return PageScaffold(
        title: 'Relevés bancaires',
        breadcrumbs: crumbs,
        primary: import,
        body: const EmptyState(
          icon: AppIcons.bankCard,
          title: 'Aucun relevé importé',
          message:
              'Sur le site de votre banque, téléchargez la liste des '
              "opérations (CSV ou OFX). L'application la compare à ce que vous "
              'avez saisi et montre les oublis.',
        ),
      );
    }
    final candidates = bankCandidates(s);
    final review = reviewBank(lines, candidates);
    final free = [
      for (final c in candidates)
        if (!lines.any((l) => !l.isIgnored && l.links.contains(c.link))) c,
    ];
    final done = lines
        .where((l) => l.isIgnored || review.linked.containsKey(l))
        .toList();
    Widget row(BankLine l, int i, {String? subtitle, bool warn = false}) =>
        AppListRow(
          first: i == 0,
          icon: l.amountCents < 0 ? AppIcons.charges : AppIcons.letting,
          title: l.label.isEmpty ? 'Sans libellé' : l.label,
          subtitle: [Dates.day(l.date), ?subtitle].join(' · '),
          subtitleTone: warn ? AppTone.warn : AppTone.neutral,
          trailing: AmountText(Money.format(l.amountCents)),
          onTap: _busy ? null : () => _open(l, free),
        );
    Widget section(String title, String hint, List<Widget> rows) => AppSection(
      title: title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [AppHint(hint), ...rows],
      ),
    );
    return PageScaffold(
      title: 'Relevés bancaires',
      breadcrumbs: crumbs,
      primary: import,
      body: PageContent(
        spacing: context.sectionGap,
        children: [
          MetricsLine([
            Metric('Lignes', '${lines.length}'),
            Metric('Rapprochées', '${done.length}'),
            Metric('À voir', '${review.openCount}'),
            Metric('Absentes du relevé', '${review.missing.length}'),
          ]),
          if (review.openCount == 0 && review.missing.isEmpty)
            AppNotice(
              'Le relevé et vos saisies sont d’accord, du '
              '${Dates.day(lines.last.date)} au ${Dates.day(lines.first.date)}.',
              tone: AppTone.ok,
            ),
          if (review.proposals.isNotEmpty)
            section(
              'Correspondances trouvées',
              'Même montant, à quelques jours près. Une dépense non payée sera '
                  'notée payée, une échéance prévue sera notée prélevée.',
              [
                for (final (i, p) in review.proposals.entries.indexed)
                  row(
                    p.key,
                    i,
                    subtitle:
                        '${p.value.title}, ${Dates.day(p.value.date)}'
                        '${p.value.unpaid ? ' (pas encore payée)' : ''}',
                  ),
                const SizedBox(height: AppSpace.s),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _confirmAll(review.proposals),
                    icon: const Icon(AppIcons.check),
                    label: Text(
                      review.proposals.length == 1
                          ? 'Confirmer'
                          : 'Confirmer les ${review.proposals.length}',
                    ),
                  ),
                ),
              ],
            ),
          if (review.broken.isNotEmpty)
            section('À revoir', 'La saisie a changé depuis le rapprochement.', [
              for (final (i, l) in review.broken.indexed)
                row(l, i, subtitle: 'ne correspond plus', warn: true),
            ]),
          if (review.todo.isNotEmpty)
            section(
              'Sur le relevé, pas dans vos saisies',
              'Touchez une ligne pour choisir ce qui lui correspond, créer la '
                  'dépense, ou la laisser de côté.',
              [for (final (i, l) in review.todo.indexed) row(l, i)],
            ),
          if (review.missing.isNotEmpty)
            section(
              'Dans vos saisies, pas sur le relevé',
              'Une date ou un montant est peut-être faux, ou le paiement est '
                  'passé par un autre compte.',
              [
                for (final (i, c) in review.missing.indexed)
                  AppListRow(
                    first: i == 0,
                    icon: AppIcons.warning,
                    title: c.title,
                    subtitle: Dates.day(c.date),
                    trailing: AmountText(Money.format(c.cents)),
                    onTap: () => context.go(c.route),
                  ),
              ],
            ),
          if (done.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() => _showDone = !_showDone),
                child: Text(
                  _showDone
                      ? 'Masquer les lignes traitées'
                      : 'Voir les ${done.length} lignes traitées',
                ),
              ),
            ),
          if (_showDone)
            Column(
              children: [
                for (final (i, l) in done.indexed)
                  row(
                    l,
                    i,
                    subtitle: l.isIgnored
                        ? 'de côté : ${l.ignoredReason}'
                        : review.linked[l]!.map((c) => c.title).join(', '),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

sealed class _Choice {
  const _Choice();
}

class _Linked extends _Choice {
  const _Linked(this.candidates);
  final List<BankCandidate> candidates;
}

class _NewExpense extends _Choice {
  const _NewExpense();
}

class _Ignored extends _Choice {
  const _Ignored();
}

class _Unlinked extends _Choice {
  const _Unlinked();
}

/// Choix de ce qui correspond à une ligne : un élément, ou plusieurs dont la
/// somme fait le montant (loyer et dépôt dans le même virement).
class _MatchDialog extends StatefulWidget {
  const _MatchDialog({required this.line, required this.candidates});
  final BankLine line;
  final List<BankCandidate> candidates;

  @override
  State<_MatchDialog> createState() => _MatchDialogState();
}

class _MatchDialogState extends State<_MatchDialog> {
  final _chosen = <BankCandidate>{};

  @override
  Widget build(BuildContext context) {
    final l = widget.line;
    final done = l.isIgnored || l.links.isNotEmpty;
    int distance(BankCandidate c) =>
        (c.cents == l.amountCents ? 0 : 1000) +
        c.date.difference(l.date).inDays.abs();
    final near = [
      for (final c in widget.candidates)
        if (c.cents.sign == l.amountCents.sign &&
            c.cents.abs() <= l.amountCents.abs() &&
            c.date.difference(l.date).inDays.abs() <= 62)
          c,
    ]..sort((a, b) => distance(a).compareTo(distance(b)));
    final sum = _chosen.fold(0, (t, c) => t + c.cents);
    return AlertDialog(
      title: Text(Money.format(l.amountCents)),
      content: SizedBox(
        width: AppSize.reading,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${Dates.day(l.date)} · ${l.label}'),
              const SizedBox(height: AppSpace.s),
              if (done)
                AppHint(
                  l.isIgnored
                      ? 'De côté : ${l.ignoredReason}'
                      : 'Ligne déjà rapprochée.',
                )
              else ...[
                if (near.isEmpty)
                  const AppHint('Rien de saisi ne correspond.')
                else
                  const AppHint(
                    'Cochez ce qui correspond. Plusieurs choix possibles si '
                    'leur somme fait le montant.',
                  ),
                for (final c in near.take(12))
                  AppCheck(
                    title: '${c.title} · ${Money.format(c.cents)}',
                    subtitle:
                        '${Dates.day(c.date)}'
                        '${c.unpaid ? ', pas encore payée' : ''}',
                    value: _chosen.contains(c),
                    onChanged: (v) =>
                        setState(() => v ? _chosen.add(c) : _chosen.remove(c)),
                  ),
                if (_chosen.isNotEmpty && sum != l.amountCents)
                  AppHint('Il reste ${Money.format(l.amountCents - sum)}.'),
                const SizedBox(height: AppSpace.s),
                Wrap(
                  spacing: AppSpace.s,
                  children: [
                    if (l.amountCents < 0)
                      TextButton.icon(
                        icon: const Icon(AppIcons.add),
                        label: const Text('Créer la dépense'),
                        onPressed: () =>
                            Navigator.pop(context, const _NewExpense()),
                      ),
                    TextButton.icon(
                      icon: const Icon(AppIcons.hide),
                      label: const Text('Laisser de côté'),
                      onPressed: () => Navigator.pop(context, const _Ignored()),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Fermer'),
        ),
        if (done)
          FilledButton(
            onPressed: () => Navigator.pop(context, const _Unlinked()),
            child: const Text('Défaire'),
          )
        else
          FilledButton(
            onPressed: _chosen.isEmpty || sum != l.amountCents
                ? null
                : () => Navigator.pop(context, _Linked(_chosen.toList())),
            child: const Text('Rapprocher'),
          ),
      ],
    );
  }
}
