import 'package:go_router/go_router.dart';

import '../../app/modules.dart';
import '../../core/ui/app_icons.dart';
import 'ui/book_pages.dart';
import 'ui/ledger_page.dart';
import 'ui/manual_entry_page.dart';

final comptabiliteModule = AppModule(
  id: 'comptabilite',
  label: 'Comptabilité',
  icon: AppIcons.simulation,
  path: '/comptabilite',
  section: NavSection.societe,
  routes: [
    GoRoute(
      path: '/comptabilite',
      builder: (_, s) =>
          AccountingHomePage(tab: s.uri.queryParameters['onglet']),
      routes: [
        GoRoute(
          path: ':id',
          builder: (_, s) => LedgerPage(
            companyId: s.pathParameters['id']!,
            tab: s.uri.queryParameters['onglet'],
          ),
          routes: [
            GoRoute(
              path: 'reglages',
              builder: (_, s) =>
                  BookSettingsPage(companyId: s.pathParameters['id']!),
            ),
            GoRoute(
              path: 'ouverture',
              builder: (_, s) =>
                  OpeningPage(companyId: s.pathParameters['id']!),
            ),
            GoRoute(
              path: 'ecriture',
              builder: (_, s) => ManualEntryPage(
                companyId: s.pathParameters['id']!,
                entryId: s.uri.queryParameters['modifier'],
              ),
            ),
            GoRoute(
              path: 'compte/:compte',
              builder: (_, s) => AccountPage(
                companyId: s.pathParameters['id']!,
                account: s.pathParameters['compte']!,
                year: int.tryParse(s.uri.queryParameters['annee'] ?? ''),
              ),
            ),
          ],
        ),
      ],
    ),
  ],
);
