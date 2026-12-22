import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../location/letting.dart';
import '../../location/location_providers.dart';
import '../../location/ui/letting_card.dart';
import '../../location/models/lease.dart';
import '../../societes/models/company.dart';
import '../../societes/societes_providers.dart';
import '../models/building.dart';
import '../models/property.dart';
import '../patrimoine_providers.dart';
import 'building_style.dart';

/// Patrimoine : les immeubles, regroupés par société.
class BuildingsPage extends ConsumerWidget {
  const BuildingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final buildingsAsync = ref.watch(scopedBuildingsProvider);
    final lots =
        ref.watch(scopedPropertiesProvider).value ?? const <Property>[];
    final leases = ref.watch(leasesProvider).value ?? const <Lease>[];
    final companies = ref.watch(companiesProvider).value ?? const <Company>[];
    final allLots = ref.watch(propertiesProvider).value ?? const <Property>[];
    final letting = ref.watch(lettingPrioritiesProvider);

    void add() => context.go('/patrimoine/nouveau');
    final projects = ref.watch(projectBuildingsProvider).length;
    // Les projets (pistes en cours) vivent dans Prospection jusqu'à l'achat.
    final projectsBanner = projects == 0
        ? null
        : Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: ListTile(
              leading: const Icon(
                Icons.travel_explore,
                color: AppTokens.prospection,
              ),
              title: Text(
                '$projects projet${projects > 1 ? 's' : ''} en cours d’achat',
              ),
              subtitle: const Text(
                'Ils rejoignent le patrimoine au passage en acquis.',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.go('/prospection'),
            ),
          );

    return PageScaffold(
      title: 'Immeubles & lots',
      floatingActionButton: FloatingActionButton.extended(
        onPressed: add,
        icon: const Icon(Icons.add),
        label: const Text('Ajouter un immeuble'),
      ),
      body: AsyncView(
        value: buildingsAsync,
        builder: (buildings) {
          if (buildings.isEmpty) {
            return EmptyState(
              icon: Icons.domain_outlined,
              title: 'Aucun immeuble pour le moment',
              message:
                  'Un immeuble regroupe des lots (appartements, parkings, '
                  'locaux). Une maison seule est un immeuble à un lot. Un '
                  'bien à acheter se suit d’abord dans Prospection.',
              action: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: add,
                    icon: const Icon(Icons.add),
                    label: const Text('Ajouter un immeuble'),
                  ),
                  if (projects > 0)
                    OutlinedButton.icon(
                      onPressed: () => context.go('/prospection'),
                      icon: const Icon(Icons.travel_explore),
                      label: Text('$projects projet${projects > 1 ? 's' : ''}'),
                    ),
                ],
              ),
            );
          }
          final stats = OccupancyStats(lots, leases);
          final groups = <Company?, List<Building>>{};
          for (final b in buildings) {
            final c = companies.where((c) => c.id == b.companyId).firstOrNull;
            groups.putIfAbsent(c, () => []).add(b);
          }
          final showGroups = groups.length > 1 || companies.length > 1;

          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
            children: [
              if (letting.isNotEmpty) ...const [
                AppThemeScope(child: LettingPrioritiesSection()),
                SizedBox(height: AppSpace.xl),
              ],
              ?projectsBanner,
              StatGrid(
                children: [
                  StatCard(
                    label: 'Immeubles',
                    value: '${buildings.length}',
                    icon: Icons.domain,
                  ),
                  StatCard(
                    label: 'Lots',
                    value: '${stats.lotCount}',
                    icon: Icons.door_front_door_outlined,
                    caption: '${stats.occupied} loués',
                  ),
                  StatCard(
                    label: 'Occupation',
                    value: stats.occupancyLabel,
                    icon: Icons.pie_chart_outline,
                    color: AppTokens.location,
                    progress: stats.occupancy,
                  ),
                  StatCard(
                    label: 'Loyers mensuels',
                    value: Money.format(stats.monthlyTotalCents),
                    icon: Icons.euro,
                    caption:
                        '${Money.format(stats.monthlyRentCents)} hors charges',
                  ),
                ],
              ),
              for (final entry in groups.entries) ...[
                if (showGroups)
                  SectionTitle(
                    entry.key == null
                        ? 'Sans société'
                        : '${entry.key!.name} · ${entry.key!.kind.label}',
                  )
                else
                  const SizedBox(height: 12),
                for (final b in entry.value)
                  _BuildingCard(
                    building: b,
                    letting: letting
                        .where((i) => i.building.id == b.id)
                        .toList(),
                    stats: OccupancyStats(
                      allLots.where((l) => l.buildingId == b.id).toList(),
                      leases,
                    ),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _BuildingCard extends StatelessWidget {
  const _BuildingCard({
    required this.building,
    required this.stats,
    required this.letting,
  });
  final Building building;
  final OccupancyStats stats;

  /// Lots de l'immeuble à louer en priorité.
  final List<LettingItem> letting;

  /// « 2 à louer », « 1 reloué », « 1 fin de bail » : priorités visibles
  /// sur la carte de l'immeuble.
  List<(String, Color)> _lettingChips(BuildContext context) {
    int count(bool Function(LettingItem) f) => letting.where(f).length;
    final vacant = count((i) => i.need == LettingNeed.vacant && !i.relet);
    final relet = count((i) => i.need == LettingNeed.vacant && i.relet);
    final ending = count((i) => i.need == LettingNeed.ending);
    return [
      if (vacant > 0) ('$vacant à louer', Theme.of(context).colorScheme.error),
      if (relet > 0)
        ('$relet reloué${relet > 1 ? 's' : ''}', AppTokens.location),
      if (ending > 0)
        ('$ending fin${ending > 1 ? 's' : ''} de bail', AppTokens.travaux),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final b = building;
    final urgent = letting.any((i) => i.need == LettingNeed.vacant && !i.relet);
    return Card(
      shape: urgent
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTokens.radius),
              side: BorderSide(color: theme.colorScheme.error, width: 1.5),
            )
          : null,
      margin: const EdgeInsets.symmetric(vertical: 5),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.go('/patrimoine/${b.id}'),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: b.status.color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.domain, color: b.status.color),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(b.name, style: theme.textTheme.titleMedium),
                    if (b.fullAddress.isNotEmpty)
                      Text(
                        b.fullAddress,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        StatusChip(
                          b.status.label,
                          color: b.status.color,
                          icon: b.status.icon,
                        ),
                        Text(
                          '${stats.lotCount} lot${stats.lotCount > 1 ? 's' : ''}'
                          ' · ${stats.occupied} loué${stats.occupied > 1 ? 's' : ''}',
                          style: theme.textTheme.bodySmall,
                        ),
                        for (final (label, color) in _lettingChips(context))
                          StatusChip(label, color: color),
                      ],
                    ),
                  ],
                ),
              ),
              if (stats.monthlyTotalCents > 0)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Text(
                    '${Money.format(stats.monthlyTotalCents)}/mois',
                    style: theme.textTheme.labelLarge,
                  ),
                ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}
