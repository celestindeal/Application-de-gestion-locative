import 'dart:math';

import 'package:flutter/material.dart' hide Simulation;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../taches/models/project_note.dart';
import '../../taches/taches_providers.dart';
import '../models/opportunity.dart';
import '../models/search_mandate.dart';
import '../models/simulation.dart';
import '../prospection_providers.dart';
import 'compare_view.dart';
import 'project_actions.dart';
import 'prospection_actions.dart';

/// Prospection : tableau des pistes, pistes en attente, comparatif, recherches,
/// simulations.
class ProspectionPage extends ConsumerStatefulWidget {
  const ProspectionPage({super.key, this.initialTab});
  final String? initialTab;

  @override
  ConsumerState<ProspectionPage> createState() => _ProspectionPageState();
}

class _ProspectionPageState extends ConsumerState<ProspectionPage> {
  static const _tabs = [
    'pistes',
    'attente',
    'comparer',
    'recherches',
    'simulations',
  ];

  /// Filtre par recherche (null = toutes).
  String? _searchId;
  bool _showAbandoned = false;

  @override
  Widget build(BuildContext context) {
    final index = _tabs.indexOf(widget.initialTab ?? '');
    final searches =
        ref.watch(searchesProvider).value ?? const <SearchMandate>[];
    void newOpportunity() => context.go(
      '/prospection/pistes/nouvelle'
      '${_searchId == null ? '' : '?recherche=$_searchId'}',
    );
    return DefaultTabController(
      key: ValueKey(widget.initialTab),
      length: _tabs.length,
      initialIndex: index < 0 ? 0 : index,
      child: PageScaffold(
        title: 'Prospection',
        actions: [
          if (context.isWide)
            TextButton.icon(
              onPressed: () => openNewSimulation(context, ref),
              icon: const Icon(AppIcons.simulation),
              label: const Text('Simulateur'),
            )
          else
            IconButton(
              tooltip: 'Simulateur',
              onPressed: () => openNewSimulation(context, ref),
              icon: const Icon(AppIcons.simulation, size: AppSize.iconTouch),
            ),
        ],
        primary: PrimaryAction(
          label: 'Nouvelle piste',
          onPressed: newOpportunity,
        ),
        tabs: const [
          'Pistes',
          'En attente',
          'Comparer',
          'Recherches',
          'Simulations',
        ],
        body: TabBarView(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Filters(
                  searches: searches.where((s) => s.active).toList(),
                  searchId: _searchId,
                  showAbandoned: _showAbandoned,
                  onSearch: (id) => setState(() => _searchId = id),
                  onAbandoned: (v) => setState(() => _showAbandoned = v),
                ),
                Expanded(
                  child: _Board(
                    searchId: _searchId,
                    showAbandoned: _showAbandoned,
                  ),
                ),
              ],
            ),
            const _OnHoldView(),
            const CompareProjectsView(),
            const _SearchesView(),
            const _SimulationsView(),
          ],
        ),
      ),
    );
  }
}

/// Filtres sur une ligne, qui défile sur iPhone.
class _Filters extends StatelessWidget {
  const _Filters({
    required this.searches,
    required this.searchId,
    required this.showAbandoned,
    required this.onSearch,
    required this.onAbandoned,
  });
  final List<SearchMandate> searches;
  final String? searchId;
  final bool showAbandoned;
  final ValueChanged<String?> onSearch;
  final ValueChanged<bool> onAbandoned;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: EdgeInsets.symmetric(
      horizontal: context.pageSide,
      vertical: AppSpace.m,
    ),
    child: Row(
      spacing: AppSpace.s,
      children: [
        if (searches.isNotEmpty)
          ChoiceChip(
            label: const Text('Toutes les recherches'),
            selected: searchId == null,
            onSelected: (_) => onSearch(null),
          ),
        for (final s in searches)
          ChoiceChip(
            label: Text(s.name),
            selected: searchId == s.id,
            onSelected: (_) => onSearch(s.id),
          ),
        FilterChip(
          label: const Text('Voir les abandonnées'),
          selected: showAbandoned,
          onSelected: onAbandoned,
        ),
      ],
    ),
  );
}

/// Tableau Kanban : une colonne par étape, glisser-déposer pour avancer.
class _Board extends ConsumerWidget {
  const _Board({required this.searchId, required this.showAbandoned});
  final String? searchId;
  final bool showAbandoned;

  /// Colonne vide : juste de quoi lire l'étape et y déposer une piste.
  static const _emptyWidth = 112.0;
  static const _minWidth = 224.0;

