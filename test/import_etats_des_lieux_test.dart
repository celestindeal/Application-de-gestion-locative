import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/app/app.dart';
import 'package:gestion_locative/app/router.dart';
import 'package:gestion_locative/data/providers.dart';
import 'package:gestion_locative/modules/location/inspection/inspection_defaults.dart';
import 'package:gestion_locative/modules/location/inspection/inspection_import.dart';
import 'package:gestion_locative/modules/location/location_providers.dart';
import 'package:gestion_locative/modules/location/models/inspection.dart';
import 'package:gestion_locative/modules/location/models/lease.dart';
import 'package:gestion_locative/modules/location/models/tenant.dart';
import 'package:gestion_locative/modules/patrimoine/models/building.dart';
import 'package:gestion_locative/modules/patrimoine/models/lease_info.dart';
import 'package:gestion_locative/modules/patrimoine/models/property.dart';
import 'package:gestion_locative/modules/patrimoine/patrimoine_providers.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:sembast/sembast_memory.dart';

import '../tool/demo_data.dart';

Map<String, Object?> _sample() => {
  'format': 'etat-des-lieux-v1',
  'lot': {
    'nom': 'Appartement 1A',
    'immeuble': '12 rue des Lilas',
    'adresse': '12, rue des Lilas',
    'meuble': true,
  },
  'pieces': [
    {
      'nom': 'Séjour',
      'elements': [
        {'id': 'sejour.murs', 'libelle': 'Murs', 'quantite': 1},
        {'id': 'sejour.radiateur', 'libelle': 'Radiateur', 'quantite': 2},
      ],
    },
    {
      'nom': 'Chambre 1',
      'elements': [
        {'id': 'chambre-1.murs', 'libelle': 'Murs {peints}', 'quantite': null},
      ],
    },
  ],
  'meubles': [
    {
      'id': 'meuble.table',
      'libelle': 'Table',
      'quantite': 1,
      'obligatoire': 'tableChairs',
    },
    {
      'id': 'meuble.chaise',
      'libelle': 'Chaise',
      'quantite': 4,
      'obligatoire': 'tableChairs',
    },
  ],
  'cles': [
    {'id': 'cle.entree', 'libelle': 'Porte d’entrée', 'quantite': 2},
  ],
  'compteurs': [
    {'id': 'compteur.elec', 'libelle': 'Électricité', 'numero': '123'},
  ],
  'etats_des_lieux': [
    {
      'type': 'entree',
      'date': '2024-03-01',
      'locataires': ['Sofia LOPES'],
      'fait_a': 'Lyon',
      'observations': '',
      'source': 'edl.pdf',
      'constats': [
        {'id': 'sejour.murs', 'etat': 'bon', 'valeur': '', 'note': 'Trous'},
        {'id': 'meuble.chaise', 'etat': 'usage', 'valeur': '', 'note': '—'},
        {'id': 'compteur.elec', 'etat': null, 'valeur': '15230', 'note': ''},
        {'id': 'sejour.radiateur', 'etat': 'correct', 'note': ''},
      ],
    },
  ],
  'a_verifier': ['edl.pdf, page 2 : illisible'],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    Intl.defaultLocale = 'fr_FR';
    await initializeDateFormatting('fr_FR');
    final inter = FontLoader('Inter');
    for (final w in ['Regular', 'Medium', 'SemiBold']) {
      inter.addFont(rootBundle.load('assets/ui_fonts/Inter-$w.ttf'));
    }
    await inter.load();
  });

  test('fichier complet : structure, états, doutes', () {
    final lot = parseInspectionImport(jsonEncode(_sample())).single;
    expect(lot.errors, isEmpty);
    expect(lot.content.rooms.map((r) => r.items.length), [2, 1]);
    expect(lot.content.rooms.first.items.last.quantity, 2);
    expect(lot.content.meters.single.reference, '123');
    // Un code obligatoire n'est porté que par une ligne : l'éditeur de
    // l'inventaire n'en garde qu'une.
    expect(lot.furniture.map((f) => f.minimal), [
      MinimalFurniture.tableChairs,
      null,
    ]);
    final c = lot.inspections.single.content;
    InspectionItem line(String label) =>
        c.all.firstWhere((i) => i.label == label);
    expect(line('Murs').condition, ItemCondition.bon);
    expect(line('Murs').note, 'Trous');
    expect(line('Chaise').condition, ItemCondition.usage);
    expect(line('Chaise').note, isEmpty);
    expect(line('Électricité').value, '15230');
    // État inconnu : gardé en note, jamais deviné.
    expect(line('Radiateur').condition, isNull);
    expect(line('Radiateur').note, 'correct');
    expect(lot.warnings, contains('edl.pdf, page 2 : illisible'));
    expect(lot.warnings.join(), contains('Meubles obligatoires absents'));
    expect(lot.warnings.join(), contains('« correct »'));
  });

  test('la structure importée est celle qu’attend un état des lieux', () {
    final data = parseInspectionImport(jsonEncode(_sample())).single;
    final lot = Property(
      id: 'p',
      name: 'x',
      furnished: true,
      leaseInfo: const DwellingInfo().withFurniture(data.furniture),
    );
    final list = InspectionList(id: 'p', content: data.content);
    final model = contentFor(
      kind: InspectionKind.entree,
      lot: lot,
      list: list,
    )!;
    expect(data.inspections.single.content.sameStructure(model), isTrue);
  });

  test('texte autour, plusieurs lots, fichier coupé', () {
    final one = const JsonEncoder.withIndent('  ').convert(_sample());
    final lots = parseInspectionImport(
      'Voici :\n```json\n$one\n```\nRécapitulatif : 2 pièces.\n[$one]\n'
      '${one.substring(0, one.length ~/ 2)}',
    );
    expect(lots, hasLength(3));
    expect(lots[1].errors, isEmpty);
    expect(lots[2].errors.single, contains('incomplet'));
    expect(parseInspectionImport('rien'), isEmpty);
  });

  test('incohérences : import refusé', () {
    final json = _sample();
    final rooms = json['pieces']! as List;
    ((rooms[1] as Map)['elements'] as List).add({
      'id': 'sejour.murs',
      'libelle': 'Plafond',
    });
    final edl = (json['etats_des_lieux']! as List).first as Map;
    (edl['constats'] as List).add({'id': 'cave.sol', 'etat': 'bon'});
    final errors = parseInspectionImport(jsonEncode(json)).single.errors;
    expect(errors, hasLength(2));
    expect(errors.join(), contains('en double'));
    expect(errors.join(), contains('cave.sol'));
  });

  test('rattachement : jamais dans le doute', () {
    final data = parseInspectionImport(jsonEncode(_sample())).single;
    Building building(String id, String name) =>
        Building(id: id, name: name, companyId: 'c');
    Property lot(String id, String b) =>
        Property(id: id, name: 'appartement 1a', buildingId: b);
    final buildings = [
      building('a', '12 rue des Lilas'),
      building('b', 'Le Clos'),
    ];
    expect(matchLot(data, [lot('1', 'a'), lot('2', 'b')], buildings)?.id, '1');
    expect(matchLot(data, [lot('2', 'b')], buildings), isNull);
    expect(matchLot(data, [lot('1', 'a'), lot('3', 'a')], buildings), isNull);

    Lease lease(String id, String tenant) => Lease(
      id: id,
      propertyId: '1',
      tenantIds: [tenant],
      startDate: DateTime(2024),
      rentCents: 1,
    );
    final tenants = [
      Tenant(id: 't', lastName: 'Lopes'),
      Tenant(id: 'u', lastName: 'Lope'),
    ];
    final edl = data.inspections.single;
    expect(
      matchLease(edl, [lease('l', 't'), lease('m', 'u')], tenants)?.id,
      'l',
    );
    expect(matchLease(edl, [lease('m', 'u')], tenants), isNull);
    expect(
      matchLease(edl, [lease('l', 't'), lease('n', 't')], tenants),
      isNull,
    );
  });

  testWidgets('page : confirmation avant de remplacer, puis import', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1440, 2400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      Future<void> settle() async {
        for (var i = 0; i < 8; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      final db = await newDatabaseFactoryMemory().openDatabase('import');
      final container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      await seedDemoData(container);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const GestionLocativeApp(),
        ),
      );
      await settle();
      appRouter.go('/patrimoine/import-etats-des-lieux');
      await settle();
      await tester.enterText(find.byType(TextFormField), jsonEncode(_sample()));
      await settle();
      // Le lot fictif a déjà une liste, des meubles et une entrée.
      expect(find.text('À confirmer'), findsOneWidget);
      await tester.tap(find.text('Remplacer ce qui existe déjà'));
      await settle();
      expect(find.text('Prêt'), findsOneWidget);
      await tester.tap(find.text('Importer 1 lot'));
      await settle();
      expect(tester.takeException(), isNull);

      final list = await container
          .read(inspectionListRepositoryProvider)
          .getById('1a');
      expect(list!.content.rooms, hasLength(2));
      final lot = await container
          .read(propertyRepositoryProvider)
          .getById('1a');
      expect(lot!.leaseInfo.furniture, hasLength(2));
      final edl = await container
          .read(inspectionRepositoryProvider)
          .getById(Inspection.idFor('bail-1a', InspectionKind.entree));
      expect(edl!.date, DateTime(2024, 3, 1));
      expect(edl.content.meters.single.value, '15230');
      await tester.pumpWidget(const SizedBox());
      container.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
  });

  // Fichiers réels à contrôler avant import, hors du dépôt :
  // INSPECTION_IMPORT_DIR=tests/reels/edl flutter test <ce fichier>
  test('fichiers réels', () {
    final dir = Platform.environment['INSPECTION_IMPORT_DIR'];
    if (dir == null) return;
    for (final f in Directory(dir).listSync().whereType<File>()) {
      if (!f.path.endsWith('.json')) continue;
      for (final lot in parseInspectionImport(f.readAsStringSync())) {
        expect(lot.errors, isEmpty, reason: f.path);
      }
    }
  });
}
