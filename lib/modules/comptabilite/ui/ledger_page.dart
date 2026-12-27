import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/platform/file_io.dart';
import '../../../core/ui/ui.dart';
import '../../../domain/compta/accounts.dart';
import '../../depenses/depenses_providers.dart';
import '../../depenses/logic/text_match.dart';
import '../../depenses/models/expense.dart';
import '../../depenses/models/recurring_expense.dart';
import '../../depenses/ui/expenses_page.dart' show ReasonDialog;
import '../../patrimoine/models/building.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../../societes/societes_providers.dart';
import '../comptabilite_providers.dart';
import '../logic/ledger_build.dart';
import '../logic/ledger_reports.dart';
import '../models/accounting_book.dart';
import '../models/journal_entry.dart';
import '../../taches/models/project_note.dart';
import '../../taches/ui/note_dialog.dart';
import 'entry_dialogs.dart';

/// Entrée du module : la comptabilité de l'entité choisie, sinon leur liste.
class AccountingHomePage extends ConsumerWidget {
  const AccountingHomePage({super.key, this.tab});
  final String? tab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = ref.watch(scopeProvider);
    if (scope != null) return LedgerPage(companyId: scope, tab: tab);
    return PageScaffold(
      title: 'Comptabilité',
      body: AsyncView(
        value: ref.watch(companiesProvider),
        builder: (companies) => PageContent(
          children: [
            const AppHint('Chaque entité a sa propre comptabilité.'),
            const SizedBox(height: AppSpace.s),
            for (final (i, c) in companies.indexed)
              AppListRow(
                first: i == 0,
                icon: AppIcons.company,
                title: c.name,
                subtitle: BookRegime.forCompany(c.kind) == null
                    ? '${c.kind.label} : régime non géré'
                    : ref.watch(bookProvider(c.id)) == null
                    ? 'Pas encore commencée'
                    : ref.watch(bookProvider(c.id))!.regime.label,
                onTap: () => context.go('/comptabilite/${c.id}'),
              ),
          ],
        ),
      ),
    );
  }
}

const _tabs = ['synthese', 'traiter', 'ecritures', 'comptes'];

class LedgerPage extends ConsumerStatefulWidget {
  const LedgerPage({super.key, required this.companyId, this.tab});
  final String companyId;
  final String? tab;

  @override
  ConsumerState<LedgerPage> createState() => _LedgerPageState();
}

class _LedgerPageState extends ConsumerState<LedgerPage> {
  int? _year;

  String get _base => '/comptabilite/${widget.companyId}';

  Future<void> _export(List<JournalEntry> entries, int year) async {
    final names = {
      for (final b in ref.read(buildingsProvider).value ?? const <Building>[])
        b.id: b.name,
    };
    await FileIO.saveOrShare(
      Uint8List.fromList(
        utf8.encode(
          journalCsv(entries, (l) => names[l.buildingId] ?? 'Général'),
        ),
      ),
      'journal-$year.csv',
      'text/csv',
    );
  }