  /// Au-delà, la place restante va aux colonnes vides.
  static const _comfortWidth = 320.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(listedOpportunitiesProvider);
    final sims = ref.watch(simulationsProvider).value ?? const <Simulation>[];
    final todos = [
      for (final n in ref.watch(activeNotesProvider))
        if (n.isOpen) n,
    ]..sort(ProjectNote.byDueDate);
    return AsyncView(
      value: all,
      builder: (list) {
        final filtered = list
            .where(
              (o) =>
                  !o.isOnHold && (searchId == null || o.searchId == searchId),
            )
            .toList();
        if (filtered.isEmpty) {
          return EmptyState(
            icon: AppIcons.prospection,
            title: 'Aucune piste',
            message:
                'Chaque piste est un projet : ses lots, ses travaux envisagés, '
                'ses simulations et son suivi d\'achat. Faites-la avancer de '
                'colonne en colonne : « Acquis » l\'ajoute au patrimoine.',
            action: OutlinedButton(
              onPressed: () => context.go('/prospection/pistes/nouvelle'),
              child: const Text('Nouvelle piste'),
            ),
          );
        }
        final columns = [
          for (final s in [
            ...OpportunityStatus.pipeline,
            if (showAbandoned) OpportunityStatus.abandonne,
          ])
            (status: s, items: filtered.where((o) => o.status == s).toList()),
        ];
        final empty = columns.where((c) => c.items.isEmpty).length;
        return LayoutBuilder(
          builder: (context, box) {
            // Le tableau occupe toute la largeur : les colonnes remplies
            // d'abord, les vides se partagent le reste. S'il n'y a pas la
            // place (iPhone), il défile.
            final total =
                box.maxWidth -
                2 * context.pageSide -
                AppSpace.l * (columns.length - 1);
            final filled = columns.length - empty;
            final width = filled == 0
                ? _minWidth
                : max(
                    total / columns.length,
                    ((total - _emptyWidth * empty) / filled).clamp(
                      _minWidth,
                      empty == 0 ? double.infinity : _comfortWidth,
                    ),
                  );
            final emptyWidth = empty == 0
                ? _emptyWidth
                : max(_emptyWidth, (total - width * filled) / empty);
            return _HorizontalScroll(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppSpace.l,
                children: [
                  for (final c in columns)
                    _Column(
                      status: c.status,
                      items: c.items,
                      simulations: sims,
                      todos: todos,
                      width: c.items.isEmpty ? emptyWidth : width,
                      touch: !context.isWide,
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

/// Défilement horizontal avec barre visible (la molette ne défile que
/// verticalement sur ordinateur).
class _HorizontalScroll extends StatefulWidget {
  const _HorizontalScroll({required this.child});
  final Widget child;

  @override
  State<_HorizontalScroll> createState() => _HorizontalScrollState();
}

class _HorizontalScrollState extends State<_HorizontalScroll> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scrollbar(
    controller: _controller,
    thumbVisibility: context.isWide,
    child: SingleChildScrollView(
      controller: _controller,
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.fromLTRB(
        context.pageSide,
        AppSpace.xs,
        context.pageSide,
        AppSpace.l,
      ),
      child: widget.child,
    ),
  );
}

class _Column extends ConsumerWidget {
  const _Column({
    required this.status,
    required this.items,
    required this.simulations,
    required this.todos,
    required this.width,
    required this.touch,
  });

  final OpportunityStatus status;
  final List<Opportunity> items;
  final List<Simulation> simulations;

  /// Choses à faire de tous les projets, la plus urgente d'abord.
  final List<ProjectNote> todos;
  final double width;
  final bool touch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    return DragTarget<Opportunity>(
      // Une piste acquise est au patrimoine : elle ne bouge plus.
      onWillAcceptWithDetails: (d) =>
          d.data.status != status && d.data.status != OpportunityStatus.acquis,
      // « Acquis » ouvre la fenêtre du passage au patrimoine.
      onAcceptWithDetails: (d) => moveOpportunity(context, ref, d.data, status),
      builder: (context, candidates, _) => AnimatedContainer(
        duration: AppMotion.fast,
        width: width,
        decoration: BoxDecoration(
          color: candidates.isEmpty ? colors.background : colors.hover,
          borderRadius: BorderRadius.circular(AppSize.radius),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.only(bottom: AppSpace.s),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: colors.line)),
              ),
              child: Text.rich(
                TextSpan(
                  text: status.label,
                  style: items.isEmpty
                      ? context.text.bodySmall
                      : context.text.labelLarge,
                  children: [
                    if (items.isNotEmpty)
                      TextSpan(
                        text: '  ${items.length}',
                        style: context.text.bodySmall,
                      ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.only(
                  top: AppSpace.m,
                  bottom: AppSpace.l,
                ),
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(height: AppSpace.s),
                itemBuilder: (context, i) => _draggable(
                  context,
                  items[i],
                  OpportunityCard(
                    opportunity: items[i],
                    simulation: mainFirst(
                      simulations
                          .where((s) => s.opportunityId == items[i].id)
                          .toList(),
                      items[i].mainSimulationId,
                    ).firstOrNull,
                    next: todos
                        .where((n) => n.buildingId == items[i].buildingId)
                        .firstOrNull,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _draggable(BuildContext context, Opportunity o, Widget child) {
    final feedback = Material(
      elevation: 8,
      shadowColor: context.colors.shadow,
      borderRadius: BorderRadius.circular(AppSize.radius),
      child: SizedBox(width: width, child: child),
    );
    final ghost = Opacity(opacity: 0.35, child: child);
    return touch
        ? LongPressDraggable<Opportunity>(
            data: o,
            feedback: feedback,
            childWhenDragging: ghost,
            child: child,
          )
        : Draggable<Opportunity>(
            data: o,
            feedback: feedback,
            childWhenDragging: ghost,
            child: child,
          );
  }
}

/// Carte d'une piste : prix, surface, rentabilité simulée, chose à faire.
class OpportunityCard extends StatelessWidget {
  const OpportunityCard({
    super.key,
    required this.opportunity,
    this.simulation,
    this.next,
  });
  final Opportunity opportunity;
  final Simulation? simulation;

  /// Prochaine chose à faire.
  final ProjectNote? next;

  @override
  Widget build(BuildContext context) {
    final o = opportunity;
    final r = simulation?.result;
    final small = context.text.bodySmall;
    final facts = [
      if (o.surface != null) '${o.surface!.round()} m²',
      if (o.lotCount != null) '${o.lotCount} lot${o.lotCount! > 1 ? 's' : ''}',
      if (o.pricePerSqmCents != null) '${moneyShort(o.pricePerSqmCents!)}/m²',
    ];
    return AppCard(
      onTap: () => context.go(
        o.buildingId == null
            ? '/prospection/pistes/${o.id}'
            : '/prospection/projets/${o.buildingId}',
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(o.title, style: context.text.titleSmall),
          if (o.location.isNotEmpty) Text(o.location, style: small),
          if (o.askingPriceCents != null || facts.isNotEmpty) ...[
            const SizedBox(height: AppSpace.s),
            if (o.askingPriceCents != null)
              Text(
                moneyShort(o.askingPriceCents!),
                style: context.text.titleSmall?.copyWith(
                  fontFeatures: AppTheme.tabular,
                ),
              ),
            if (facts.isNotEmpty) Text(facts.join(' · '), style: small),
          ],
          if (r != null)
            Text.rich(
              TextSpan(
                text: 'Brut ${Pct.ratio(r.grossYield)} · ',
                children: [
                  TextSpan(
                    text: '${moneyShort(r.monthlyCashflowAfterTax)}/mois',
                    style: TextStyle(
                      color: cashflowTone(r.monthlyCashflowAfterTax)
                          .color(context),
                    ),
                  ),
                ],
              ),
              style: small,
            ),
          if (next case final n?) ...[
            const SizedBox(height: AppSpace.s),
            Text(
              [
                n.headline,
                if (n.dueDate != null) Dates.dayMonth(n.dueDate!),
              ].join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: small?.copyWith(
                color: n.isLateAt(DateTime.now()) ? context.colors.bad : null,
              ),
            ),
          ],
          if (o.rating > 0 || o.visits.isNotEmpty) ...[
            const SizedBox(height: AppSpace.s),
            Row(
              children: [
                if (o.rating > 0) AppRating(o.rating),
                const Spacer(),
                if (o.visits.isNotEmpty)
                  Text(
                    '${o.visits.length} visite${o.visits.length > 1 ? 's' : ''}',
                    style: small,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Pistes en attente : hors du tableau tant qu'on ne les reprend pas.
class _OnHoldView extends ConsumerWidget {
  const _OnHoldView();

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
    value: ref.watch(onHoldOpportunitiesProvider),
    builder: (list) => list.isEmpty
        ? const EmptyState(
            icon: AppIcons.hold,
            title: 'Aucun projet en attente',
            message:
                'Un bien étudié, mais dont le propriétaire n’est pas encore '
                'prêt à vendre ? Ouvrez sa piste, puis « Mettre en attente » : '
                'il est gardé ici, sans encombrer le reste de l’application, '
                'et se reprend à tout moment.',
          )
        : PageContent(
            children: [
              AppSection(
                title: 'Projets en attente',
                child: Column(
                  children: [
                    for (final (i, o) in list.indexed)
                      AppListRow(
                        first: i == 0,
                        title: o.title,
                        subtitle: [
                          [
                            if (o.location.isNotEmpty) o.location,
                            if (o.askingPriceCents != null)
                              moneyShort(o.askingPriceCents!),
                            o.status.label,
                          ].join(' · '),
                          if (o.onHoldReason.isNotEmpty) o.onHoldReason,
                          'Depuis le ${Dates.day(o.onHoldSince!)}',
                        ].join('\n'),
                        trailing: OutlinedButton(
                          onPressed: () => resumeOpportunity(context, ref, o),
                          child: const Text('Reprendre'),
                        ),
                        onTap: () => context.go(
                          o.buildingId == null
                              ? '/prospection/pistes/${o.id}'
                              : '/prospection/projets/${o.buildingId}',
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
  );
}

class _SearchesView extends ConsumerWidget {
  const _SearchesView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final searches = ref.watch(searchesProvider);
    final opps =
        ref.watch(listedOpportunitiesProvider).value ?? const <Opportunity>[];
    void add() => context.go('/prospection/recherches/nouvelle');
    return AsyncView(
      value: searches,
      builder: (list) => list.isEmpty
          ? EmptyState(
              icon: AppIcons.search,
              title: 'Aucune recherche',
              message:
                  'Une recherche fixe un objectif (type de bien, secteur, '
                  'budget, rendement visé) et regroupe les pistes '
                  'correspondantes.',
              action: OutlinedButton(
                onPressed: add,
                child: const Text('Nouvelle recherche'),
              ),
            )
          : PageContent(
              children: [
                AppSection(
                  title: 'Mes recherches',
                  action: OutlinedButton.icon(
                    onPressed: add,
                    icon: const Icon(AppIcons.add),
                    label: const Text('Nouvelle recherche'),
                  ),
                  child: Column(
                    children: [
                      for (final (i, s) in list.indexed)
                        _SearchRow(
                          search: s,
                          first: i == 0,
                          count: opps
                              .where((o) => o.searchId == s.id && !o.isShelved)
                              .length,
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _SearchRow extends StatelessWidget {
  const _SearchRow({
    required this.search,
    required this.first,
    required this.count,
  });
  final SearchMandate search;
  final bool first;
  final int count;

  @override
  Widget build(BuildContext context) {
    final s = search;
    return AppListRow(
      first: first,
      title: s.name,
      subtitle: [
        if (s.objective.isNotEmpty) s.objective,
        [
          if (s.cities.isNotEmpty) s.cities,
          if (s.budgetMaxCents != null) 'max ${moneyShort(s.budgetMaxCents!)}',
          if (s.minYieldPct != null) '≥ ${Pct.toInput(s.minYieldPct!)} % brut',
        ].join(' · '),
      ].where((x) => x.isNotEmpty).join('\n'),
      trailing: Text(
        [
          '$count piste${count > 1 ? 's' : ''}',
          if (!s.active) 'terminée',
        ].join(' · '),
        style: context.text.bodySmall,
      ),
      onTap: () => context.go('/prospection/recherches/${s.id}'),
    );
  }
}

class _SimulationsView extends ConsumerWidget {
  const _SimulationsView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sims = ref.watch(activeSimulationsProvider);
    final opps =
        ref.watch(listedOpportunitiesProvider).value ?? const <Opportunity>[];
    void add() => openNewSimulation(context, ref);
    return AsyncView(
      value: sims,
      builder: (list) => list.isEmpty
          ? EmptyState(
              icon: AppIcons.simulation,
              title: 'Aucune simulation',
              message:
                  'Lancez-en une depuis une piste ou en simulation rapide.',
              action: OutlinedButton(
                onPressed: add,
                child: const Text('Simulation rapide'),
              ),
            )
          : PageContent(
              children: [
                AppSection(
                  title: 'Mes simulations',
                  action: OutlinedButton.icon(
                    onPressed: add,
                    icon: const Icon(AppIcons.add),
                    label: const Text('Simulation rapide'),
                  ),
                  child: Column(
                    children: [
                      for (final (i, s) in list.indexed)
                        SimulationRow(
                          simulation: s,
                          first: i == 0,
                          detail:
                              opps
                                  .where((o) => o.id == s.opportunityId)
                                  .firstOrNull
                                  ?.title ??
                              'Sans piste',
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
