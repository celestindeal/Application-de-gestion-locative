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
    final theme = Theme.of(context);
    void add() => context.go('/societes/nouvelle');

    return PageScaffold(
      title: 'Sociétés',
      maxWidth: AppTokens.formWidth,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: add,
        icon: const Icon(Icons.add_business_outlined),
        label: const Text('Ajouter une société'),
      ),
      body: AsyncView(
        value: companies,
        builder: (list) {
          if (list.isEmpty) {
            return EmptyState(
              icon: Icons.business_outlined,
              title: 'Aucune société',
              message:
                  'Créez vos SCI pour y rattacher vos immeubles. Les '
                  'quittances sont alors émises au nom de la société.',
              action: FilledButton.icon(
                onPressed: add,
                icon: const Icon(Icons.add_business_outlined),
                label: const Text('Ajouter une société'),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
            children: [
              for (final c in list)
                Builder(
                  builder: (context) {
                    final owned = buildings
                        .where((b) => b.companyId == c.id)
                        .map((b) => b.id)
                        .toSet();
                    final stats = OccupancyStats(
                      lots.where((l) => owned.contains(l.buildingId)).toList(),
                      leases,
                    );
                    return Card(
                      margin: const EdgeInsets.symmetric(vertical: 5),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 6,
                        ),
                        leading: CircleAvatar(
                          child: Icon(
                            c.isPersonal
                                ? Icons.person_outline
                                : Icons.business_outlined,
                          ),
                        ),
                        title: Text(c.name),
                        subtitle: Text(
                          '${c.isPersonal ? '' : '${c.kind.label} · '}${owned.length} immeuble'
                          '${owned.length > 1 ? 's' : ''} · '
                          '${stats.lotCount} lot${stats.lotCount > 1 ? 's' : ''}',
                        ),
                        trailing: stats.monthlyTotalCents == 0
                            ? const Icon(Icons.chevron_right)
                            : Text(
                                '${Money.format(stats.monthlyTotalCents)}/mois',
                                style: theme.textTheme.labelLarge,
                              ),
                        onTap: () => context.go('/societes/${c.id}'),
                      ),
                    );
                  },
                ),
            ],
          );
        },
      ),
    );
  }
}
