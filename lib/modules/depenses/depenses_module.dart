import 'package:flutter/foundation.dart' show ValueKey;
import 'package:go_router/go_router.dart';

import '../../app/modules.dart';
import '../../core/ui/app_icons.dart';
import 'ui/expense_edit_page.dart';
import 'ui/expense_list.dart';
import 'ui/expenses_page.dart';
import 'ui/import_page.dart';
import 'ui/migration_page.dart';
import 'ui/recurring_form_page.dart';

ExpenseEditPage _form(GoRouterState s, {String? id}) {
  final q = s.uri.queryParameters;
  return ExpenseEditPage(
    key: ValueKey(s.uri),
    expenseId: id,
    buildingId: q['immeuble'],
    propertyId: q['lot'],
    workProjectId: q['chantier'],
    quoteId: q['devis'],
    bankLineId: q['releve'],
    returnTo: q['retour'],
  );
}

final depensesModule = AppModule(
  id: 'depenses',
  label: 'Dépenses',
  icon: AppIcons.charges,
  path: '/depenses',
  section: NavSection.patrimoine,
  routes: [
    GoRoute(
      path: '/depenses',
      builder: (_, s) => ExpensesPage(tab: s.uri.queryParameters['onglet']),
      routes: [
        GoRoute(path: 'nouvelle', builder: (_, s) => _form(s)),
        GoRoute(path: 'import', builder: (_, _) => const ImportPage()),
        GoRoute(path: 'reprise', builder: (_, _) => const MigrationPage()),
        GoRoute(
          path: 'recurrentes/nouvelle',
          builder: (_, _) => const RecurringFormPage(),
        ),
        GoRoute(
          path: 'recurrentes/:id',
          builder: (_, s) => RecurringFormPage(modelId: s.pathParameters['id']),
        ),
        GoRoute(
          path: ':id',
          builder: (_, s) => _form(s, id: s.pathParameters['id']),
        ),
      ],
    ),
  ],
  buildingTabs: [
    BuildingTab(
      label: 'Dépenses',
      order: 55,
      builder: (_, b) => BuildingExpensesTab(building: b),
    ),
  ],
);
