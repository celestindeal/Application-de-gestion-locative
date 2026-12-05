import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/modules.dart';
import 'ui/companies_page.dart';
import 'ui/company_form_page.dart';

final societesModule = AppModule(
  id: 'societes',
  label: 'Sociétés',
  icon: Icons.business_outlined,
  selectedIcon: Icons.business,
  path: '/societes',
  section: NavSection.societe,
  routes: [
    GoRoute(
      path: '/societes',
      builder: (_, _) => const CompaniesPage(),
      routes: [
        GoRoute(path: 'nouvelle', builder: (_, _) => const CompanyFormPage()),
        GoRoute(
          path: ':id',
          builder: (_, s) => CompanyFormPage(
            companyId: s.pathParameters['id'],
            returnTo: s.uri.queryParameters['retour'],
          ),
        ),
      ],
    ),
  ],
);
