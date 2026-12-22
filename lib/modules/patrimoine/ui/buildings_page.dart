import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../location/letting.dart';
import '../../location/location_providers.dart';
import '../../location/models/lease.dart';
import '../../societes/models/company.dart';
import '../../societes/societes_providers.dart';
import '../models/building.dart';
import '../models/property.dart';
import '../../prospection/prospection_providers.dart';
import '../patrimoine_providers.dart';
import 'building_style.dart';

/// Patrimoine : tableau des immeubles, groupés par propriétaire. Les chiffres
/// globaux sont sur l'Accueil.
class BuildingsPage extends ConsumerWidget {
  const BuildingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final buildingsAsync = ref.watch(scopedBuildingsProvider);
    final leases = ref.watch(leasesProvider).value ?? const <Lease>[];
    final companies = ref.watch(companiesProvider).value ?? const <Company>[];
    final lots = ref.watch(propertiesProvider).value ?? const <Property>[];
    final letting = ref.watch(lettingPrioritiesProvider);
    final projects = ref.watch(projectBuildingsProvider).length;

    void add() => context.go('/patrimoine/nouveau');

    return PageScaffold(
      title: 'Immeubles & lots',
      primary: PrimaryAction(label: 'Ajouter un immeuble', onPressed: add),
      children: [
        AsyncView(
          value: buildingsAsync,
          builder: (buildings) => buildings.isEmpty
              ? EmptyState(
                  icon: AppIcons.building,
                  title: 'Aucun immeuble pour le moment',
                  message:
                      'Un immeuble regroupe des lots (appartements, parkings, '
                      'locaux). Une maison seule est un immeuble à un lot. Un '
                      'bien à acheter se suit d’abord dans Prospection.',
                  action: OutlinedButton(
                    onPressed: add,
                    child: const Text('Ajouter un immeuble'),
                  ),
                )
              : _BuildingsTable(
                  groups: _byOwner(buildings, companies),
                  showOwners: companies.length > 1,
                  rowOf: (b) => _BuildingData(
                    building: b,
                    stats: OccupancyStats(
                      lots.where((l) => l.buildingId == b.id).toList(),
                      leases,
                    ),
                    letting: letting
                        .where((i) => i.building.id == b.id)
                        .toList(),
                  ),
                ),
        ),
        // Les projets (pistes en cours) vivent dans Prospection jusqu'à
        // l'achat.
        if (projects > 0)
          AppListRow(
            first: true,
            icon: AppIcons.prospection,
            title:
                '$projects projet${projects > 1 ? 's' : ''} en cours d’achat',
            subtitle: 'Ils rejoignent le patrimoine au passage en acquis.',
            trailing: const Icon(AppIcons.chevron),
            onTap: () => context.go('/prospection'),
          ),
      ],
    );
  }

  static Map<Company?, List<Building>> _byOwner(
    List<Building> buildings,
    List<Company> companies,
  ) {
    final groups = <Company?, List<Building>>{};
    for (final b in buildings) {
      final c = companies.where((c) => c.id == b.companyId).firstOrNull;
      groups.putIfAbsent(c, () => []).add(b);
    }
    return groups;
  }
}

class _BuildingData {
  const _BuildingData({
    required this.building,
    required this.stats,
    required this.letting,
  });
  final Building building;
  final OccupancyStats stats;

  /// Lots de l'immeuble à louer en priorité.
  final List<LettingItem> letting;

  String get lotLabel =>
      '${stats.lotCount} lot${stats.lotCount > 1 ? 's' : ''}';

  /// « 2 à louer », « 1 fin de bail »… ou « Tout loué ».
  (String, AppTone, String?) get occupancy {
    int count(bool Function(LettingItem) f) => letting.where(f).length;
    final vacant = count((i) => i.need == LettingNeed.vacant && !i.relet);
    final relet = count((i) => i.need == LettingNeed.vacant && i.relet);
    final ending = count((i) => i.need == LettingNeed.ending);
    final parts = [
      if (vacant > 0) ('$vacant à louer', AppTone.bad),
      if (ending > 0)
        ('$ending fin${ending > 1 ? 's' : ''} de bail', AppTone.warn),
      if (relet > 0) ('$relet reloué${relet > 1 ? 's' : ''}', AppTone.ok),
    ];
    if (parts.isNotEmpty) {
      final rest = parts.skip(1).map((p) => p.$1).join(', ');
      return (parts.first.$1, parts.first.$2, rest.isEmpty ? null : rest);
    }
    if (stats.lotCount == 0) return ('Aucun lot', AppTone.neutral, null);
    if (stats.occupied == stats.lotCount) {
      return ('Tout loué', AppTone.ok, null);
    }
    return (
      '${stats.occupied} loué${stats.occupied > 1 ? 's' : ''} '
          'sur ${stats.lotCount}',
      AppTone.neutral,
      null,
    );
  }
}

