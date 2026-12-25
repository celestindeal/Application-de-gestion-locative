import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/data/providers.dart';
import 'package:gestion_locative/modules/patrimoine/patrimoine_providers.dart';
import 'package:gestion_locative/modules/prospection/listing_providers.dart';
import 'package:gestion_locative/modules/prospection/listing_service.dart';
import 'package:gestion_locative/modules/prospection/logic/listing_import.dart';
import 'package:gestion_locative/modules/prospection/logic/listing_text.dart';
import 'package:gestion_locative/modules/prospection/logic/zone.dart';
import 'package:gestion_locative/modules/prospection/models/listing.dart';
import 'package:gestion_locative/modules/prospection/models/project_note.dart';
import 'package:gestion_locative/modules/prospection/models/prospect_settings.dart';
import 'package:gestion_locative/modules/prospection/models/public_rents.dart';
import 'package:gestion_locative/modules/prospection/models/study_settings.dart';
import 'package:gestion_locative/modules/prospection/models/travel_table.dart';
import 'package:gestion_locative/modules/prospection/prospection_providers.dart';
import 'package:gestion_locative/services/geo_service.dart';
import 'package:gestion_locative/services/public_http.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sembast/sembast_memory.dart';

const _lon = 2.4, _lat = 47.0;

/// Communes inventées, avec des temps relevés sur de vrais trajets.
CommuneTravel _commune(
  int i,
  String name,
  double? minutes, {
  List<String>? codes,
}) => CommuneTravel(
  code: '9900$i',
  name: name,
  lon: _lon + i / 100,
  lat: _lat,
  postalCodes: codes ?? ['9910$i'],
  minutes: minutes,
);

final _table = TravelTable(
  originLon: _lon,
  originLat: _lat,
  communes: [
    _commune(1, 'Aigremont', 10.5),
    _commune(2, 'La Tournelle', 20.1),
    _commune(3, 'Sorbières', 21),
    _commune(4, 'Grandville', 30),
    _commune(5, 'Saint-Marc', 26.9),
    _commune(6, 'Les Essarts', null),
    _commune(7, 'Villeneuve', 12, codes: ['99107']),
    _commune(8, 'Villeneuve', 40, codes: ['99108']),
  ],
);

ProspectSettings _settings({
  int max = 25,
  double correction = 1,
  List<String> excluded = const ['99004'],
  List<String> included = const [],
}) => ProspectSettings(
  originLabel: 'Mairie',
  originLon: _lon,
  originLat: _lat,
  departments: const ['99'],
  maxMinutes: max,
  correction: correction,
  excluded: excluded,
  included: included,
);

Listing _in(String city, {String postalCode = ''}) =>
    Listing(id: city, city: city, postalCode: postalCode);

const _headers = {'content-type': 'application/json; charset=utf-8'};

/// Faux services de l'État, qui notent les adresses appelées.
class _FakeServices {
  final calls = <Uri>[];
  bool down = false;
  String cityCode = '99001';
  String kind = 'housenumber';
  double score = 0.93;

  late final client = PublicHttpClient(
    MockClient((request) async {
      calls.add(request.url);
      if (down) return http.Response('', 503);
      return http.Response(
        jsonEncode(_answer(request.url)),
        200,
        headers: _headers,
      );
    }),
  );

  Object _answer(Uri url) => switch (url.path) {
    '/geocodage/search' => {
      'features': [
        {
          'properties': {
            'label': '4 Chemin des Vignes 99101 Aigremont',
            'type': kind,
            'score': score,
            'citycode': cityCode,
            'city': 'Aigremont',
            'postcode': '99101',
          },
          'geometry': {
            'coordinates': [2.45, 47.01],
          },
        },
      ],
    },
    '/navigation/itineraire' => {'duration': 13.2, 'distance': 9.8},
    '/navigation/isochrone' => {
      'geometry': {
        'type': 'Polygon',
        'coordinates': [
          [
            [2.3, 47.0],
            [2.4, 47.1],
            [2.5, 47.0],
            [2.3, 47.0],
          ],
        ],
      },
    },
    _ => [
      for (final (i, name) in ['Aigremont', 'Fontbelle'].indexed)
        {
          'code': '9900${i + 1}',
          'nom': name,
          'codesPostaux': ['9910${i + 1}'],
          'mairie': {
            'type': 'Point',
            'coordinates': [2.4 + i / 100, 47.0],
          },
        },
      {
        'code': '99099',
        'nom': 'Trop-Loin',
        'codesPostaux': ['99199'],
        'mairie': {
          'type': 'Point',
          'coordinates': [5.0, 47.0],
        },
      },
    ],
  };
}

