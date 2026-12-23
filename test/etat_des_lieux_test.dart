import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/modules/location/inspection/inspection_defaults.dart';
import 'package:gestion_locative/modules/location/inspection/inspection_text.dart';
import 'package:gestion_locative/modules/location/lease_document/doc_model.dart';
import 'package:gestion_locative/modules/location/lease_document/lease_doc_data.dart';
import 'package:gestion_locative/modules/location/models/inspection.dart';
import 'package:gestion_locative/modules/location/models/lease.dart';
import 'package:gestion_locative/modules/location/models/tenant.dart';
import 'package:gestion_locative/modules/parametres/models/landlord_settings.dart';
import 'package:gestion_locative/modules/patrimoine/models/lease_info.dart';
import 'package:gestion_locative/modules/patrimoine/models/property.dart';
import 'package:gestion_locative/modules/societes/models/company.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

Property _lot({bool furnished = true, int rooms = 2}) => Property(
  id: 'p',
  name: 'T2',
  address: '1 rue du Test',
  postalCode: '42000',
  city: 'Saint-Étienne',
  rooms: rooms,
  surface: 40,
  furnished: furnished,
  leaseInfo: const DwellingInfo(
    furniture: [
      FurnitureItem(
        minimal: MinimalFurniture.oven,
        label: 'Four',
        condition: 'bon état',
      ),
      FurnitureItem(label: 'Chaise', quantity: 4),
      FurnitureItem(label: 'Chaise', condition: 'rayée'),
    ],
  ),
);

LeaseDocData _data(Property lot, {List<String> tenants = const ['Exemple']}) =>
    LeaseDocData(
      lease: Lease(
        id: 'l',
        propertyId: 'p',
        tenantIds: tenants,
        startDate: DateTime(2027),
        rentCents: 50000,
      ),
      property: lot,
      company: Company(
        id: Company.personalId,
        name: 'Nom propre',
        kind: CompanyKind.personal,
        managerName: 'Alex Morel',
        address: '2 rue du Test',
      ),
      tenants: [for (final t in tenants) Tenant(id: t, lastName: t)],
      landlord: const LandlordSettings(),
    );

Inspection _inspection(InspectionKind kind, InspectionContent content) =>
    Inspection(
      id: Inspection.idFor('l', kind),
      leaseId: 'l',
      propertyId: 'p',
      kind: kind,
      date: kind == InspectionKind.entree ? DateTime(2027) : DateTime(2028),
      content: content,
    );

