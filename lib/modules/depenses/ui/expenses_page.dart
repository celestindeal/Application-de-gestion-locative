import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/platform/file_io.dart';
import '../../../core/ui/ui.dart';
import '../../../data/providers.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../../societes/models/company.dart';
import '../../societes/societes_providers.dart';
import '../depenses_providers.dart';
import '../expense_export.dart';
import '../logic/missing_charges.dart';
import '../logic/text_match.dart';
import '../models/expense.dart';
import '../models/expense_category.dart';
import '../logic/recurring_due.dart';
import '../models/recurring_expense.dart';
import 'expense_links.dart';
import 'expense_list.dart';

/// Onglets et leur nom dans l'adresse.
const _tabs = ['liste', 'completer', 'verifier', 'recurrentes'];

class ExpensesPage extends ConsumerWidget {
  const ExpensesPage({super.key, this.tab});
  final String? tab;

  Future<void> _export(BuildContext context, WidgetRef ref) async {
    final year = DateTime.now().year;
    final picked = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Exporter quelle année ?'),
        children: [
          for (final y in [year, year - 1, year - 2])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, y),
              child: Text('$y'),
            ),
        ],
      ),
    );
    if (picked == null || !context.mounted) return;
    final expenses =
        (ref.read(scopedExpensesProvider).value ?? const <Expense>[])
            .where((e) => !e.isCancelled && e.effectiveDate.year == picked)
            .toList();
    if (expenses.isEmpty) {
      showMessage(context, 'Aucune dépense en $picked');
      return;
    }
    showMessage(context, "Préparation de l'archive…");
    final companies = {
      for (final c in ref.read(companiesProvider).value ?? const <Company>[])
        c.id: c.name,
    };
    final store = ref.read(fileStoreProvider);
    final place = ref.read(placeNameProvider);
    final receipts = ref.read(receiptsProvider).value ?? const {};
    final remote = await fileRemoteOf(ref.read(syncConfigRepositoryProvider));
    final result = await buildExpensesZip(
      expenses,
      company: (id) => companies[id] ?? 'À préciser',
      place: place,
      receipts: receipts,
      readFile: (id) => store.read(id, remote),
    );
    await FileIO.saveOrShare(
      result.zip,
      'depenses-$picked.zip',
      'application/zip',
    );
    if (context.mounted && result.missing.isNotEmpty) {
      showMessage(
        context,
        '${result.missing.length} justificatif(s) introuvable(s) : voir la '
        "liste dans l'archive",
        error: true,
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Prêts au moment de l'export.
    ref
      ..watch(receiptsProvider)
      ..watch(placeNameProvider);
    final todo = ref.watch(toCompleteProvider).length;
    final checks =
        ref.watch(dueRecurringProvider).length +
        ref.watch(missingChargesProvider).length +
        ref.watch(duplicatesProvider).length;
    final index = _tabs.indexOf(tab ?? '');
    String count(String label, int n) => n == 0 ? label : '$label ($n)';
    return DefaultTabController(
      key: ValueKey(tab),
      length: _tabs.length,
      initialIndex: index < 0 ? 0 : index,
      child: PageScaffold(
        title: 'Dépenses',
        tabs: [
          'Toutes',
          count('À compléter', todo),
          count('À vérifier', checks),
          'Récurrentes',
        ],
        actions: [
          AppMenuButton<String>(
            onSelected: (v) => v == 'exporter'
                ? _export(context, ref)
                : context.go('/depenses/$v'),
            items: [
              AppMenuItem(
                value: 'import',
                icon: AppIcons.upload,
                label: 'Importer un journal',
              ),
              AppMenuItem(
                value: 'exporter',
                icon: AppIcons.download,
                label: 'Exporter une année (ZIP)',
              ),
              AppMenuItem(
                value: 'reprise',
                icon: AppIcons.sync,
                label: 'Reprise des charges',
              ),
            ],
          ),
        ],
        primary: PrimaryAction(
          label: 'Ajouter une dépense',
          onPressed: () => context.go(expenseFormUrl()),
        ),
        body: const TabBarView(
          children: [_AllTab(), _TodoTab(), _ChecksTab(), _RecurringTab()],
        ),
      ),
    );
  }
}