class _BuildingsTable extends StatelessWidget {
  const _BuildingsTable({
    required this.groups,
    required this.showOwners,
    required this.rowOf,
  });
  final Map<Company?, List<Building>> groups;
  final bool showOwners;
  final _BuildingData Function(Building) rowOf;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final table = box.maxWidth >= AppSize.narrowContent;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (table) const _HeaderRow(),
          for (final (i, group) in groups.entries.indexed) ...[
            if (showOwners) _OwnerRow(group.key, first: i == 0 && !table),
            for (final b in group.value) _BuildingRow(rowOf(b), table: table),
          ],
        ],
      );
    },
  );
}

/// Colonnes communes à l'en-tête et aux lignes.
class _Columns extends StatelessWidget {
  const _Columns({
    required this.name,
    required this.stage,
    required this.lots,
    required this.occupancy,
    required this.rent,
  });
  final Widget name;
  final Widget stage;
  final Widget lots;
  final Widget occupancy;
  final Widget rent;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(flex: 5, child: name),
      const SizedBox(width: AppSpace.l),
      Expanded(flex: 2, child: stage),
      const SizedBox(width: AppSpace.l),
      SizedBox(width: AppSpace.section, child: lots),
      const SizedBox(width: AppSpace.xl),
      Expanded(flex: 3, child: occupancy),
      const SizedBox(width: AppSpace.l),
      Expanded(flex: 2, child: rent),
    ],
  );
}

class _HeaderRow extends StatelessWidget {
  const _HeaderRow();

  @override
  Widget build(BuildContext context) {
    final style = context.text.bodySmall;
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.colors.line)),
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.s,
        vertical: AppSpace.s,
      ),
      child: _Columns(
        name: Text('Immeuble', style: style),
        stage: Text('Étape', style: style),
        lots: AmountText('Lots', style: style),
        occupancy: Text('Occupation', style: style),
        rent: AmountText('Loyer mensuel', style: style),
      ),
    );
  }
}

/// Propriétaire : ouvre sa fiche.
class _OwnerRow extends StatelessWidget {
  const _OwnerRow(this.company, {required this.first});
  final Company? company;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final c = company;
    return Padding(
      padding: EdgeInsets.only(top: first ? 0 : AppSpace.l),
      child: AppRow(
        onTap: c == null ? null : () => context.go('/societes/${c.id}'),
        minHeight: AppSize.control + AppSpace.xs,
        child: Text.rich(
          TextSpan(
            text: c?.name ?? 'Sans société',
            style: context.text.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
            children: [
              if (c != null && !c.isPersonal)
                TextSpan(
                  text: '  ${c.kind.label}',
                  style: context.text.bodySmall,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BuildingRow extends StatelessWidget {
  const _BuildingRow(this.data, {required this.table});
  final _BuildingData data;
  final bool table;

  @override
  Widget build(BuildContext context) {
    final b = data.building;
    final (label, tone, detail) = data.occupancy;
    final rent = data.stats.monthlyTotalCents == 0
        ? '—'
        : Money.format(data.stats.monthlyTotalCents);
    void open() => context.go('/patrimoine/${b.id}');

    if (!table) {
      return AppRow(
        onTap: open,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.s,
          vertical: AppSpace.m,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(b.name, style: context.text.titleSmall)),
                const SizedBox(width: AppSpace.m),
                AmountText(rent, style: context.text.titleSmall),
              ],
            ),
            Text(
              [data.lotLabel, b.status.label].join(' · '),
              style: context.text.bodySmall,
            ),
            StatusText(label, tone: tone, detail: detail),
          ],
        ),
      );
    }
    return AppRow(
      onTap: open,
      child: _Columns(
        name: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(b.name, style: context.text.titleSmall),
            if (b.fullAddress.isNotEmpty)
              Text(
                b.fullAddress,
                style: context.text.bodySmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
        stage: Text(b.status.label, style: context.text.bodyMedium),
        lots: AmountText('${data.stats.lotCount}'),
        occupancy: StatusText(label, tone: tone, detail: detail),
        rent: AmountText(rent),
      ),
    );
  }
}
