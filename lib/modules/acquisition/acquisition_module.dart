import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/modules.dart';
import 'ui/acquisition_form_page.dart';
import 'ui/acquisitions_page.dart';
import 'ui/building_purchase_tab.dart';

final acquisitionModule = AppModule(
  id: 'acquisition',
  label: 'Acquisitions',
  icon: Icons.handshake_outlined,
  selectedIcon: Icons.handshake,
  path: '/acquisitions',
  section: NavSection.projets,
  routes: [
    GoRoute(
      path: '/acquisitions',
      builder: (_, _) => const AcquisitionsPage(),
      routes: [
        GoRoute(
          path: ':id/modifier',
          builder: (_, s) =>
              AcquisitionFormPage(acquisitionId: s.pathParameters['id']!),
        ),
      ],
    ),
  ],
  buildingTabs: [
    BuildingTab(
      label: 'Achat',
      order: 20,
      icon: Icons.handshake_outlined,
      builder: (_, b) => BuildingPurchaseTab(building: b),
    ),
  ],
);