/// Anciennes charges pas encore reprises.
class _LegacyNotice extends ConsumerWidget {
  const _LegacyNotice();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(legacyCountProvider);
    if (n == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.l),
      child: AppNotice(
        '$n ancienne${n > 1 ? 's' : ''} charge${n > 1 ? 's' : ''} ou '
        'facture${n > 1 ? 's' : ''} de chantier à reprendre ici. En '
        'attendant, les bilans les comptent toujours.',
        action: TextButton(
          onPressed: () => context.go('/depenses/reprise'),
          child: const Text('Reprendre'),
        ),
      ),
    );
  }
}

class _AllTab extends ConsumerStatefulWidget {
  const _AllTab();

  @override
  ConsumerState<_AllTab> createState() => _AllTabState();
}

class _AllTabState extends ConsumerState<_AllTab> {
  final _query = TextEditingController();
  bool _filters = false;
  int? _year;
  String? _building;
  ExpenseCategory? _category;
  ExpenseState? _state;

  bool get _active =>
      _year != null || _building != null || _category != null || _state != null;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  bool _matches(Expense e) {
    final q = normalizeText(_query.text);
    return (_year == null || e.effectiveDate.year == _year) &&
        (_state == null || e.state == _state) &&
        (_building == null || e.lines.any((l) => l.buildingId == _building)) &&
        (_category == null || e.lines.any((l) => l.category == _category)) &&
        (q.isEmpty ||
            normalizeText(
              '${e.supplier} ${e.label} ${e.invoiceNumber} ${e.notes}',
            ).contains(q) ||
            Money.toInput(e.totalCents).contains(_query.text.trim()));
  }

  @override
  Widget build(BuildContext context) => AsyncView(
    value: ref.watch(scopedExpensesProvider),
    builder: (all) {
      if (all.isEmpty) {
        return PageContent(
          children: [
            const _LegacyNotice(),
            EmptyState(
              icon: AppIcons.charges,
              title: 'Aucune dépense',
              message:
                  'Syndic, taxe foncière, assurance, travaux, meubles… '
                  'Photographiez le ticket, le reste peut attendre.',
              action: OutlinedButton(
                onPressed: () => context.go(expenseFormUrl()),
                child: const Text('Ajouter une dépense'),
              ),
            ),
          ],
        );
      }
      final shown = all.where(_matches).toList();
      final years = all.map((e) => e.effectiveDate.year).toSet().toList()
        ..sort((a, b) => b.compareTo(a));
      final buildings =
          ref.watch(scopedBuildingsProvider).value ?? const <Building>[];
      final categories = {
        for (final e in all)
          for (final l in e.lines) ?l.category,
      };
      return PageContent(
        children: [
          const _LegacyNotice(),
          Row(
            children: [
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: AppSize.reading),
                  child: AppSearchField(
                    controller: _query,
                    hint: 'Fournisseur, objet, montant…',
                    onChanged: () => setState(() {}),
                  ),
                ),
              ),
              const SizedBox(width: AppSpace.s),
              TextButton.icon(
                onPressed: () => setState(() {
                  _filters = !_filters;
                  if (!_filters) {
                    _year = _building = null;
                    _category = null;
                    _state = null;
                  }
                }),
                icon: Icon(_filters ? AppIcons.close : AppIcons.options),
                label: Text(_filters ? 'Effacer' : 'Filtrer'),
              ),
            ],
          ),
          if (_filters)
            FieldRow(
              children: [
                AppDropdown<int?>(
                  label: 'Année',
                  value: _year,
                  items: {null: 'Toutes', for (final y in years) y: '$y'},
                  onChanged: (v) => setState(() => _year = v),
                ),
                AppDropdown<String?>(
                  label: 'Bien',
                  value: buildings.any((b) => b.id == _building)
                      ? _building
                      : null,
                  items: {
                    null: 'Tous',
                    for (final b in buildings) b.id: b.name,
                  },
                  onChanged: (v) => setState(() => _building = v),
                ),
                AppDropdown<ExpenseCategory?>(
                  label: 'Catégorie',
                  value: categories.contains(_category) ? _category : null,
                  items: {
                    null: 'Toutes',
                    for (final c in ExpenseCategory.values)
                      if (categories.contains(c)) c: c.label,
                  },
                  onChanged: (v) => setState(() => _category = v),
                ),
                AppDropdown<ExpenseState?>(
                  label: 'Statut',
                  value: _state,
                  items: {
                    null: 'Tous',
                    for (final s in ExpenseState.values) s: s.label,
                  },
                  onChanged: (v) => setState(() => _state = v),
                ),
              ],
            ),
          const SizedBox(height: AppSpace.l),
          if (shown.isEmpty)
            const AppHint('Aucune dépense ne correspond.')
          else ...[
            if (_active || _query.text.isNotEmpty)
              AppHint(
                '${shown.length} dépense${shown.length > 1 ? 's' : ''} sur '
                '${all.length}',
              ),
            ExpenseYears(expenses: shown, buildingId: _building),
          ],
        ],
      );
    },
  );
}

