import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/modules.dart';
import 'ui/building_rentability_tab.dart';
import 'ui/opportunity_detail_page.dart';
import 'ui/opportunity_form_page.dart';
import 'ui/prospection_page.dart';
import 'ui/search_form_page.dart';
import 'ui/simulator_page.dart';

final prospectionModule = AppModule(
  id: 'prospection',
  label: 'Prospection',
  icon: Icons.travel_explore_outlined,
  selectedIcon: Icons.travel_explore,
  path: '/prospection',
  section: NavSection.projets,
  routes: [
    GoRoute(
      path: '/prospection',
      builder: (_, s) =>
          ProspectionPage(initialTab: s.uri.queryParameters['onglet']),
      routes: [
        GoRoute(
          path: 'pistes/nouvelle',
          builder: (_, s) =>
              OpportunityFormPage(searchId: s.uri.queryParameters['recherche']),
        ),
        GoRoute(
          path: 'pistes/:id',
          builder: (_, s) =>
              OpportunityDetailPage(opportunityId: s.pathParameters['id']!),
          routes: [
            GoRoute(
              path: 'modifier',
              builder: (_, s) =>
                  OpportunityFormPage(opportunityId: s.pathParameters['id']),
            ),
          ],
        ),
        GoRoute(
          path: 'recherches/nouvelle',
          builder: (_, _) => const SearchFormPage(),
        ),
        GoRoute(
          path: 'recherches/:id',
          builder: (_, s) => SearchFormPage(searchId: s.pathParameters['id']),
        ),
        GoRoute(
          path: 'simulations/:id',
          // Clé par simulation : ouvrir une copie recrée la page.
          builder: (_, s) => SimulatorPage(
            key: ValueKey(s.pathParameters['id']),
            simulationId: s.pathParameters['id']!,
          ),
        ),
      ],
    ),
  ],
  buildingTabs: [
    BuildingTab(
      label: 'Rentabilité',
      order: 60,
      icon: Icons.query_stats,
      builder: (_, b) => BuildingRentabilityTab(building: b),
    ),
  ],
);
