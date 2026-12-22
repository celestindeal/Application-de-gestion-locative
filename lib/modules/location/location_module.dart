import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/modules.dart';
import '../../core/ui/app_icons.dart';
import 'ui/building_location_tab.dart';
import 'ui/location_page.dart';
import 'ui/tenant_detail_page.dart';
import 'ui/tenant_form_page.dart';

final locationModule = AppModule(
  id: 'location',
  label: 'Location',
  icon: AppIcons.letting,
  path: '/location',
  section: NavSection.patrimoine,
  mobilePrimary: true,
  routes: [
    GoRoute(
      path: '/location',
      builder: (_, s) =>
          LocationPage(initialTab: s.uri.queryParameters['onglet']),
      routes: [
        GoRoute(
          path: 'locataires/nouveau',
          builder: (_, _) => const TenantFormPage(),
        ),
        GoRoute(
          path: 'locataires/:id',
          builder: (_, s) =>
              TenantDetailPage(tenantId: s.pathParameters['id']!),
          routes: [
            GoRoute(
              path: 'modifier',
              builder: (_, s) => TenantFormPage(
                tenantId: s.pathParameters['id'],
                returnTo: s.uri.queryParameters['retour'],
              ),
            ),
          ],
        ),
      ],
    ),
  ],
  buildingTabs: [
    BuildingTab(
      label: 'Location',
      icon: Icons.key_outlined,
      builder: (_, b) => BuildingLocationTab(building: b),
    ),
  ],
);
