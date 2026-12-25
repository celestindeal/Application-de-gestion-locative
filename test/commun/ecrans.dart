import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/app/app.dart';
import 'package:gestion_locative/app/router.dart';
import 'package:gestion_locative/core/ui/ui.dart';
import 'package:gestion_locative/data/providers.dart';
import 'package:gestion_locative/services/public_http.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:sembast/sembast_memory.dart';

import '../../tool/demo_data.dart';

/// Pages contrôlées par `test/ecrans_*_test.dart`, un fichier par largeur pour
/// que `flutter test` les répartisse : tous les écrans s'affichent sans débordement à toutes les largeurs, et
/// suivent les règles de DESIGN.md (ni carte Material, ni bouton flottant).
const routes = [
  '/',
  '/patrimoine',
  '/patrimoine/nouveau',
  '/patrimoine/lilas',
  '/patrimoine/lilas?onglet=lots',
  '/patrimoine/lilas?onglet=emprunts',
  '/patrimoine/lilas?onglet=travaux',
  '/patrimoine/lilas?onglet=location',
  '/patrimoine/lilas?onglet=dépenses',
  '/patrimoine/lilas?onglet=rentabilité',
  '/patrimoine/lilas/modifier',
  '/lots/1a',
  '/lots/1a/modifier',
  '/lots/1a/bail/nouveau',
  '/lots/1a/bail/bail-1a',
  '/lots/1a/bail/bail-1a/contrat',
  '/patrimoine/import-etats-des-lieux',
  '/lots/1a/controle',
  '/lots/1b/controle',
  '/lots/1a/bail/bail-1a/etat-des-lieux',
  '/lots/1a/bail/bail-1a/etat-des-lieux?type=sortie',
  '/lots/1b/bail/bail-1b/etat-des-lieux',
  '/prospection',
  '/prospection?onglet=pistes',
  '/prospection/annonces/nouvelle',
  '/prospection/annonces/nouvelle?texte=https://www.example.com/a',
  '/prospection/annonces/carte',
  '/prospection/annonces/reglages',
  '/prospection/annonces/hypotheses',
  '/prospection/annonces/dictionnaire',
  '/prospection/annonces/regles',
  '/prospection/annonces/comparer',
  '/prospection/annonces/refus',
  '/prospection/annonces/completer',
  '/prospection/annonces/courrier',
  '/prospection/annonces/courrier/mail-alerte',
  '/prospection/annonces/annonce-maison',
  '/prospection/annonces/annonce-maison/modifier',
  '/prospection/annonces/annonce-local',
  '/prospection/annonces/annonce-immeuble',
  '/prospection/annonces/annonce-suivie',
  '/prospection?onglet=comparer',
  '/prospection?onglet=carnet',
  '/prospection?onglet=recherches',
  '/prospection?onglet=simulations',
  '/prospection/pistes/nouvelle',
  '/prospection/pistes/gare/modifier',
  '/prospection/projets/projet-gare',
  '/prospection/projets/projet-gare/visite',
  '/prospection/projets/projet-halles',
  '/prospection/projets/projet-halles?onglet=travaux',
  '/prospection/projets/projet-halles?onglet=rentabilité',
  '/prospection/projets/projet-gare?onglet=lots',
  '/prospection/projets/projet-gare?onglet=achat',
  '/prospection/projets/projet-gare?onglet=travaux',
  '/prospection/projets/projet-gare?onglet=rentabilité',
  '/prospection/projets/projet-gare/offre',
  '/prospection/achats/achat-gare/modifier',
  '/prospection/recherches/recherche',
  '/prospection/simulations/simulation',
  '/prospection/simulations/simulation-meuble',
  '/location',
  '/location?onglet=locataires',
  '/location?onglet=quittances',
  '/location/locataires/Lopes',
  '/location/locataires/Lopes/modifier',
  '/travaux',
  '/travaux/nouveau',
  '/travaux/chantier',
  '/travaux/chantier?onglet=chiffrage',
  '/travaux/chantier-gare',
  '/travaux/chantier-gare?onglet=budget',
  '/travaux/chantier?onglet=devis',
  '/travaux/chantier?onglet=budget',
  '/travaux/chantier/depenses/devis',
  '/charges',
  '/depenses?onglet=completer',
  '/depenses?onglet=verifier',
  '/depenses?onglet=recurrentes',
  '/depenses/nouvelle',
  '/depenses/nouvelle?chantier=chantier&devis=devis',
  '/depenses/syndic',
  '/depenses/repartie',
  '/depenses/recurrentes/nouvelle',
  '/depenses/recurrentes/internet',
  '/depenses/import',
  '/depenses/reprise',
  '/emprunts',
  '/emprunts/pret',
  '/emprunts/pret/modifier',
  '/comptabilite',
  '/comptabilite/sci',
  '/comptabilite/sci?onglet=traiter',
  '/comptabilite/sci?onglet=ecritures',
  '/comptabilite/sci?onglet=comptes',
  '/comptabilite/sci/reglages',
  '/comptabilite/sci/ouverture',
  '/comptabilite/sci/ecriture',
  '/comptabilite/sci/compte/512000',
  '/comptabilite/sci/cloture',
  '/comptabilite/sci/releve',
  '/comptabilite/sci/releve/import',
  '/comptabilite/00000000-0000-4000-8000-000000000001/releve',
  '/comptabilite/sci/fiscal?onglet=simulation',
  '/comptabilite/00000000-0000-4000-8000-000000000001/fiscal?onglet=simulation',
  '/depenses/nouvelle?releve=ligne2',
  '/comptabilite/00000000-0000-4000-8000-000000000001/cloture',
  '/comptabilite/sci/fiscal',
  '/comptabilite/sci/fiscal?onglet=associes',
  '/comptabilite/sci/fiscal?onglet=declaration',
  '/comptabilite/sci/fiscal?onglet=exports',
  '/comptabilite/00000000-0000-4000-8000-000000000001/fiscal',
  '/comptabilite/00000000-0000-4000-8000-000000000001/fiscal?onglet=declaration',
  '/comptabilite/00000000-0000-4000-8000-000000000001/fiscal?onglet=exports',
  '/comptabilite/00000000-0000-4000-8000-000000000001/reglages',
  '/comptabilite/sci/immobilisations',
  '/comptabilite/sci/immobilisations/mise-en-service?bien=lilas',
  '/comptabilite/sci/immobilisations/nouvelle?solde=murs',
  '/comptabilite/sci/immobilisations/immo-murs',
  '/comptabilite/00000000-0000-4000-8000-000000000001',
  '/comptabilite/00000000-0000-4000-8000-000000000001/ouverture',
  '/comptabilite/00000000-0000-4000-8000-000000000001/ecriture?modifier=avance',
  '/societes',
  '/societes/sci',
  '/annuaire',
  '/annuaire/macon',
  '/parametres',
];

