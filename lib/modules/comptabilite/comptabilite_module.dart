import 'package:go_router/go_router.dart';

import '../../app/modules.dart';
import '../../core/ui/app_icons.dart';
import 'ui/assets_page.dart';
import 'ui/bank_import_page.dart';
import 'ui/bank_page.dart';
import 'ui/book_pages.dart';
import 'ui/closing_page.dart';
import 'ui/commission_page.dart';
import 'ui/fiscal_page.dart';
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
              path: 'releve',
              builder: (_, s) => BankPage(companyId: s.pathParameters['id']!),
              routes: [
                GoRoute(
                  path: 'import',
                  builder: (_, s) =>
                      BankImportPage(companyId: s.pathParameters['id']!),
                ),
              ],
            ),
            GoRoute(
              path: 'cloture',
              builder: (_, s) =>
                  ClosingPage(companyId: s.pathParameters['id']!),
            ),
            GoRoute(
              path: 'fiscal',
              builder: (_, s) => FiscalPage(
                companyId: s.pathParameters['id']!,
                year: int.tryParse(s.uri.queryParameters['annee'] ?? ''),
                tab: s.uri.queryParameters['onglet'],
              ),
            ),
            GoRoute(
              path: 'immobilisations',
              builder: (_, s) => AssetsPage(companyId: s.pathParameters['id']!),
              routes: [
                GoRoute(
                  path: 'mise-en-service',
                  builder: (_, s) => CommissionPage(
                    companyId: s.pathParameters['id']!,
                    buildingId: s.uri.queryParameters['bien'],
                  ),
                ),
                GoRoute(
                  path: 'nouvelle',
                  builder: (_, s) => AssetPage(
                    companyId: s.pathParameters['id']!,
                    openingLineId: s.uri.queryParameters['solde'],
                  ),
                ),
                GoRoute(
                  path: ':immo',
                  builder: (_, s) => AssetPage(
                    companyId: s.pathParameters['id']!,
                    assetId: s.pathParameters['immo'],
                  ),
                ),
              ],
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
