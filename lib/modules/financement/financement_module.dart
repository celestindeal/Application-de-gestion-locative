import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/modules.dart';
import 'ui/building_loans_tab.dart';
import 'ui/loan_detail_page.dart';
import 'ui/loan_form_page.dart';
import 'ui/loans_page.dart';

final financementModule = AppModule(
  id: 'financement',
  label: 'Emprunts',
  icon: Icons.account_balance_outlined,
  selectedIcon: Icons.account_balance,
  path: '/emprunts',
  section: NavSection.societe,
  routes: [
    GoRoute(
      path: '/emprunts',
      builder: (_, _) => const LoansPage(),
      routes: [
        GoRoute(
          path: 'nouveau',
          builder: (_, s) =>
              LoanFormPage(buildingId: s.uri.queryParameters['immeuble']),
        ),
        GoRoute(
          path: ':id',
          builder: (_, s) => LoanDetailPage(loanId: s.pathParameters['id']!),
          routes: [
            GoRoute(
              path: 'modifier',
              builder: (_, s) => LoanFormPage(loanId: s.pathParameters['id']),
            ),
          ],
        ),
      ],
    ),
  ],
  buildingTabs: [
    BuildingTab(
      label: 'Emprunts',
      order: 30,
      inProject: true,
      icon: Icons.account_balance_outlined,
      builder: (_, b) => BuildingLoansTab(building: b),
    ),
  ],
);