/// Déclare le test des écrans à une largeur.
void testScreens(double width) {
  setUpAll(() async {
    Intl.defaultLocale = 'fr_FR';
    await initializeDateFormatting('fr_FR');
    final inter = FontLoader('Inter');
    for (final w in ['Regular', 'Medium', 'SemiBold']) {
      inter.addFont(rootBundle.load('assets/ui_fonts/Inter-$w.ttf'));
    }
    await inter.load();
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('Écrans sans débordement à ${width.round()} px', (tester) async {
    tester.view
      ..physicalSize = Size(width, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final problems = <String>[];
    // Sembast pose de vrais minuteurs : hors de l'horloge simulée.
    await tester.runAsync(() async {
      final db = await newDatabaseFactoryMemory().openDatabase('t');
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          // Fond de carte : aucun appel réel pendant les tests.
          publicHttpProvider.overrideWithValue(
            PublicHttpClient(MockClient((_) async => http.Response('', 404))),
          ),
        ],
      );
      await seedDemoData(container);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const GestionLocativeApp(),
        ),
      );
      await settle(tester);
      for (final route in routes) {
        appRouter.go(route);
        await settle(tester);
        final error = tester.takeException();
        if (error != null) {
          problems.add('$route : ${'$error'.split('\n').first}');
        }
        for (final (label, finder) in [
          ('carte', find.byType(Card)),
          ('bouton flottant', find.byType(FloatingActionButton)),
          ('introuvable', find.textContaining('introuvable')),
          ('régime non géré', find.text('Régime non géré')),
        ]) {
          if (finder.evaluate().isNotEmpty) problems.add('$route : $label');
        }
        if (find.byType(PageScaffold).evaluate().isEmpty) {
          problems.add('$route : sans PageScaffold');
        }
      }
      await tester.pumpWidget(const SizedBox());
      container.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    expect(problems, isEmpty, reason: problems.join('\n'));
  }, timeout: const Timeout(Duration(minutes: 3)));
}
