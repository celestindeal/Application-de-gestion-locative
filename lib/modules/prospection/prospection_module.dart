import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/modules.dart';
import '../../core/ui/app_icons.dart';
import '../acquisition/ui/acquisition_form_page.dart';
import '../acquisition/ui/building_purchase_tab.dart';
import '../patrimoine/ui/building_form_page.dart';
import '../patrimoine/ui/lot_form_page.dart';
import 'project_service.dart';
import 'ui/commune_rules_page.dart';
import 'ui/building_rentability_tab.dart';
import 'ui/dictionary_page.dart';
import 'ui/listing_form_page.dart';
import 'ui/listing_compare_page.dart';
import 'ui/listing_page.dart';
import 'ui/listing_queue_page.dart';
import 'ui/listings_map_page.dart';
import 'ui/mailbox_page.dart';
import 'ui/opportunity_form_page.dart';
import 'ui/project_page.dart';
import 'ui/project_tab.dart';
import 'ui/prospect_settings_page.dart';
import 'ui/prospection_page.dart';
import 'ui/purchase_offer_page.dart';
import 'ui/search_form_page.dart';
import 'ui/simulator_page.dart';
import 'ui/study_settings_page.dart';
import 'ui/visit_page.dart';

/// Prospection : annonces à trier, recherches, pistes et projets d'achat.
///
/// Une piste est dès sa création un projet : un immeuble (et ses lots) hors
/// patrimoine, sur lequel on travaille jusqu'à l'achat (simulations,
/// travaux envisagés, devis, offre, compromis, acte). Le suivi d'achat
/// (jalons, modèle `acquisition/`) fait partie du projet.
final prospectionModule = AppModule(
  id: 'prospection',
  label: 'Prospection',
  icon: AppIcons.prospection,
  path: '/prospection',
  section: NavSection.projets,
  routes: [
    GoRoute(
      path: '/prospection',
      builder: (_, s) =>
          ProspectionPage(initialTab: s.uri.queryParameters['onglet']),
      routes: [
        GoRoute(
          path: 'annonces/nouvelle',
          builder: (_, s) =>
              ListingFormPage(pasted: s.uri.queryParameters['texte'] ?? ''),
        ),
        GoRoute(
          path: 'annonces/carte',
          builder: (_, _) => const ListingsMapPage(),
        ),
        GoRoute(
          path: 'annonces/reglages',
          builder: (_, _) => const ProspectSettingsPage(),
        ),
        GoRoute(
          path: 'annonces/hypotheses',
          builder: (_, _) => const StudySettingsPage(),
        ),
        GoRoute(
          path: 'annonces/comparer',
          builder: (_, _) => const ListingComparePage(),
        ),
        GoRoute(
          path: 'annonces/refus',
          builder: (_, _) => const RefusalsPage(),
        ),
        GoRoute(
          path: 'annonces/regles',
          builder: (_, _) => const CommuneRulesPage(),
        ),
        GoRoute(
          path: 'annonces/dictionnaire',
          builder: (_, _) => const DictionaryPage(),
        ),
        GoRoute(
          path: 'annonces/completer',
          builder: (_, _) => const ListingQueuePage(),
        ),
        GoRoute(
          path: 'annonces/courrier',
          builder: (_, _) => const MailboxPage(),
          routes: [
            GoRoute(
              path: ':id',
              builder: (_, s) => MailPage(
                key: ValueKey('mail-${s.pathParameters['id']}'),
                mailId: s.pathParameters['id']!,
              ),
            ),
          ],
        ),
        // Avant `annonces/:id`, qui prendrait sinon ces adresses.
        GoRoute(
          path: 'annonces/:id/modifier',
          builder: (_, s) => ListingFormPage(listingId: s.pathParameters['id']),
        ),
        GoRoute(
          path: 'annonces/:id',
          builder: (_, s) => ListingPage(listingId: s.pathParameters['id']!),
        ),
        GoRoute(
          path: 'pistes/nouvelle',
          builder: (_, s) =>
              OpportunityFormPage(searchId: s.uri.queryParameters['recherche']),
        ),
        // Pas sous `pistes/:id` : cette page ne fait que rediriger vers le
        // projet, et sous le formulaire elle l'emporterait.
        GoRoute(
          path: 'pistes/:id/modifier',
          builder: (_, s) =>
              OpportunityFormPage(opportunityId: s.pathParameters['id']),
        ),
        GoRoute(
          path: 'pistes/:id',
          builder: (_, s) =>
              OpportunityRedirectPage(opportunityId: s.pathParameters['id']!),
        ),
        GoRoute(
          path: 'projets/:id',
          builder: (_, s) => ProjectPage(
            buildingId: s.pathParameters['id']!,
            tab: s.uri.queryParameters['onglet'],
          ),
          routes: [
            GoRoute(
              path: 'immeuble',
              builder: (_, s) => BuildingFormPage(
                buildingId: s.pathParameters['id'],
                returnTo: '/prospection/projets/${s.pathParameters['id']}',
              ),
            ),
            GoRoute(
              path: 'offre',
              // Clé par projet : ouvrir l'offre d'un autre projet recrée
              // la page (sinon l'état du précédent serait gardé).
              builder: (_, s) => PurchaseOfferPage(
                key: ValueKey('offre-${s.pathParameters['id']}'),
                buildingId: s.pathParameters['id']!,
              ),
            ),
            GoRoute(
              path: 'visite',
              builder: (_, s) => VisitPage(
                key: ValueKey('visite-${s.pathParameters['id']}'),
                buildingId: s.pathParameters['id']!,
              ),
            ),
            GoRoute(
              path: 'lot/nouveau',
              builder: (_, s) => LotFormPage(
                buildingId: s.pathParameters['id'],
                returnTo:
                    '/prospection/projets/${s.pathParameters['id']}?onglet=lots',
              ),
            ),
            GoRoute(
              path: 'lot/:lotId',
              builder: (_, s) => LotFormPage(
                propertyId: s.pathParameters['lotId'],
                allowDelete: true,
                returnTo:
                    '/prospection/projets/${s.pathParameters['id']}?onglet=lots',
              ),
            ),
          ],
        ),
        GoRoute(
          path: 'achats/:id/modifier',
          builder: (_, s) =>
              AcquisitionFormPage(acquisitionId: s.pathParameters['id']!),
        ),
        GoRoute(
          path: 'recherches/nouvelle',
          builder: (_, _) => const SearchFormPage(),
        ),
        GoRoute(
          path: 'recherches/:id',
          builder: (_, s) => SearchFormPage(searchId: s.pathParameters['id']),
        ),
        GoRoute(
          path: 'simulations/:id',
          // Clé par simulation : ouvrir une copie recrée la page.
          builder: (_, s) => SimulatorPage(
            key: ValueKey(s.pathParameters['id']),
            simulationId: s.pathParameters['id']!,
          ),
        ),
      ],
    ),
  ],
  buildingTabs: [
    BuildingTab(
      label: 'Projet',
      order: 5,
      inProject: true,
      // Une fois acquis : historique de la piste, s'il y en a une.
      visibleWhen: (ref, b) =>
          ref.watch(opportunityOfBuildingProvider(b.id)) != null,
      builder: (_, b) => ProjectOverviewTab(building: b),
    ),
    BuildingTab(
      label: 'Achat',
      order: 20,
      inProject: true,
      builder: (_, b) => BuildingPurchaseTab(building: b),
    ),
    BuildingTab(
      label: 'Rentabilité',
      order: 60,
      inProject: true,
      builder: (_, b) => BuildingRentabilityTab(building: b),
    ),
  ],
);