  @override
  Widget build(BuildContext context) {
    final company = ref.watch(accountingCompanyProvider(widget.companyId));
    final book = ref.watch(bookProvider(widget.companyId));
    final ledger = ref.watch(ledgerProvider(widget.companyId));
    final title = company == null || ref.watch(scopeProvider) != null
        ? 'Comptabilité'
        : 'Comptabilité · ${company.name}';
    if (company == null || ref.watch(booksProvider).isLoading) {
      return PageScaffold(title: title, body: const AppLoading());
    }
    if (BookRegime.forCompany(company.kind) == null) {
      return PageScaffold(
        title: title,
        body: EmptyState(
          icon: AppIcons.blocked,
          title: 'Régime non géré',
          message:
              '« ${company.kind.label} » : la comptabilité couvre le LMNP au '
              "réel (nom propre) et la SCI à l'IS.",
        ),
      );
    }
    if (book == null) {
      return PageScaffold(
        title: title,
        body: EmptyState(
          icon: AppIcons.simulation,
          title: 'Comptabilité pas encore commencée',
          message:
              'Vos dépenses, loyers et échéances de prêt deviendront des '
              'écritures, sans ressaisie.',
          action: FilledButton(
            onPressed: () => context.go('$_base/reglages'),
            child: const Text('Commencer'),
          ),
        ),
      );
    }
    if (ledger == null) {
      return PageScaffold(title: title, body: const AppLoading());
    }
    final all = [...ledger.validated, ...ledger.drafts];
    final now = fiscalYearOf(DateTime.now(), company.fiscalYearEndMonth);
    final years = {now, for (final e in all) e.fiscalYear}.toList()..sort();
    final year = _year ?? now;
    final entries = all.where((e) => e.fiscalYear == year).toList();
    final index = _tabs.indexOf(widget.tab ?? '');
    return DefaultTabController(
      key: ValueKey(widget.tab),
      length: _tabs.length,
      initialIndex: index < 0 ? 0 : index,
      child: PageScaffold(
        title: title,
        header: years.length < 2
            ? null
            : AppSegments<int>(
                value: year,
                items: {
                  for (final y in years.skip(
                    years.length > 3 ? years.length - 3 : 0,
                  ))
                    y: '$y',
                },
                onChanged: (y) => setState(() => _year = y),
              ),
        tabs: [
          'Synthèse',
          ledger.issues.isEmpty
              ? 'À traiter'
              : 'À traiter (${ledger.issues.length})',
          'Écritures',
          'Comptes',
        ],
        actions: [
          NoteAction(NoteTarget.of(NoteSubject.societe, company.id)),
          AppMenuButton<String>(
            items: [
              AppMenuItem(
                value: 'immobilisations',
                icon: AppIcons.house,
                label: 'Immobilisations',
              ),
              AppMenuItem(
                value: 'releve',
                icon: AppIcons.bankCard,
                label: 'Relevés bancaires',
              ),
              AppMenuItem(
                value: 'fiscal',
                icon: AppIcons.simulation,
                label: 'Impôt et déclaration',
              ),
              AppMenuItem(
                value: 'cloture',
                icon: AppIcons.done,
                label: "Clôture de l'exercice",
              ),
              AppMenuItem(
                value: 'ouverture',
                icon: AppIcons.start,
                label: 'Soldes de départ',
              ),
              AppMenuItem(
                value: 'ecriture',
                icon: AppIcons.add,
                label: 'Écriture manuelle',
              ),
              AppMenuItem(
                value: 'exporter',
                icon: AppIcons.download,
                label: 'Exporter le journal (CSV)',
              ),
              AppMenuItem(
                value: 'reglages',
                icon: AppIcons.settings,
                label: 'Réglages',
              ),
            ],
            onSelected: (v) => v == 'exporter'
                ? _export(entries, year)
                : context.go('$_base/$v'),
          ),
        ],
        primary: PrimaryAction(
          label: 'Valider',
          icon: AppIcons.check,
          onPressed: ledger.drafts.isEmpty
              ? null
              : () => showDialog<void>(
                  context: context,
                  barrierDismissible: false,
                  builder: (_) => ValidateDialog(
                    companyId: widget.companyId,
                    drafts: ledger.drafts,
                    issues: ledger.issues,
                  ),
                ),
        ),
        body: TabBarView(
          children: [
            _SummaryTab(ledger: ledger, entries: entries, year: year),
            if (ledger.issues.isEmpty)
              const EmptyState(
                icon: AppIcons.done,
                title: 'Rien à traiter',
                message: 'Toutes vos opérations ont leur écriture.',
              )
            else
              PageContent(
                children: [IssueList(ledger: ledger, issues: ledger.issues)],
              ),
            _EntriesTab(entries: entries),
            _AccountsTab(entries: entries, base: _base, year: year),
          ],
        ),
      ),
    );
  }
}

