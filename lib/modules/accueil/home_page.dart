import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format.dart';
import '../../core/ui/ui.dart';
import '../../data/providers.dart';
import '../location/location_providers.dart';
import '../location/letting.dart';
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
import 'upcoming_section.dart';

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

    final letting = ref.watch(lettingPrioritiesProvider);
    final upcoming = ref.watch(upcomingItemsProvider);
    final checklist = _setupSteps(
      settings: settings,
      incompleteLandlords: _incompleteLandlords(
        buildings,
        ref.watch(companiesProvider).value ?? const <Company>[],
      ),
      hasBuildings: buildings.isNotEmpty,
      hasLeases: leases.isNotEmpty,
    );

    return AppThemeScope(
      child: AppPage(
        title: company == null ? 'Accueil' : 'Accueil · ${company.name}',
        subtitle: Dates.weekday(DateTime.now()),
        children: [
          if (checklist.any((s) => !s.done)) _SetupChecklist(checklist),
          MetricsLine([
            Metric(
              'Immeubles',
              '${buildings.length}',
              caption: '${stats.lotCount} lot${stats.lotCount > 1 ? 's' : ''}',
              onTap: () => context.go('/patrimoine'),
            ),
            Metric(
              'Occupation',
              stats.occupancyLabel,
              caption: stats.lotCount == 0
                  ? 'Aucun lot'
                  : vacant > 0
                  ? '$vacant lot${vacant > 1 ? 's' : ''} vacant${vacant > 1 ? 's' : ''}'
                  : 'Tout est loué',
            ),
            Metric(
              'Loyers mensuels',
              Money.format(stats.monthlyTotalCents),
              caption: '${Money.format(stats.monthlyRentCents)} hors charges',
            ),
            Metric(
              'Loyers annuels',
              Money.format(stats.monthlyRentCents * 12),
              caption: 'hors charges',
            ),
          ]),
          const RentMonthView(),
          if (letting.isNotEmpty || upcoming.isNotEmpty)
            _SideBySide([
              if (letting.isNotEmpty) const LettingPrioritiesSection(),
              if (upcoming.isNotEmpty) const UpcomingSection(),
            ]),
        ],
      ),
    );
  }
}

/// Sections côte à côte sur grand écran, l'une sous l'autre sinon.
class _SideBySide extends StatelessWidget {
  const _SideBySide(this.sections);
  final List<Widget> sections;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (box.maxWidth >= AppSize.wideContent && sections.length > 1) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: sections.first),
            const SizedBox(width: AppSpace.section),
            Expanded(child: sections.last),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, s) in sections.indexed) ...[
            if (i > 0) const SizedBox(height: AppSpace.xl + AppSpace.s),
            s,
          ],
        ],
      );
    },
  );
}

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

typedef _SetupStep = ({String label, bool done, String route});

List<_SetupStep> _setupSteps({
  required LandlordSettings settings,
  required List<Company> incompleteLandlords,
  required bool hasBuildings,
  required bool hasLeases,
}) => [
  (
    label: incompleteLandlords.length == 1
        ? 'Compléter le bailleur : ${incompleteLandlords.single.name} '
              '(nom et adresse sur les quittances)'
        : 'Compléter les coordonnées de bailleur de vos sociétés',
    done: incompleteLandlords.isEmpty,
    route: incompleteLandlords.length == 1
        ? '/societes/${incompleteLandlords.single.id}'
        : '/societes',
  ),
  (
    label: 'Connecter Gmail pour l\'envoi des quittances',
    done: settings.isGmailConfigured,
    route: '/parametres',
  ),
  (
    label: 'Ajouter un immeuble et ses lots',
    done: hasBuildings,
    route: '/patrimoine',
  ),
  (
    label: 'Créer un bail (lot + locataire + loyer)',
    done: hasLeases,
    route: '/patrimoine',
  ),
];

/// Guide de démarrage tant que la configuration n'est pas complète : les
/// étapes qui restent à faire.
class _SetupChecklist extends StatelessWidget {
  const _SetupChecklist(this.steps);
  final List<_SetupStep> steps;

  @override
  Widget build(BuildContext context) => AppSection(
    title: 'Pour bien démarrer',
    trailing: Text(
      '${steps.where((s) => s.done).length} étapes sur ${steps.length} faites',
      style: context.text.bodySmall,
    ),
    child: Column(
      children: [
        for (final (i, step) in steps.where((s) => !s.done).indexed)
          AppRow(
            topLine: i == 0,
            onTap: () => context.go(step.route),
            child: Row(
              children: [
                const Icon(AppIcons.todo),
                const SizedBox(width: AppSpace.m),
                Expanded(
                  child: Text(step.label, style: context.text.bodyMedium),
                ),
                const Icon(AppIcons.chevron),
              ],
            ),
          ),
      ],
    ),
  );
}
