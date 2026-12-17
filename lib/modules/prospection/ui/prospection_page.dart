import 'package:flutter/material.dart' hide Simulation;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../models/opportunity.dart';
import '../models/search_mandate.dart';
import '../models/simulation.dart';
import '../prospection_providers.dart';
import 'project_actions.dart';
import 'prospection_actions.dart';

/// Prospection : tableau des pistes, recherches, simulations.
class ProspectionPage extends ConsumerStatefulWidget {
  const ProspectionPage({super.key, this.initialTab});
  final String? initialTab;

  @override
  ConsumerState<ProspectionPage> createState() => _ProspectionPageState();
}

class _ProspectionPageState extends ConsumerState<ProspectionPage> {
  static const _tabs = ['pistes', 'recherches', 'simulations'];

  /// Filtre par recherche (null = toutes).
  String? _searchId;
  bool _showAbandoned = false;

  @override
  Widget build(BuildContext context) {
    final index = _tabs.indexOf(widget.initialTab ?? '');
    final searches =
        ref.watch(searchesProvider).value ?? const <SearchMandate>[];
    return DefaultTabController(
      key: ValueKey(widget.initialTab),
      length: _tabs.length,
      initialIndex: index < 0 ? 0 : index,
      child: Builder(
        builder: (context) {
          return PageScaffold(
            title: 'Prospection',
            maxWidth: double.infinity,
            actions: [
              TextButton.icon(
                onPressed: () => openNewSimulation(context, ref),
                icon: const Icon(Icons.calculate_outlined),
                label: const Text('Simulateur'),
              ),
            ],
            floatingActionButton: FloatingActionButton.extended(
              onPressed: () => context.go(
                '/prospection/pistes/nouvelle${_searchId == null ? '' : '?recherche=$_searchId'}',
              ),
              icon: const Icon(Icons.add_location_alt_outlined),
              label: const Text('Nouvelle piste'),
            ),
            bottom: const TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
                Tab(icon: Icon(Icons.view_kanban_outlined), text: 'Pistes'),
                Tab(icon: Icon(Icons.manage_search), text: 'Recherches'),
                Tab(icon: Icon(Icons.calculate_outlined), text: 'Simulations'),
              ],
            ),
            body: TabBarView(
              children: [
                Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          ChoiceChip(
                            label: const Text('Toutes les recherches'),
                            selected: _searchId == null,
                            onSelected: (_) => setState(() => _searchId = null),
                          ),
                          for (final s in searches.where((s) => s.active))
                            ChoiceChip(
                              label: Text(s.name),
                              selected: _searchId == s.id,
                              onSelected: (_) =>
                                  setState(() => _searchId = s.id),
                            ),
                          FilterChip(
                            label: const Text('Abandonnées'),
                            selected: _showAbandoned,
                            onSelected: (v) =>
                                setState(() => _showAbandoned = v),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: _Board(
                        searchId: _searchId,
                        showAbandoned: _showAbandoned,
                      ),
                    ),
                  ],
                ),
                const _SearchesView(),
                const _SimulationsView(),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Tableau Kanban : une colonne par étape, glisser-déposer pour avancer.
class _Board extends ConsumerWidget {
  const _Board({required this.searchId, required this.showAbandoned});
  final String? searchId;
  final bool showAbandoned;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(opportunitiesProvider);
    final sims = ref.watch(simulationsProvider).value ?? const <Simulation>[];
    return AsyncView(
      value: all,
      builder: (list) {
        final filtered = list
            .where((o) => searchId == null || o.searchId == searchId)
            .toList();
        if (filtered.isEmpty) {
          return EmptyState(
            icon: Icons.travel_explore,
            title: 'Aucune piste',
            message:
                'Chaque piste est un projet : ses lots, ses travaux envisagés, '
                'ses simulations et son suivi d\'achat. Faites-la avancer de '
                'colonne en colonne : « Acquis » l\'ajoute au patrimoine.',
            action: FilledButton.icon(
              onPressed: () => context.go('/prospection/pistes/nouvelle'),
              icon: const Icon(Icons.add),
              label: const Text('Nouvelle piste'),
            ),
          );
        }
        final statuses = [
          ...OpportunityStatus.pipeline,
          if (showAbandoned) OpportunityStatus.abandonne,
        ];
        final touch = !context.isWide;
        return LayoutBuilder(
          builder: (context, c) {
            // Toutes les colonnes tiennent : pas de défilement horizontal.
            final fit = (c.maxWidth - 16) / statuses.length - 8;
            final width = fit >= 200 ? fit : (touch ? 250.0 : 260.0);
            return _HorizontalScroll(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final s in statuses)
                    _Column(
                      status: s,
                      items: filtered.where((o) => o.status == s).toList(),
                      simulations: sims,
                      width: width,
                      touch: touch,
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
    thumbVisibility: true,
    child: SingleChildScrollView(
      controller: _controller,
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 88),
      child: widget.child,
    ),
  );
}

class _Column extends ConsumerWidget {
  const _Column({
    required this.status,
    required this.items,
    required this.simulations,
    required this.width,
    required this.touch,
  });

  final OpportunityStatus status;
  final List<Opportunity> items;
  final List<Simulation> simulations;
  final double width;
  final bool touch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final color = opportunityColor(status);
    return DragTarget<Opportunity>(
      // Une piste acquise est au patrimoine : elle ne bouge plus.
      onWillAcceptWithDetails: (d) =>
          d.data.status != status && d.data.status != OpportunityStatus.acquis,
      // « Acquis » ouvre la fenêtre du passage au patrimoine.
      onAcceptWithDetails: (d) => moveOpportunity(context, ref, d.data, status),
      builder: (context, candidates, _) => Container(
        width: width,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: candidates.isNotEmpty
              ? color.withValues(alpha: 0.10)
              : theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(AppTokens.radius),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      status.label,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text('${items.length}', style: theme.textTheme.labelMedium),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
                children: [
                  for (final o in items)
                    _draggable(
                      o,
                      OpportunityCard(
                        opportunity: o,
                        simulation: simulations
                            .where((s) => s.opportunityId == o.id)
                            .firstOrNull,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _draggable(Opportunity o, Widget child) {
    final feedback = Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(AppTokens.radius),
      child: SizedBox(width: width - 12, child: child),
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

/// Carte d'une piste : prix, surface, rentabilité simulée.
class OpportunityCard extends StatelessWidget {
  const OpportunityCard({
    super.key,
    required this.opportunity,
    this.simulation,
  });
  final Opportunity opportunity;
  final Simulation? simulation;

  @override
  Widget build(BuildContext context) {
    final o = opportunity;
    final theme = Theme.of(context);
    final r = simulation?.result;
    final small = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTokens.radius),
        onTap: () => context.go(
          o.buildingId == null
              ? '/prospection/pistes/${o.id}'
              : '/prospection/projets/${o.buildingId}',
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(o.title, style: theme.textTheme.titleSmall),
              if (o.location.isNotEmpty) Text(o.location, style: small),
              const SizedBox(height: 6),
              Wrap(
                spacing: 10,
                runSpacing: 2,
                children: [
                  if (o.askingPriceCents != null)
                    Text(
                      moneyShort(o.askingPriceCents!),
                      style: theme.textTheme.labelLarge,
                    ),
                  if (o.surface != null)
                    Text('${o.surface!.round()} m²', style: small),
                  if (o.pricePerSqmCents != null)
                    Text('${moneyShort(o.pricePerSqmCents!)}/m²', style: small),
                  if (o.lotCount != null)
                    Text(
                      '${o.lotCount} lot${o.lotCount! > 1 ? 's' : ''}',
                      style: small,
                    ),
                ],
              ),
              if (r != null) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    StatusChip(
                      'Brut ${Pct.ratio(r.grossYield)}',
                      color: AppTokens.acquisition,
                    ),
                    StatusChip(
                      'CF ${moneyShort(r.monthlyCashflowAfterTax)}/mois',
                      color: r.monthlyCashflowAfterTax >= 0
                          ? AppTokens.location
                          : theme.colorScheme.error,
                    ),
                  ],
                ),
              ],
              if (o.rating > 0 || o.visits.isNotEmpty) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    for (var k = 1; k <= 5; k++)
                      Icon(
                        k <= o.rating ? Icons.star : Icons.star_border,
                        size: 14,
                        color: Colors.amber.shade700,
                      ),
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
        ),
      ),
    );
  }
}

class _SearchesView extends ConsumerWidget {
  const _SearchesView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final searches = ref.watch(searchesProvider);
    final opps =
        ref.watch(opportunitiesProvider).value ?? const <Opportunity>[];
    return AsyncView(
      value: searches,
      builder: (list) => ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.tonalIcon(
              onPressed: () => context.go('/prospection/recherches/nouvelle'),
              icon: const Icon(Icons.add),
              label: const Text('Nouvelle recherche'),
            ),
          ),
          if (list.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Une recherche fixe un objectif (type de bien, secteur, budget, '
                'rendement visé) et regroupe les pistes correspondantes.',
                textAlign: TextAlign.center,
              ),
            ),
          for (final s in list)
            Card(
              margin: const EdgeInsets.symmetric(vertical: 4),
              child: ListTile(
                leading: Icon(
                  Icons.manage_search,
                  color: s.active ? AppTokens.prospection : null,
                ),
                title: Text(s.name),
                subtitle: Text(
                  [
                    if (s.objective.isNotEmpty) s.objective,
                    [
                      if (s.cities.isNotEmpty) s.cities,
                      if (s.budgetMaxCents != null)
                        'max ${moneyShort(s.budgetMaxCents!)}',
                      if (s.minYieldPct != null)
                        '≥ ${Pct.toInput(s.minYieldPct!)} % brut',
                    ].join(' · '),
                  ].where((x) => x.isNotEmpty).join('\n'),
                ),
                trailing: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${opps.where((o) => o.searchId == s.id).length} pistes',
                    ),
                    if (!s.active) const Text('Terminée'),
                  ],
                ),
                onTap: () => context.go('/prospection/recherches/${s.id}'),
              ),
            ),
        ],
      ),
    );
  }
}

class _SimulationsView extends ConsumerWidget {
  const _SimulationsView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sims = ref.watch(simulationsProvider);
    final opps =
        ref.watch(opportunitiesProvider).value ?? const <Opportunity>[];
    return AsyncView(
      value: sims,
      builder: (list) => ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.tonalIcon(
              onPressed: () => openNewSimulation(context, ref),
              icon: const Icon(Icons.calculate_outlined),
              label: const Text('Simulation rapide'),
            ),
          ),
          if (list.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Aucune simulation. Lancez-en une depuis une piste ou en '
                'simulation rapide.',
                textAlign: TextAlign.center,
              ),
            ),
          for (final s in list)
            Builder(
              builder: (context) {
                final r = s.result;
                final opp = opps
                    .where((o) => o.id == s.opportunityId)
                    .firstOrNull;
                return Card(
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  child: ListTile(
                    leading: const Icon(Icons.calculate_outlined),
                    title: Text(s.name),
                    subtitle: Text(
                      '${opp?.title ?? 'Sans piste'} · '
                      '${moneyShort(s.inputs.priceCents)} · '
                      'brut ${Pct.ratio(r.grossYield)}',
                    ),
                    trailing: Text(
                      '${Money.format(r.monthlyCashflowAfterTax)}/mois',
                    ),
                    onTap: () => context.go('/prospection/simulations/${s.id}'),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}