class _SummaryTab extends ConsumerWidget {
  const _SummaryTab({
    required this.ledger,
    required this.entries,
    required this.year,
  });
  final Ledger ledger;
  final List<JournalEntry> entries;
  final int year;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = summarize(entries);
    final names = {
      for (final b in ref.watch(buildingsProvider).value ?? const <Building>[])
        b.id: b.name,
    };
    final drafts = entries.where((e) => !e.isValidated).length;
    final closed = ledger.build.closedYears.contains(year);
    final done = entries.length - drafts;
    final sci = ledger.sources.book.isSci;
    final owed = [
      for (final account in [
        if (sci) Accounts.partners,
        Accounts.otherDebts,
        Accounts.tenants,
      ])
        for (final a in auxiliaryBalances(entries, account).values)
          if (a.cents != 0) (account: account, label: a.label, cents: a.cents),
    ];
    return PageContent(
      spacing: context.sectionGap,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MetricsLine([
              Metric('Loyers et charges', moneyShort(r.total.incomeCents)),
              Metric('Dépenses', moneyShort(r.total.expenseCents)),
              Metric("Intérêts d'emprunt", moneyShort(r.total.interestCents)),
              Metric(
                closed ? 'Résultat' : 'Résultat provisoire',
                moneyShort(r.total.resultCents),
                caption: closed
                    ? 'exercice clos'
                    : r.total.depreciationCents == 0
                    ? 'avant amortissements'
                    : 'dont ${moneyShort(-r.total.depreciationCents)} '
                          "d'amortissements",
              ),
            ]),
            const SizedBox(height: AppSpace.s),
            AppHint(
              '${closed ? 'Exercice $year clos et verrouillé. ' : 'Année $year, au '
                        'fil de l’eau : les amortissements et les '
                        'régularisations de fin d’année se préparent dans '
                        'Clôture, l’impôt dans Impôt et déclaration. '}'
              '$done écriture${done > 1 ? 's' : ''} '
              'validée${done > 1 ? 's' : ''}, $drafts au brouillard.',
            ),
            if (ledger.issues.any((i) => i.blocking))
              AppNotice(
                'Chiffres incomplets : '
                '${ledger.issues.where((i) => i.blocking).length} point(s) à '
                'traiter.',
                tone: AppTone.warn,
              ),
          ],
        ),
        if (r.places.isNotEmpty)
          AppSection(
            title: 'Par bien',
            child: AppDataTable(
              columns: const ['', 'Loyers', 'Dépenses', 'Intérêts', 'Résultat'],
              rows: [
                for (final p in r.places.entries)
                  [
                    AppCell(
                      p.key == null
                          ? 'Frais généraux'
                          : names[p.key] ?? 'Immeuble supprimé',
                    ),
                    AppCell(Money.format(p.value.incomeCents)),
                    AppCell(Money.format(p.value.expenseCents)),
                    AppCell(Money.format(p.value.interestCents)),
                    AppCell(Money.format(p.value.resultCents)),
                  ],
                [
                  const AppCell('Total', strong: true),
                  AppCell(Money.format(r.total.incomeCents), strong: true),
                  AppCell(Money.format(r.total.expenseCents), strong: true),
                  AppCell(Money.format(r.total.interestCents), strong: true),
                  AppCell(Money.format(r.total.resultCents), strong: true),
                ],
              ],
            ),
          ),
        if (owed.isNotEmpty)
          AppSection(
            title: 'Qui doit quoi',
            child: Column(
              children: [
                for (final (i, o) in owed.indexed)
                  AppListRow(
                    first: i == 0,
                    icon: AppIcons.person,
                    title: o.label.isEmpty
                        ? Accounts.label(o.account)
                        : o.label,
                    subtitle: o.cents < 0 ? 'À lui rembourser' : 'Vous doit',
                    trailing: AmountText(Money.format(o.cents.abs())),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Points à traiter, avec l'action proposée pour chacun.
class IssueList extends ConsumerWidget {
  const IssueList({super.key, required this.ledger, required this.issues});
  final Ledger ledger;
  final List<LedgerIssue> issues;

  List<Expense> get _candidates => ledger.sources.expenses
      .where(
        (e) =>
            e.companyId == ledger.sources.company.id &&
            !e.isCancelled &&
            !e.isLocked &&
            !e.effectiveDate.isBefore(ledger.sources.book.startDate),
      )
      .toList();

  Future<void> _accept(
    BuildContext context,
    WidgetRef ref,
    LedgerIssue i,
  ) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) =>
          ReasonDialog(title: i.title, label: "Pourquoi c'est voulu"),
    );
    if (reason == null || reason.isEmpty) return;
    await ref
        .read(dismissalRepositoryProvider)
        .save(CheckDismissal(id: i.id, reason: reason));
  }

  /// Rattache des paiements de l'année à une dette de départ.
  Future<void> _settle(
    BuildContext context,
    WidgetRef ref,
    OpeningLine debt,
  ) async {
    final all = _candidates;
    bool likely(Expense e) =>
        similarSupplier(e.supplier, debt.label) ||
        normalizeText(debt.label)
            .split(' ')
            .any((w) => w.length > 4 && normalizeText(e.supplier).contains(w));
    all.sort((a, b) {
      final l = (likely(b) ? 1 : 0) - (likely(a) ? 1 : 0);
      return l != 0 ? l : a.effectiveDate.compareTo(b.effectiveDate);
    });
    final picked = await showDialog<Set<String>>(
      context: context,
      builder: (_) => _SettleDialog(debt: debt, expenses: all),
    );
    if (picked == null) return;
    final repo = ref.read(expenseRepositoryProvider);
    for (final e in all) {
      final had = e.openingLineId == debt.id;
      if (picked.contains(e.id) && !had) {
        await repo.save(e.copyWith(openingLineId: debt.id));
      } else if (!picked.contains(e.id) && had) {
        await repo.save(e.copyWith(openingLineId: ''));
      }
    }
  }

  Future<void> _attach(
    BuildContext context,
    WidgetRef ref,
    LedgerIssue i,
  ) async {
    final debts = ledger.sources.book.opening.where((l) => l.isDebt).toList();
    if (debts.isEmpty) {
      showMessage(
        context,
        "Aucune dette dans les soldes de départ : ajoutez-la d'abord.",
      );
      return;
    }
    final id = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Quelle dette solde-t-elle ?'),
        children: [
          for (final d in debts)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, d.id),
              child: Text(
                '${d.label.isEmpty ? Accounts.label(d.account) : d.label} · '
                '${Money.format(d.creditCents)}',
              ),
            ),
        ],
      ),
    );
    final e = ledger.sources.expenses
        .where((e) => e.id == i.sourceId)
        .firstOrNull;
    if (id == null || e == null) return;
    await ref
        .read(expenseRepositoryProvider)
        .save(e.copyWith(openingLineId: id));
  }

  Future<void> _act(
    BuildContext context,
    WidgetRef ref,
    LedgerIssue i,
    String action,
  ) async {
    switch (action) {
      case 'ouvrir':
        context.go(i.route!);
      case 'accepter':
        await _accept(context, ref, i);
      case 'rattacher':
        await _attach(context, ref, i);
      case 'solder':
        final debt = ledger.sources.book.opening
            .where((l) => l.id == i.sourceId)
            .firstOrNull;
        if (debt != null) await _settle(context, ref, debt);
      case 'creer':
        await ref
            .read(manualEntryRepositoryProvider)
            .save(i.suggestion!.asManual());
        // La source reste dans l'exercice clos : ne plus la signaler.
        if (i.id.startsWith('clos:')) {
          await ref
              .read(dismissalRepositoryProvider)
              .save(CheckDismissal(id: i.id, reason: i.suggestion!.note));
        }
        if (context.mounted) {
          showMessage(context, 'Écriture ajoutée au brouillard');
        }
      case 'annuler':
        final e = ledger.validated.where((e) => e.id == i.sourceId).firstOrNull;
        if (e != null) await reverseEntry(context, ref, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final issues = [...this.issues]
      ..sort((a, b) => (a.blocking ? 0 : 1) - (b.blocking ? 0 : 1));
    return Column(
      children: [
        for (final (n, i) in issues.indexed)
          AppListRow(
            first: n == 0,
            leading: Icon(
              i.blocking ? AppIcons.blocked : AppIcons.warning,
              size: AppSize.icon,
              color: (i.blocking ? AppTone.bad : AppTone.warn).color(context),
              semanticLabel: i.blocking ? 'Bloquant' : 'À vérifier',
            ),
            title: i.title,
            subtitle: i.message,
            onTap: i.kind == IssueKind.corriger && i.route != null
                ? () => context.go(i.route!)
                : null,
            trailing: i.kind == IssueKind.corriger
                ? null
                : AppMenuButton<String>(
                    items: [
                      if (i.kind == IssueKind.solder)
                        AppMenuItem(
                          value: 'solder',
                          icon: AppIcons.link,
                          label: 'Rattacher des paiements…',
                        ),
                      if (i.kind == IssueKind.rattacher) ...[
                        AppMenuItem(
                          value: 'rattacher',
                          icon: AppIcons.link,
                          label: 'Solde une dette de départ…',
                        ),
                        AppMenuItem(
                          value: 'accepter',
                          icon: AppIcons.check,
                          label: 'Compte cette année…',
                        ),
                      ],
                      if (i.kind == IssueKind.proposer)
                        AppMenuItem(
                          value: 'creer',
                          icon: AppIcons.add,
                          label: "Créer l'écriture proposée",
                        ),
                      if (i.kind == IssueKind.ecart)
                        AppMenuItem(
                          value: 'annuler',
                          icon: AppIcons.undo,
                          label: "Annuler l'écriture…",
                        ),
                      if (i.kind == IssueKind.confirmer ||
                          i.kind == IssueKind.proposer)
                        AppMenuItem(
                          value: 'accepter',
                          icon: AppIcons.check,
                          label: "C'est voulu…",
                        ),
                      if (i.route != null)
                        AppMenuItem(
                          value: 'ouvrir',
                          icon: AppIcons.view,
                          label: 'Ouvrir la fiche',
                        ),
                    ],
                    onSelected: (v) => _act(context, ref, i, v),
                  ),
          ),
      ],
    );
  }
}

class _SettleDialog extends StatefulWidget {
  const _SettleDialog({required this.debt, required this.expenses});
  final OpeningLine debt;
  final List<Expense> expenses;

  @override
  State<_SettleDialog> createState() => _SettleDialogState();
}

class _SettleDialogState extends State<_SettleDialog> {
  late final _picked = {
    for (final e in widget.expenses)
      if (e.openingLineId == widget.debt.id) e.id,
  };

  @override
  Widget build(BuildContext context) {
    final total = widget.expenses
        .where((e) => _picked.contains(e.id))
        .fold(0, (s, e) => s + e.totalCents);
    return AlertDialog(
      title: Text(
        widget.debt.label.isEmpty
            ? Accounts.label(widget.debt.account)
            : widget.debt.label,
      ),
      content: SizedBox(
        width: AppSize.reading,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppHint(
              'Paiements qui règlent cette dette : '
              '${Money.format(total)} sur '
              '${Money.format(widget.debt.creditCents)}. Un surplus reste une '
              "dépense de l'année.",
            ),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    if (widget.expenses.isEmpty)
                      const AppHint('Aucune dépense cette année.'),
                    for (final e in widget.expenses)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _picked.contains(e.id),
                        title: Text(
                          '${e.title} · ${Money.format(e.totalCents)}',
                        ),
                        subtitle: Text(
                          '${Dates.day(e.effectiveDate)} · ${e.state.label}',
                        ),
                        onChanged: (v) => setState(
                          () => v == true
                              ? _picked.add(e.id)
                              : _picked.remove(e.id),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _picked),
          child: const Text('Rattacher'),
        ),
      ],
    );
  }
}

