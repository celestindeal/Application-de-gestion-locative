import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format.dart';
import '../../core/ui/ui.dart';
import '../../data/providers.dart';
import '../location/location_providers.dart';
import '../location/models/lease.dart';
import '../location/ui/rent_month_view.dart';
import '../parametres/models/landlord_settings.dart';
import '../patrimoine/models/building.dart';
import '../patrimoine/models/property.dart';
import '../patrimoine/patrimoine_providers.dart';
import '../patrimoine/ui/building_style.dart';
import '../societes/models/company.dart';
import '../societes/societes_providers.dart';
import '../location/ui/letting_card.dart';
import 'upcoming_card.dart';

/// Accueil : chiffres clés du périmètre et loyers du mois (le geste du
/// quotidien reste en un clic).
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings =
        ref.watch(settingsProvider).value ?? const LandlordSettings();
    final buildings =
        ref.watch(scopedBuildingsProvider).value ?? const <Building>[];
    final lots =
        ref.watch(scopedPropertiesProvider).value ?? const <Property>[];
    final leases = ref.watch(scopedLeasesProvider).value ?? const <Lease>[];
    final company = ref.watch(scopedCompanyProvider);
    final stats = OccupancyStats(lots, leases);
    final vacant = stats.lotCount - stats.occupied;

    return PageScaffold(
      title: company == null ? 'Accueil' : 'Accueil · ${company.name}',
      scrollable: true,
      body: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SetupChecklist(
              settings: settings,
              incompleteLandlords: _incompleteLandlords(
                buildings,
                ref.watch(companiesProvider).value ?? const <Company>[],
              ),
              hasBuildings: buildings.isNotEmpty,
              hasLeases: leases.isNotEmpty,
            ),
            StatGrid(
              children: [
                StatCard(
                  label: 'Immeubles',
                  value: '${buildings.length}',
                  icon: Icons.domain,
                  caption: '${stats.lotCount} lots',
                  onTap: () => context.go('/patrimoine'),
                ),
                StatCard(
                  label: 'Occupation',
                  value: stats.occupancyLabel,
                  icon: Icons.pie_chart_outline,
                  color: AppTokens.location,
                  progress: stats.occupancy,
                  caption: stats.lotCount == 0
                      ? 'Aucun lot'
                      : vacant > 0
                      ? '$vacant lot${vacant > 1 ? 's' : ''} vacant${vacant > 1 ? 's' : ''}'
                      : 'Tout est loué',
                ),
                StatCard(
                  label: 'Loyers mensuels',
                  value: Money.format(stats.monthlyTotalCents),
                  icon: Icons.euro,
                  caption:
                      '${Money.format(stats.monthlyRentCents)} hors charges',
                ),
                StatCard(
                  label: 'Loyers annuels',
                  value: Money.format(stats.monthlyRentCents * 12),
                  icon: Icons.calendar_month_outlined,
                  color: AppTokens.acquisition,
                  caption: 'Hors charges, baux en cours',
                ),
              ],
            ),
            const SizedBox(height: 12),
            // Priorité : que les lots prêts soient loués.
            const LettingPrioritiesCard(),
            const UpcomingCard(),
            const RentMonthView(),
          ],
        ),
      ),
    );
  }
}

/// Guide de démarrage tant que la configuration n'est pas complète.
/// Propriétaires d'immeubles (sociétés ou nom propre) dont le nom ou
/// l'adresse de bailleur manque.
List<Company> _incompleteLandlords(
  List<Building> buildings,
  List<Company> companies,
) {
  final ids = {for (final b in buildings) b.companyId};
  return [
    for (final c in companies)
      if (ids.contains(c.id) && !c.hasLandlordIdentity) c,
  ];
}

class _SetupChecklist extends StatelessWidget {
  const _SetupChecklist({
    required this.settings,
    required this.incompleteLandlords,
    required this.hasBuildings,
    required this.hasLeases,
  });

  final LandlordSettings settings;
  final List<Company> incompleteLandlords;
  final bool hasBuildings;
  final bool hasLeases;

  @override
  Widget build(BuildContext context) {
    final steps = [
      (
        incompleteLandlords.length == 1
            ? 'Compléter le bailleur : ${incompleteLandlords.single.name} '
                  '(nom et adresse sur les quittances)'
            : 'Compléter les coordonnées de bailleur de vos sociétés',
        incompleteLandlords.isEmpty,
        incompleteLandlords.length == 1
            ? '/societes/${incompleteLandlords.single.id}'
            : '/societes',
      ),
      (
        'Connecter Gmail pour l\'envoi des quittances',
        settings.isGmailConfigured,
        '/parametres',
      ),
      ('Ajouter un immeuble et ses lots', hasBuildings, '/patrimoine'),
      ('Créer un bail (lot + locataire + loyer)', hasLeases, '/patrimoine'),
    ];
    if (steps.every((s) => s.$2)) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text(
                'Pour bien démarrer',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            for (final (label, done, route) in steps)
              ListTile(
                dense: true,
                leading: Icon(
                  done ? Icons.check_circle : Icons.radio_button_unchecked,
                ),
                title: Text(
                  label,
                  style: done
                      ? const TextStyle(decoration: TextDecoration.lineThrough)
                      : null,
                ),
                onTap: done ? null : () => context.go(route),
              ),
          ],
        ),
      ),
    );
  }
}