class _TodoTab extends ConsumerWidget {
  const _TodoTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(toCompleteProvider);
    if (list.isEmpty) {
      return const EmptyState(
        icon: AppIcons.done,
        title: 'Rien à compléter',
        message: 'Les dépenses enregistrées incomplètes arrivent ici.',
      );
    }
    return PageContent(
      children: [
        for (final (i, e) in list.indexed)
          ExpenseRow(
            expense: e,
            first: i == 0,
            showMissing: e.missing.isNotEmpty,
            returnTo: '/depenses?onglet=completer',
          ),
      ],
    );
  }
}

class _ChecksTab extends ConsumerWidget {
  const _ChecksTab();

  static const _here = '/depenses?onglet=verifier';

  Future<void> _dismiss(
    BuildContext context,
    WidgetRef ref, {
    required String id,
    required String title,
    required String label,
    String initial = '',
  }) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) =>
          ReasonDialog(title: title, label: label, initial: initial),
    );
    if (reason == null || reason.isEmpty) return;
    await ref
        .read(dismissalRepositoryProvider)
        .save(CheckDismissal(id: id, reason: reason));
  }

  Future<void> _confirm(
    BuildContext context,
    WidgetRef ref,
    DueRecurring due,
  ) async {
    final e = due.model.validatedExpenseFor(due.date);
    await ref.read(expenseRepositoryProvider).save(e);
    if (!context.mounted) return;
    showMessage(
      context,
      e.isComplete
          ? 'Dépense validée'
          : 'Ajoutée à « À compléter » : il manque ${e.missing.join(', ')}.',
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final due = ref.watch(dueRecurringProvider);
    final missing = ref.watch(missingChargesProvider);
    final twins = ref.watch(duplicatesProvider);
    final companies = ref.watch(companiesProvider).value ?? const <Company>[];
    String owner(MissingCharge m) =>
        m.building?.name ??
        companies.where((c) => c.id == m.companyId).firstOrNull?.name ??
        'Entité à préciser';
    if (due.isEmpty && missing.isEmpty && twins.isEmpty) {
      return const EmptyState(
        icon: AppIcons.done,
        title: 'Rien à vérifier',
        message:
            'Échéances à confirmer, charges qui manquent peut-être et '
            'doublons possibles arrivent ici.',
      );
    }
    return PageContent(
      spacing: context.sectionGap,
      children: [
        if (due.isNotEmpty)
          AppSection(
            title: 'Récurrentes à confirmer',
            child: Column(
              children: [
                for (final (i, d) in due.indexed)
                  AppListRow(
                    first: i == 0,
                    icon: d.model.line.category?.icon ?? AppIcons.charges,
                    title: d.model.supplier,
                    subtitle:
                        '${Dates.day(d.date)} · '
                        '${Money.format(d.model.amountCents)}'
                        '${d.hold.isEmpty ? '' : ' · ${d.hold}'}',
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextButton(
                          onPressed: () => _confirm(context, ref, d),
                          child: const Text('Confirmer'),
                        ),
                        IconButton(
                          tooltip: 'Ignorer cette échéance',
                          icon: const Icon(AppIcons.close),
                          onPressed: () => ref
                              .read(recurringRepositoryProvider)
                              .save(d.model.skip(d.date)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        if (missing.isNotEmpty)
          AppSection(
            title: 'Il manque peut-être',
            child: Column(
              children: [
                for (final (i, m) in missing.indexed)
                  AppListRow(
                    first: i == 0,
                    icon: m.category.icon,
                    title: m.category.label,
                    subtitle: '${owner(m)} · ${m.message}',
                    trailing: AppMenuButton<String>(
                      items: [
                        AppMenuItem(
                          value: 'saisir',
                          icon: AppIcons.add,
                          label: 'Saisir la dépense',
                        ),
                        AppMenuItem(
                          value: 'justifier',
                          icon: AppIcons.check,
                          label: "C'est normal…",
                        ),
                      ],
                      onSelected: (v) => v == 'saisir'
                          ? context.go(
                              expenseFormUrl(
                                buildingId: m.building?.id,
                                returnTo: _here,
                              ),
                            )
                          : _dismiss(
                              context,
                              ref,
                              id: m.id,
                              title: '${m.category.label} : ${m.message}',
                              label: "Pourquoi c'est normal",
                            ),
                    ),
                  ),
              ],
            ),
          ),
        if (twins.isNotEmpty)
          AppSection(
            title: 'Doublons possibles',
            child: Column(
              children: [
                for (final (i, p) in twins.indexed)
                  AppListRow(
                    first: i == 0,
                    icon: AppIcons.copy,
                    title: '${p.$1.title} · ${Money.format(p.$1.totalCents)}',
                    subtitle:
                        '${Dates.day(p.$1.effectiveDate)} et '
                        '${Dates.day(p.$2.effectiveDate)}',
                    trailing: AppMenuButton<String>(
                      items: [
                        AppMenuItem(
                          value: p.$1.id,
                          icon: AppIcons.view,
                          label: 'Ouvrir la première',
                        ),
                        AppMenuItem(
                          value: p.$2.id,
                          icon: AppIcons.view,
                          label: 'Ouvrir la seconde',
                        ),
                        AppMenuItem(
                          value: '',
                          icon: AppIcons.check,
                          label: 'Deux dépenses distinctes',
                        ),
                      ],
                      onSelected: (v) => v.isEmpty
                          ? _dismiss(
                              context,
                              ref,
                              id: duplicateId(p),
                              title: 'Deux dépenses distinctes',
                              label: 'Précision',
                              initial: 'Deux achats distincts',
                            )
                          : context.go(
                              expenseFormUrl(expenseId: v, returnTo: _here),
                            ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Demande un motif ; rend null si l'utilisateur renonce.
class ReasonDialog extends StatefulWidget {
  const ReasonDialog({
    super.key,
    required this.title,
    required this.label,
    this.initial = '',
  });
  final String title;
  final String label;
  final String initial;

  @override
  State<ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<ReasonDialog> {
  late final _reason = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: AppSize.reading,
      child: AppTextField(
        controller: _reason,
        label: widget.label,
        onChanged: (_) => setState(() {}),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(
        onPressed: _reason.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, _reason.text.trim()),
        child: const Text('Garder'),
      ),
    ],
  );
}

class _RecurringTab extends ConsumerWidget {
  const _RecurringTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = ref.watch(scopeProvider);
    final list =
        (ref.watch(recurringProvider).value ?? const <RecurringExpense>[])
            .where((r) => scope == null || r.companyId == scope)
            .toList();
    final place = ref.watch(placeNameProvider);
    void add() => context.go('/depenses/recurrentes/nouvelle');
    if (list.isEmpty) {
      return EmptyState(
        icon: AppIcons.sync,
        title: 'Aucune dépense récurrente',
        message:
            'Assurance, internet, syndic… Saisissez-la une fois : elle '
            's’enregistre ensuite toute seule à chaque échéance.',
        action: OutlinedButton(
          onPressed: add,
          child: const Text('Ajouter une dépense récurrente'),
        ),
      );
    }
    return PageContent(
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: add,
            icon: const Icon(AppIcons.add),
            label: const Text('Ajouter une dépense récurrente'),
          ),
        ),
        const SizedBox(height: AppSpace.l),
        for (final (i, r) in list.indexed)
          AppListRow(
            first: i == 0,
            icon: r.line.category?.icon ?? AppIcons.charges,
            title: r.supplier,
            subtitle: [
              recurringPeriods[r.everyMonths] ??
                  'Tous les ${r.everyMonths} mois',
              place(r.line),
              if (r.endDate != null) "jusqu'au ${Dates.day(r.endDate!)}",
              r.automatic ? 'automatique' : 'à confirmer',
            ].join(' · '),
            trailing: AmountText(Money.format(r.amountCents)),
            onTap: () => context.go('/depenses/recurrentes/${r.id}'),
          ),
      ],
    );
  }
}

/// Périodicités proposées, en mois.
const recurringPeriods = {
  1: 'Tous les mois',
  2: 'Tous les deux mois',
  3: 'Tous les trois mois',
  6: 'Tous les six mois',
  12: 'Tous les ans',
};