class _EntriesTab extends ConsumerWidget {
  const _EntriesTab({required this.entries});
  final List<JournalEntry> entries;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (entries.isEmpty) {
      return const EmptyState(
        icon: AppIcons.document,
        title: 'Aucune écriture',
        message:
            'Elles se créent toutes seules depuis vos dépenses, vos loyers et '
            'vos emprunts.',
      );
    }
    final active = {for (final e in activeEntries(entries)) e.id};
    final drafts = entries.where((e) => !e.isValidated).toList();
    final done = entries.where((e) => e.isValidated).toList()
      ..sort((a, b) => b.number!.compareTo(a.number!));
    Widget list(List<JournalEntry> l) => Column(
      children: [
        for (final (i, e) in l.indexed)
          AppListRow(
            first: i == 0,
            title: e.label,
            subtitle: [
              if (e.isValidated) 'n° ${e.number}',
              Dates.day(e.date),
              e.journal.label,
              if (e.isValidated &&
                  e.reversesId.isEmpty &&
                  !active.contains(e.id))
                'annulée',
            ].join(' · '),
            trailing: AmountText(Money.format(e.debitCents)),
            onTap: () => showEntry(
              context,
              ref,
              e,
              cancelled: e.isValidated && !active.contains(e.id),
            ),
          ),
      ],
    );
    return PageContent(
      spacing: context.sectionGap,
      children: [
        if (drafts.isNotEmpty)
          AppSection(
            title: 'Brouillard (${drafts.length})',
            child: list(drafts),
          ),
        if (done.isNotEmpty)
          AppSection(title: 'Validées (${done.length})', child: list(done)),
      ],
    );
  }
}

