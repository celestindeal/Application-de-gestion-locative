import 'package:go_router/go_router.dart';

import '../../app/modules.dart';
import '../../core/ui/app_icons.dart';
import '../location/inspection/inspection_import_page.dart';
import '../location/inspection/inspection_list_page.dart';
import '../location/inspection/inspection_page.dart';
import '../location/lease_document/lease_contract_page.dart';
import '../location/models/inspection.dart';
import '../location/ui/lease_form_page.dart';
import 'ui/building_form_page.dart';
import 'ui/building_hub_page.dart';
import 'ui/building_tabs.dart';
import 'ui/buildings_page.dart';
import 'ui/lot_detail_page.dart';
import 'ui/lot_form_page.dart';

final patrimoineModule = AppModule(
  id: 'patrimoine',
  label: 'Immeubles & lots',
  shortLabel: 'Patrimoine',
  icon: AppIcons.building,
  path: '/patrimoine',
  section: NavSection.patrimoine,
  mobilePrimary: true,
  routes: [
    GoRoute(
      path: '/patrimoine',
      builder: (_, _) => const BuildingsPage(),
      routes: [
        GoRoute(path: 'nouveau', builder: (_, _) => const BuildingFormPage()),
        GoRoute(
          path: 'import-etats-des-lieux',
          builder: (_, _) => const InspectionImportPage(),
        ),
        GoRoute(
          path: ':id',
          builder: (_, s) => BuildingHubPage(
            buildingId: s.pathParameters['id']!,
            tab: s.uri.queryParameters['onglet'],
          ),
          routes: [
            GoRoute(
              path: 'modifier',
              builder: (_, s) => BuildingFormPage(
                buildingId: s.pathParameters['id'],
                returnTo: s.uri.queryParameters['retour'],
              ),
            ),
            GoRoute(
              path: 'lot/nouveau',
              builder: (_, s) =>
                  LotFormPage(buildingId: s.pathParameters['id']),
            ),
          ],
        ),
      ],
    ),
    GoRoute(
      path: '/lots/:id',
      builder: (_, s) => LotDetailPage(propertyId: s.pathParameters['id']!),
      routes: [
        GoRoute(
          path: 'modifier',
          builder: (_, s) => LotFormPage(
            propertyId: s.pathParameters['id'],
            returnTo: s.uri.queryParameters['retour'],
          ),
        ),
        GoRoute(
          path: 'controle',
          builder: (_, s) => InspectionListPage(
            propertyId: s.pathParameters['id']!,
            returnTo: s.uri.queryParameters['retour'],
          ),
        ),
        GoRoute(
          path: 'bail/nouveau',
          builder: (_, s) => LeaseFormPage(propertyId: s.pathParameters['id']!),
        ),
        GoRoute(
          path: 'bail/:leaseId',
          builder: (_, s) => LeaseFormPage(
            propertyId: s.pathParameters['id']!,
            leaseId: s.pathParameters['leaseId'],
            returnTo: s.uri.queryParameters['retour'],
          ),
          routes: [
            GoRoute(
              path: 'contrat',
              builder: (_, s) => LeaseContractPage(
                propertyId: s.pathParameters['id']!,
                leaseId: s.pathParameters['leaseId']!,
              ),
            ),
            GoRoute(
              path: 'etat-des-lieux',
              builder: (_, s) => InspectionPage(
                propertyId: s.pathParameters['id']!,
                leaseId: s.pathParameters['leaseId']!,
                kind: InspectionKind.fromName(s.uri.queryParameters['type']),
              ),
            ),
          ],
        ),
      ],
    ),
  ],
  buildingTabs: [
    BuildingTab(
      label: 'Synthèse',
      order: 0,
      builder: (_, b) => BuildingOverviewTab(building: b),
    ),
    BuildingTab(
      label: 'Lots',
      order: 10,
      inProject: true,
      builder: (_, b) => BuildingLotsTab(building: b),
    ),
  ],
);