void main() {
  late _FakeServices services;
  late ProviderContainer c;
  var n = 0;

  setUp(() async {
    services = _FakeServices();
    final db = await newDatabaseFactoryMemory().openDatabase('annonces${n++}');
    c = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        geoServiceProvider.overrideWithValue(
          GeoService(
            services.client,
            pace: Duration.zero,
            retryDelay: Duration.zero,
          ),
        ),
      ],
    );
    addTearDown(c.dispose);
  });

  Future<void> withZone() async {
    await c.read(prospectSettingsRepositoryProvider).save(_settings());
    await c.read(travelTableRepositoryProvider).save(_table);
  }

  ListingStore store() => c.read(listingStoreProvider);

  group('Zone', () {
    test('T1 : le temps maximum filtre, une commune exclue le reste', () {
      ZoneState at(String city, int max) =>
          Zone(_settings(max: max), _table).stateOf(_in(city));
      expect(at('Aigremont', 15), ZoneState.inside);
      expect(at('La Tournelle', 15), isNot(ZoneState.inside));
      expect(at('Sorbières', 15), isNot(ZoneState.inside));
      for (final city in ['Aigremont', 'La Tournelle', 'Sorbières']) {
        expect(at(city, 25), ZoneState.inside);
      }
      expect(at('Grandville', 45), ZoneState.excluded);
    });

    test('marge, hors zone, temps inconnu, ajout forcé', () {
      final zone = Zone(_settings(included: ['99008', '99004']), _table);
      expect(zone.stateOf(_in('Saint-Marc')), ZoneState.margin);
      expect(
        zone.stateOf(_in('Saint-Marc'), maxMinutes: 15),
        ZoneState.outside,
      );
      expect(zone.stateOf(_in('Les Essarts')), ZoneState.unknown);
      expect(zone.stateOf(_in('Ailleurs')), ZoneState.unknown);
      expect(
        zone.stateOf(_in('Villeneuve', postalCode: '99108')),
        ZoneState.inside,
      );
      // L'exclusion l'emporte sur l'ajout.
      expect(zone.stateOf(_in('Grandville')), ZoneState.excluded);
    });

    test('commune reconnue sans accent ni tiret, jamais devinée', () {
      final zone = Zone(_settings(), _table);
      expect(zone.findCommune('SORBIERES')?.code, '99003');
      expect(zone.findCommune('St Marc')?.code, '99005');
      expect(zone.findCommune('Villeneuve'), isNull);
      expect(
        zone.findCommune('Villeneuve', postalCode: '99107')?.code,
        '99007',
      );
      expect(zone.findCommune('Aigremont', postalCode: '75001'), isNull);
    });

    test('correction des temps', () {
      final zone = Zone(_settings(correction: 1.3), _table);
      expect(zone.travelOf(_in('La Tournelle'))!.minutes, closeTo(26.13, .01));
      expect(zone.stateOf(_in('La Tournelle')), ZoneState.margin);
      expect(correctionFor(ignMinutes: 20, realMinutes: 22), 1.1);
      expect(correctionFor(ignMinutes: 0, realMinutes: 22), isNull);
      expect(correctionFor(ignMinutes: 20, realMinutes: null), isNull);
    });

    test('comptage à chaque cran', () {
      final zone = Zone(_settings(), _table);
      final all = [_in('Aigremont'), _in('La Tournelle'), _in('Sorbières')];
      expect([20, 21, 25].map((m) => zone.countInside(all, m)), [1, 3, 3]);
    });

    test('un trajet exact remplace celui de la commune', () {
      final zone = Zone(_settings(), _table);
      Listing at(String origin) => Listing(
        id: 'x',
        city: 'Aigremont',
        address: '4 chemin des Vignes',
        place: ListingPlace(
          query: '4 chemin des Vignes Aigremont',
          lon: 2.4,
          lat: 47,
          precision: PlacePrecision.exacte,
          originKey: origin,
          minutes: 27,
        ),
      );
      expect(travelLabel(zone.travelOf(at(_table.originKey))), '27 min');
      expect(zone.stateOf(at(_table.originKey)), ZoneState.margin);
      // Calculé depuis un ancien point de départ : on ne s'y fie plus.
      expect(travelLabel(zone.travelOf(at('0.0000,0.0000'))), '≈ 11 min');
    });

    test('bouger le curseur ne fait aucun appel réseau', () async {
      await withZone();
      c.listen(zoneProvider, (_, _) {});
      c.listen(zoneMinutesProvider, (_, _) {});
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final cursor = c.read(zoneCursorProvider.notifier);
      for (final m in [10, 15, 40]) {
        cursor.move(m);
        expect(c.read(zoneMinutesProvider), m);
      }
      await cursor.save(20);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(c.read(zoneMinutesProvider), 20);
      expect(c.read(zoneProvider).settings.maxMinutes, 20);
      expect(services.calls, isEmpty);
    });
  });

  group('Calcul des trajets', () {
    test('communes du rayon, contours, puis reprise sans recalcul', () async {
      await c.read(prospectSettingsRepositoryProvider).save(_settings());
      final travel = c.read(travelProgressProvider.notifier);
      await travel.compute();
      expect(c.read(travelProgressProvider).failed, isFalse);
      final t = (await c.read(travelTableRepositoryProvider).getAll()).single;
      expect(t.communes.map((x) => x.name), ['Aigremont', 'Fontbelle']);
      expect(t.isComplete, isTrue);
      expect(t.outlines.keys, containsAll([10, 15, 20, 25]));
      services.calls.clear();
      await travel.compute();
      expect(services.calls.map((u) => u.host).toSet(), {'geo.api.gouv.fr'});
    });

    test('IGN en panne : ce qui est connu est gardé', () async {
      await withZone();
      services.down = true;
      await c.read(travelProgressProvider.notifier).compute();
      final p = c.read(travelProgressProvider);
      expect((p.running, p.failed), (false, true));
      final t = (await c.read(travelTableRepositoryProvider).getAll()).single;
      expect(t.communes.length, _table.communes.length);
    });
  });

  group('Annonces', () {
    test('T8 : IGN en panne, l’annonce est enregistrée, à refaire', () async {
      await withZone();
      services.down = true;
      final l = _in('Aigremont').withValues({'address': '4 chemin des Vignes'});
      await store().save(l);
      expect(await store().locate(l.id), isFalse);
      final repository = c.read(listingRepositoryProvider);
      final saved = (await repository.getById(l.id))!;
      expect(saved.inseeCode, '99001');
      expect(saved.currentPlace!.failed, isTrue);
      services.down = false;
      expect(await store().locate(l.id), isTrue);
      final done = (await repository.getById(l.id))!.currentPlace!;
      expect((done.failed, done.minutes), (false, 13.2));
      expect(done.precision, PlacePrecision.exacte);
    });

    test('adresse d’une autre commune ou seulement ressemblante : refusée, '
        'sans la dire à refaire', () async {
      await withZone();
      for (final (code, score) in [('75056', 0.93), ('99001', 0.68)]) {
        services
          ..cityCode = code
          ..score = score;
        final l = Listing(
          id: code,
          city: 'Aigremont',
          address: '4 chemin des Vignes',
        );
        await store().save(l);
        await store().locate(l.id);
        final place = (await c.read(listingRepositoryProvider).getById(l.id))!
            .currentPlace!;
        expect((place.hasPoint, place.failed), (false, false));
      }
    });

    test('le nom de la commune corrige un code INSEE faux', () {
      final zone = Zone(_settings(), _table);
      final l = _in('Aigremont').withValues({'inseeCode': '99002'});
      expect(ListingStore.withCommune(l, zone).inseeCode, '99001');
    });

    test('le prix est historisé, un par jour', () {
      var l = _in('Aigremont');
      l = l.withValues({'priceCents': 16000000}, now: DateTime(2026, 9, 1));
      l = l.withValues({'priceCents': 16000000}, now: DateTime(2026, 9, 5));
      l = l.withValues({'priceCents': 12000000}, now: DateTime(2026, 11, 2, 8));
      l = l.withValues({'priceCents': 12900000}, now: DateTime(2026, 11, 2, 9));
      expect(l.prices.map((p) => p.priceCents), [16000000, 12900000]);
    });

    test('« À visiter » crée une seule piste, reprise de la fiche', () async {
      await withZone();
      final l = _in('Aigremont').withValues({
        'type': 'maison',
        'priceCents': 9000000,
        'livingArea': 70,
        'year': 1930,
        'coOwnership': false,
        'sources': [
          ListingSource(
            url: 'https://www.example.com/annonce/123456',
            firstSeen: DateTime(2026),
            lastSeen: DateTime(2026),
          ).toJson(),
        ],
      });
      await store().save(l);
      final o = await store().promote(
        l,
        notes: (id) => [
          ProjectNote(id: 'questions', buildingId: id, kind: NoteKind.aFaire),
        ],
      );
      final note = await c
          .read(projectNoteRepositoryProvider)
          .getById('questions');
      expect(note!.buildingId, o.buildingId);
      expect((o.title, o.askingPriceCents), ('Maison · Aigremont', 9000000));
      expect((o.surface, o.lotCount), (70, null));
      final b = await c.read(buildingRepositoryProvider).getById(o.buildingId!);
      expect((b!.constructionYear, b.isProject), (1930, true));
      // La fiche affichée est encore l'ancienne : pas de deuxième piste.
      expect((await store().promote(l)).id, o.id);
      expect(
        await c.read(opportunityRepositoryProvider).getAll(),
        hasLength(1),
      );
      final saved = await c.read(listingRepositoryProvider).getById(l.id);
      expect(saved!.stage, ListingStage.aVisiter);
      expect(
        (await store().twinOf(
          Listing(
            id: 'autre',
            sources: [
              ListingSource(
                url: 'http://example.com/annonce/123456?utm=x',
                firstSeen: DateTime(2026),
                lastSeen: DateTime(2026),
              ),
            ],
          ),
        ))?.id,
        l.id,
      );
    });
  });

  group('Texte et liens', () {
    test('contacts retirés, prix et surfaces gardés', () {
      const text =
          'Maison 120 000 €, 98,3 m². Tél 06 12 34 56 78 ou +33 6.12.34.56.78, '
          'jean@exemple.fr. Réf 0123456789012.';
      final out = withoutContacts(text);
      expect(out, contains('120 000 €, 98,3 m²'));
      expect(out, contains('0123456789012'));
      expect(out, isNot(contains('34 56')));
      expect(out, isNot(contains('34.56')));
      expect(out, isNot(contains('exemple.fr')));
    });

    test('lien et texte séparés, liens dangereux refusés', () {
      final p = splitPasted('Belle maison https://www.leboncoin.fr/v/1234.');
      expect(p.url, 'https://www.leboncoin.fr/v/1234');
      expect(p.text, startsWith('Belle maison'));
      expect(siteOf(p.url), 'Leboncoin');
      expect(webLink('javascript:alert(1)'), isNull);
      expect(webLink('n’importe quoi'), isNull);
      expect(sameLink('', ''), isFalse);
      expect(
        sameLink('https://a.fr/bien?id=1', 'https://a.fr/bien?id=2'),
        isFalse,
      );
    });
  });

  group('Import annonce-v1', () {
    String json(Map<String, Object?> values) =>
        'Voici :\n```json\n${jsonEncode({'format': 'annonce-v1', ...values})}\n```';

    test('valeurs lues, inconnues laissées inconnues', () {
      final d = parseListingJson(
        json({
          'url': 'https://www.example.com/1',
          'type': 'maison',
          'commune': 'Aigremont',
          'prix': 90000,
          'surface_habitable': 0,
          'surface_terrain': '1 250,5 m²',
          'pieces': null,
          'dpe': 'vierge',
          'etat': 'a_renover',
          'nb_logements_existants': 0,
          'copropriete': false,
          'espaces': [
            {'type': 'dependance', 'surface': null, 'extrait': 'dépendance'},
            {'type': 'grange', 'surface': 40, 'surface_source': 'annonce'},
          ],
          'alertes': [
            {'type': '', 'extrait': ''},
          ],
        }),
      );
      expect(d.values['priceCents'], 9000000);
      expect(d.values['landArea'], 1250.5);
      expect(d.values['existingUnits'], 0);
      expect(d.values['coOwnership'], isFalse);
      for (final k in ['livingArea', 'rooms', 'dpe', 'alerts', 'inseeCode']) {
        expect(d.values, isNot(contains(k)));
      }
      expect(d.warnings, hasLength(2));
      final l = applyDraft(_in(''), d, d.values.keys.toSet());
      expect(l.spaces.first.surface, isNull);
      expect(spaceText(l.spaces.first), 'Dépendance, surface à demander');
      expect(l.spaces.last.surface, 40);
      expect(l.url, 'https://www.example.com/1');
      expect(l.origins['priceCents'], ValueOrigin.annonce);
    });

    test('une valeur saisie n’est pas remplacée sans accord', () {
      final l = _in('Aigremont')
          .withValues({'livingArea': 70}, origin: ValueOrigin.utilisateur)
          .withValues({'rooms': 3}, origin: ValueOrigin.annonce);
      final d = parseListingJson(
        json({
          'commune': 'Aigremont',
          'surface_habitable': 72,
          'pieces': 4,
          'annee': 1930,
        }),
      );
      final changes = {for (final x in d.changesFor(l)) x.key: x};
      expect(changes.keys, {'livingArea', 'rooms', 'year'});
      expect(changes['livingArea']!.before, contains('70'));
      expect(changes['livingArea']!.acceptedByDefault, isFalse);
      expect(changes['rooms']!.acceptedByDefault, isTrue);
      expect(changes['year']!.before, isNull);
      final after = applyDraft(l, d, {'year'});
      expect((after.livingArea, after.rooms, after.year), (70, 3, 1930));
    });

    test('JSON inutilisable : message clair', () {
      for (final bad in ['', 'bonjour', '{"format": "autre"}', '{"a": ']) {
        expect(() => parseListingJson(bad), throwsFormatException);
      }
      expect(claudeRequest(), contains('"format": "annonce-v1"'));
    });
  });

  group('Réglages', () {
    test('export puis import, refus d’un autre fichier', () {
      final s = _settings(max: 15, correction: 1.1);
      final back = importSettings(
        exportSettings(
          s,
          StudySettings().withParams({StudyParam.targetYield: 8}),
        ),
        ProspectSettings(),
        StudySettings(),
      );
      expect(
        back.zone.toJson()..remove('updatedAt'),
        s.toJson()..remove('updatedAt'),
      );
      expect(back.study.values, {'targetYield': 8});
      expect(ProspectSettings().maxMinutes, 25);
      expect(ProspectSettings().hasOrigin, isFalse);
      expect(
        () => importSettings('{}', s, StudySettings()),
        throwsFormatException,
      );
      expect(
        () => importSettings('texte', s, StudySettings()),
        throwsFormatException,
      );
    });
  });

  group('T10 : aucun appel vers un site d’annonces', () {
    test('le client refuse toute autre adresse', () async {
      final client = PublicHttpClient(
        MockClient((_) async => fail('Appel parti')),
      );
      for (final url in [
        'https://www.leboncoin.fr/ad/1',
        'https://www.seloger.com/1',
        'https://www.bienici.com/1',
        'http://data.geopf.fr/geocodage/search',
        'https://data.geopf.fr.exemple.com/',
      ]) {
        await expectLater(
          () => client.get(Uri.parse(url)),
          throwsA(isA<http.ClientException>()),
        );
      }
    });

    test('le code ne contacte aucun site d’annonces', () {
      // Fichiers autorisés à ouvrir une connexion.
      const network = {
        'lib/data/sync/sync_remote.dart',
        'lib/services/gmail_service.dart',
        'lib/services/public_http.dart',
        'lib/services/geo_service.dart',
      };
      final sites = RegExp('leboncoin|seloger|bienici|jinka|moteurimmo');
      for (final f in Directory('lib').listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        final path = f.path.replaceAll(r'\', '/');
        // La mention obligatoire de l'ANIL cite leboncoin.
        final source = f.readAsStringSync().replaceAll(
          PublicRents.credit.split(', à partir ').last,
          '',
        );
        if (source.contains("import 'package:http/")) {
          expect(network, contains(path));
        }
        if (sites.hasMatch(source.toLowerCase())) {
          // Lecture de textes déjà reçus : aucune connexion possible ici.
          expect(
            path,
            anyOf(
              endsWith('logic/listing_text.dart'),
              endsWith('logic/mail_reader.dart'),
            ),
          );
          expect(source, isNot(contains('services/')));
        }
      }
    });
  });
}