class _AccountsTab extends StatelessWidget {
  const _AccountsTab({
    required this.entries,
    required this.base,
    required this.year,
  });
  final List<JournalEntry> entries;
  final String base;
  final int year;

  @override
  Widget build(BuildContext context) {
    final balances = trialBalance(entries);
    if (balances.isEmpty) {
      return const EmptyState(
        icon: AppIcons.simulation,
        title: 'Aucun mouvement',
      );
    }
    final debit = balances.fold(0, (s, b) => s + b.debitCents);
    final credit = balances.fold(0, (s, b) => s + b.creditCents);
    return PageContent(
      children: [
        AppHint(
          'Balance $year, brouillard compris. Débit ${Money.format(debit)}, '
          'crédit ${Money.format(credit)}. Touchez un compte pour voir son '
          'détail.',
        ),
        for (final (i, b) in balances.indexed)
          AppListRow(
            first: i == 0,
            title: '${b.account} ${b.label}',
            subtitle:
                'débit ${Money.format(b.debitCents)} · crédit '
                '${Money.format(b.creditCents)}',
            trailing: AmountText(_side(b.balanceCents)),
            onTap: () => context.go('$base/compte/${b.account}?annee=$year'),
          ),
      ],
    );
  }
}

/// Grand livre d'un compte.
class AccountPage extends ConsumerWidget {
  const AccountPage({
    super.key,
    required this.companyId,
    required this.account,
    this.year,
  });
  final String companyId;
  final String account;
  final int? year;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ledger = ref.watch(ledgerProvider(companyId));
    final y = year ?? DateTime.now().year;
    final rows = ledger == null
        ? const <({JournalEntry entry, EntryLine line, int balanceCents})>[]
        : accountLedger(
            [
              ...ledger.validated,
              ...ledger.drafts,
            ].where((e) => e.fiscalYear == y),
            account,
          );
    return PageScaffold(
      title: '$account ${Accounts.label(account)}',
      breadcrumbs: [
        ('Comptabilité', '/comptabilite/$companyId?onglet=comptes'),
      ],
      children: [
        if (rows.isEmpty)
          AppHint('Aucun mouvement en $y.')
        else
          for (final (i, r) in rows.indexed)
            AppListRow(
              first: i == 0,
              title: r.entry.label,
              subtitle: [
                Dates.day(r.entry.date),
                if (r.line.auxLabel.isNotEmpty) r.line.auxLabel,
                'solde ${_side(r.balanceCents)}',
              ].join(' · '),
              trailing: AmountText(_side(r.line.balanceCents)),
            ),
      ],
    );
  }
}

/// « 120,00 € D » (débiteur) ou « C » (créditeur) ; rien si le solde est nul.
String _side(int cents) => cents == 0
    ? Money.format(0)
    : '${Money.format(cents.abs())} ${cents < 0 ? 'C' : 'D'}';
