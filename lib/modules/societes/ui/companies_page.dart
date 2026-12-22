import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../location/location_providers.dart';
import '../../location/models/lease.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/models/property.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../../patrimoine/ui/building_style.dart';
import '../models/company.dart';
import '../societes_providers.dart';

/// Les structures qui détiennent le patrimoine : SCI, nom propre…
class CompaniesPage extends ConsumerWidget {
  const CompaniesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final companies = ref.watch(companiesProvider);
    final buildings =
        ref.watch(portfolioBuildingsProvider).value ?? const <Building>[];
    final lots = ref.watch(propertiesProvider).value ?? const <Property>[];
    final leases = ref.watch(leasesProvider).value ?? const <Lease>[];
    void add() => context.go('/societes/nouvelle');

    return PageScaffold(
      title: 'Sociétés',
      primary: PrimaryAction(label: 'Ajouter une société', onPressed: add),
      children: [
        AsyncView(
          value: companies,
          builder: (list) {
            if (list.isEmpty) {
              return EmptyState(
                icon: AppIcons.company,
                title: 'Aucune société',
                message:
                    'Créez vos SCI pour y rattacher vos immeubles. Les '
                    'quittances sont alors émises au nom de la société.',
                action: OutlinedButton(
                  onPressed: add,
                  child: const Text('Ajouter une société'),
                ),
              );
            }
            Widget row(int i, Company c) {
              final owned = buildings
                  .where((b) => b.companyId == c.id)
                  .map((b) => b.id)
                  .toSet();
              final stats = OccupancyStats(
                lots.where((l) => owned.contains(l.buildingId)).toList(),
                leases,
              );
              return AppListRow(
                first: i == 0,
                icon: c.isPersonal ? AppIcons.person : AppIcons.company,
                title: c.name,
                subtitle: [
                  if (!c.isPersonal) c.kind.label,
                  '${owned.length} immeuble${owned.length > 1 ? 's' : ''}',
                  '${stats.lotCount} lot${stats.lotCount > 1 ? 's' : ''}',
                ].join(' · '),
                trailing: stats.monthlyTotalCents == 0
                    ? const Icon(AppIcons.chevron)
                    : AmountStack(
                        Money.format(stats.monthlyTotalCents),
                        detail: 'par mois',
                      ),
                onTap: () => context.go('/societes/${c.id}'),
              );
            }

            return Column(
              children: [for (final (i, c) in list.indexed) row(i, c)],
            );
          },
        ),
      ],
    );
  }
}
