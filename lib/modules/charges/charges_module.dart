import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/modules.dart';
import 'ui/charge_form_page.dart';
import 'ui/charges_page.dart';

ChargeFormPage _form(GoRouterState s, {String? id}) => ChargeFormPage(
  chargeId: id,
  buildingId: s.uri.queryParameters['immeuble'],
  propertyId: s.uri.queryParameters['lot'],
  returnTo: s.uri.queryParameters['retour'],
);

final chargesModule = AppModule(
  id: 'charges',
  label: 'Charges',
  icon: Icons.receipt_long_outlined,
  selectedIcon: Icons.receipt_long,
  path: '/charges',
  section: NavSection.patrimoine,
  routes: [
    GoRoute(
      path: '/charges',
      builder: (_, _) => const ChargesPage(),
      routes: [
        GoRoute(path: 'nouvelle', builder: (_, s) => _form(s)),
        GoRoute(
          path: ':id',
          builder: (_, s) => _form(s, id: s.pathParameters['id']),
        ),
      ],
    ),
  ],
  buildingTabs: [
    BuildingTab(
      label: 'Charges',
      order: 55,
      icon: Icons.receipt_long_outlined,
      builder: (_, b) => BuildingChargesTab(building: b),
    ),
  ],
);