List<DocTable> _tables(DocFile f) => f.blocks.whereType<DocTable>().toList();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    Intl.defaultLocale = 'fr_FR';
    await initializeDateFormatting('fr_FR');
  });

  final lot = _lot();
  final list = InspectionList(id: 'p', content: suggestedContent(lot));
  InspectionContent entryContent([InspectionList? l]) =>
      contentFor(kind: InspectionKind.entree, lot: lot, list: l ?? list)!;

  test('liste proposée : une chambre de moins que de pièces', () {
    List<String> names(int rooms) => [
      for (final r in suggestedContent(_lot(rooms: rooms)).rooms) r.name,
    ];
    expect(names(1), contains('Pièce principale'));
    expect(names(1).where((n) => n.startsWith('Chambre')), isEmpty);
    expect(names(4).where((n) => n.startsWith('Chambre')), [
      'Chambre 1',
      'Chambre 2',
      'Chambre 3',
    ]);
  });

  test('entrée : meubles du lot, clés uniques, ancien état repris', () {
    final c = entryContent();
    expect(c.all.map((i) => i.key).toSet().length, c.all.length);
    expect(c.furniture.map((i) => i.label), ['Four', 'Chaise', 'Chaise']);
    expect(c.furniture.first.condition, ItemCondition.bon);
    expect(c.furniture.first.note, '');
    expect(c.furniture.last.note, 'rayée');
    expect(c.keys.first.value, '2');
    final vide = contentFor(
      kind: InspectionKind.entree,
      lot: _lot(furnished: false),
      list: list,
    )!;
    expect(vide.furniture, isEmpty);
    expect(contentFor(kind: InspectionKind.entree, lot: lot), isNull);
  });

  test('liste modifiée : signalée, puis reprise sans perdre les états', () {
    final done = entryContent().map(
      (i) => i.observed(condition: ItemCondition.usage, note: 'vu'),
    );
    expect(done.sameStructure(entryContent()), isTrue);
    final longer = entryContent(
      InspectionList(
        id: 'p',
        content: InspectionContent(
          rooms: [...list.content.rooms.skip(1), newRoom('Cave')],
          keys: list.content.keys,
          meters: list.content.meters,
        ),
      ),
    );
    expect(done.sameStructure(longer), isFalse);
    final updated = done.updatedFrom(longer);
    expect(updated.sameStructure(longer), isTrue);
    expect(updated.rooms.first.items.first.note, 'vu');
    expect(updated.rooms.last.items.first.isBlank, isTrue);
  });

  test('entrée vierge : lettres à entourer, mentions obligatoires', () {
    final d = _data(lot);
    final i = _inspection(InspectionKind.entree, entryContent().blank);
    final f = inspectionDocFile(d, i);
    expect(inspectionBlockers(d), isEmpty);
    expect(inspectionWarnings(i), hasLength(1));
    expect(_tables(f)[2].rows.first[1], 'N   B   U   M   A');
    final fields = f.blocks.whereType<DocField>().map((b) => b.label);
    expect(fields, containsAll(['Domicile', 'Adresse', 'Nom et prénom']));
    expect(f.blocks.whereType<DocSignatures>().single.signers, hasLength(2));
    expect(inspectionFileStem(d, i), startsWith('EtatDesLieux_Entree_'));
    expect(inspectionBlockers(_data(lot, tenants: const [])), hasLength(1));
  });

  test('sortie : comparaison ligne à ligne avec l’entrée', () {
    final entry = _inspection(
      InspectionKind.entree,
      entryContent().map(
        (i) => i.observed(
          condition: ItemCondition.bon,
          value: '12',
          note: 'rayure',
        ),
      ),
    );
    final blank = contentFor(
      kind: InspectionKind.sortie,
      lot: lot,
      list: list,
      entry: entry,
    )!;
    expect(blank.all.every((i) => i.isBlank), isTrue);
    final exit = _inspection(
      InspectionKind.sortie,
      blank.map((i) => i.observed(condition: ItemCondition.mauvais)),
    );
    final f = inspectionDocFile(_data(lot), exit, entry: entry);
    final room = _tables(f)[2];
    expect(room.headers, hasLength(4));
    expect(room.rows.first.sublist(1), ['Bon · rayure', 'Mauvais', '']);
    expect(_tables(f)[1].rows.first[1], '12');
    expect(
      f.blocks.whereType<DocField>().map((b) => b.value),
      contains('établi le 01/01/2027'),
    );
    for (final t in _tables(f)) {
      expect(t.flex.length, t.headers.length);
      expect(t.rows.every((r) => r.length == t.headers.length), isTrue);
    }
  });

  test('PDF et RTF générés', () async {
    final entry = _inspection(InspectionKind.entree, entryContent());
    final exit = _inspection(InspectionKind.sortie, entry.content.blank);
    final dir = Platform.environment['INSPECTION_SAMPLES_DIR'];
    for (final (name, f) in [
      ('entree', inspectionDocFile(_data(lot), entry)),
      ('sortie', inspectionDocFile(_data(lot), exit, entry: entry)),
    ]) {
      final pdf = await renderPdf(f);
      expect(pdf.length, greaterThan(1000));
      expect(renderRtf(f).length, greaterThan(1000));
      if (dir != null) {
        Directory(dir).createSync(recursive: true);
        File('$dir/$name.pdf').writeAsBytesSync(pdf);
      }
    }
  });
}
