import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/core/ui/ui.dart';
import 'package:gestion_locative/data/providers.dart';
import 'package:gestion_locative/modules/accueil/home_page.dart';
import 'package:gestion_locative/modules/location/location_providers.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:sembast/sembast_memory.dart';

import '../tool/demo_data.dart';

/// L'Accueil s'affiche sans débordement, avec les loyers à traiter en
/// premier, à toutes les largeurs.
void main() {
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
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<ProviderContainer> pump(
    WidgetTester tester,
    Size size, {
    Brightness brightness = Brightness.light,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late ProviderContainer container;
    await tester.runAsync(() async {
      final db = await newDatabaseFactoryMemory().openDatabase('t');
      container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      await seedDemoData(container);
    });
    addTearDown(container.dispose);
    // Sembast pose de vrais minuteurs : hors de l'horloge simulée.
    await tester.runAsync(() async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.of(brightness, touch: size.width < 900),
            home: const HomePage(),
          ),
        ),
      );
      await settle(tester);
    });
    return container;
  }

  for (final (name, width) in [
    ('iPhone', 375.0),
    ('tablette', 700.0),
    ('petit écran', 800.0),
    ('ordinateur', 1200.0),
  ]) {
    testWidgets('Accueil sans débordement : $name', (tester) async {
      await pump(tester, Size(width, 2400));
      expect(tester.takeException(), isNull);
      expect(find.text('Paiement reçu + envoi'), findsNWidgets(2));
      expect(find.text('Envoyer le reçu'), findsOneWidget);
      expect(find.text('Envoyer la quittance'), findsOneWidget);
      expect(find.text('À louer en priorité'), findsOneWidget);
      expect(find.text('À suivre'), findsOneWidget);
      expect(find.byType(Card), findsNothing);
      // En attente, puis partiel, puis quittance à envoyer, puis réglé.
      double y(String t) => tester.getTopLeft(find.text(t).first).dy;
      expect(y('En attente'), lessThan(y('Partiel')));
      expect(y('Partiel'), lessThan(y('Quittance à envoyer')));
      expect(y('Quittance à envoyer'), lessThan(y('Payé')));
    });
  }

  testWidgets('« Paiement reçu » enregistre le paiement en un clic', (
    tester,
  ) async {
    final container = await pump(tester, const Size(1200, 1600));
    await tester.runAsync(() async {
      await tester.tap(find.text('Paiement reçu + envoi').first);
      await settle(tester);
    });
    final payments = await tester.runAsync(
      () => container.read(paymentRepositoryProvider).getAll(),
    );
    expect(payments, hasLength(7));
  });

  testWidgets('Le mode sombre utilise la palette sombre', (tester) async {
    await pump(tester, const Size(1200, 1600), brightness: Brightness.dark);
    final context = tester.element(find.text('Accueil'));
    expect(context.colors, same(AppColors.dark));
  });
}
