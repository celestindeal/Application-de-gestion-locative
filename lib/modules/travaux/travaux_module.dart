import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/modules.dart';
import 'models/work_expense.dart';
import 'ui/building_works_tab.dart';
import 'ui/expense_form_page.dart';
import 'ui/work_project_form_page.dart';
import 'ui/work_project_page.dart';
import 'ui/work_projects_page.dart';

final travauxModule = AppModule(
  id: 'travaux',
  label: 'Travaux',
  icon: Icons.construction_outlined,
  selectedIcon: Icons.construction,
  path: '/travaux',
  section: NavSection.projets,
  routes: [
    GoRoute(
      path: '/travaux',
      builder: (_, _) => const WorkProjectsPage(),
      routes: [
        GoRoute(
          path: 'nouveau',
          builder: (_, s) => WorkProjectFormPage(
            buildingId: s.uri.queryParameters['immeuble'],
          ),
        ),
        GoRoute(
          path: ':id',
          builder: (_, s) => WorkProjectPage(
            projectId: s.pathParameters['id']!,
            tab: s.uri.queryParameters['onglet'],
          ),
          routes: [
            GoRoute(
              path: 'modifier',
              builder: (_, s) =>
                  WorkProjectFormPage(projectId: s.pathParameters['id']),
            ),
            GoRoute(
              path: 'depenses/nouvelle',
              builder: (_, s) => ExpenseFormPage(
                projectId: s.pathParameters['id']!,
                kind: s.uri.queryParameters['type'] == 'facture'
                    ? ExpenseKind.facture
                    : ExpenseKind.devis,
                fromQuoteId: s.uri.queryParameters['devis'],
              ),
            ),
            GoRoute(
              path: 'depenses/:expenseId',
              builder: (_, s) => ExpenseFormPage(
                projectId: s.pathParameters['id']!,
                expenseId: s.pathParameters['expenseId'],
              ),
            ),
          ],
        ),
      ],
    ),
  ],
  buildingTabs: [
    BuildingTab(
      label: 'Travaux',
      order: 40,
      inProject: true,
      icon: Icons.construction_outlined,
      builder: (_, b) => BuildingWorksTab(building: b),
    ),
  ],
);
