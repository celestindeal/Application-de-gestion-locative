import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/data/providers.dart';
import 'package:gestion_locative/modules/prospection/listing_providers.dart';
import 'package:gestion_locative/modules/prospection/listing_service.dart';
import 'package:gestion_locative/modules/prospection/logic/listing_catalog.dart';
import 'package:gestion_locative/modules/prospection/logic/study.dart';
import 'package:gestion_locative/modules/prospection/logic/urban.dart';
import 'package:gestion_locative/modules/prospection/logic/zone.dart';
import 'package:gestion_locative/modules/prospection/models/listing.dart';
import 'package:gestion_locative/modules/prospection/models/listing_checks.dart';
import 'package:gestion_locative/modules/prospection/models/prospect_settings.dart';
import 'package:gestion_locative/modules/prospection/models/study_settings.dart';
import 'package:gestion_locative/services/land_service.dart';
import 'package:gestion_locative/services/public_http.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sembast/sembast_memory.dart';

const _zoneA = PluZone(code: 'A', kind: 'A');
const _zoneU = PluZone(code: 'UAa', kind: 'U');

Listing _l({
  int? units = 1,
  List<PluZone> zones = const [_zoneA],
  String chosen = '',
  bool verified = false,
  List<PlaceRisk> risks = const [],
  PlacePrecision precision = PlacePrecision.exacte,
  ListingStudy study = const ListingStudy(rentCentsPerSqm: 1200),
}) {
  final bare = Listing(
    id: 'l',
    type: ListingType.maison,
    city: 'Aigremont',
    inseeCode: '99001',
    address: '4 chemin des Vignes',
    livingArea: 100,
    existingUnits: units,
    condition: ListingCondition.aRenover,
    prices: [PricePoint(date: DateTime(2026, 12), priceCents: 6000000)],
    divisionClues: const [ListingClue(type: 'entrees_independantes')],
    study: study,
  );
  final placed = bare.withValues({
    'place': ListingPlace(
      query: bare.placeQuery,
      lon: 2.45,
      lat: 47.01,
      precision: precision,
    ).toJson(),
  });
  return placed.withValues({
    'checks': ListingChecks(
      key: checksKey(placed, '99001'),
      zones: zones,
      risks: risks,
      chosenZone: chosen,
      verified: verified,
      at: DateTime(2026, 12),
    ).toJson(),
  });
}

CommuneRule _rule(
  String zones, {
  bool confirmed = false,
  ExtraUnitRule extra = ExtraUnitRule.refuse,
}) => CommuneRule(
  city: 'AIGREMONT',
  zones: zones,
  extraUnit: extra,
  confirmed: confirmed,
);

UrbanView _view(Listing l, [List<CommuneRule> rules = const []]) =>
    UrbanView(l, rules, '99001');

ListingAnalysis _study(Listing l, [List<CommuneRule> rules = const []]) =>
    ListingAnalysis(
      l,
      StudyContext(settings: StudySettings(rules: rules)),
      Zone(ProspectSettings(), null),
    );

void main() {
  test('T7 : zone A, un seul logement : orange, avec la règle', () {
    final u = _view(_l(), [_rule('A, N')]);
    final z = u.zones.single;
    expect(z.level, FindingLevel.orange);
    expect(z.rule!.statusLabel, 'à confirmer');
    expect(u.refused, isFalse);
    expect(u.doubts.single, contains('zone A'));
    // Sans règle non plus, jamais de rouge.
    expect(_view(_l()).zones.single.level, FindingLevel.orange);
    expect(_view(_l(units: null)).zones.single.level, FindingLevel.orange);
    // Logements déjà là : rien à créer.
    expect(_view(_l(units: 3)).zones.single.level, FindingLevel.info);
    expect(_view(_l(verified: true)).doubts, isEmpty);
  });

  test('le rouge demande une règle confirmée, et écarte la division', () {
    final open = _study(_l(), [_rule('A')]);
    expect(open.opinion.verdict, isNot(Verdict.ecartee));
    expect(open.scenarios.length, greaterThan(1));
    final closed = _study(_l(), [_rule('A', confirmed: true)]);
    expect(closed.opinion.verdict, Verdict.ecartee);
    expect(closed.scenarios, hasLength(1));
    // Vérifié par l'utilisateur ne lève pas une règle confirmée.
    expect(
      _view(_l(verified: true), [_rule('A', confirmed: true)]).refused,
      true,
    );
  });

  test('zone et secteur : UA vaut pour UAa, A jamais pour AU', () {
    final rules = [_rule('A'), _rule('UA', extra: ExtraUnitRule.libre)];
    expect(ruleFor(rules, 'Aigremont', 'UAa')!.zones, 'UA');
    expect(ruleFor(rules, 'Aigremont', 'Ap')!.zones, 'A');
    expect(ruleFor(rules, 'Aigremont', 'AU'), isNull);
    expect(ruleFor(rules, 'Aigremont', 'AUc'), isNull);
    expect(ruleFor(rules, 'Fontbelle', 'A'), isNull);
    // Le nom exact passe avant la zone plus large.
    expect(
      ruleFor(
        [...rules, _rule('Ap', confirmed: true)],
        'Aigremont',
        'Ap',
      )!.confirmed,
      isTrue,
    );
    for (final (kind, level) in [
      ('AUc', FindingLevel.info),
      ('Nh', FindingLevel.orange),
      ('Ah', FindingLevel.orange),
      ('U', FindingLevel.info),
    ]) {
      final z = PluZone(code: 'x', kind: kind);
      expect(readZone(z, _l(), const []).level, level, reason: kind);
    }
  });

  test('position approximative : toutes les zones, sans choisir', () {
    final u = _view(
      _l(zones: [_zoneA, _zoneU], precision: PlacePrecision.approchee),
    );
    expect((u.zones.length, u.uncertain, u.exact), (2, true, false));
    expect(u.doubts, ['zone du PLU à préciser']);
    final chosen = _view(_l(zones: [_zoneA, _zoneU], chosen: 'UAa'));
    expect(chosen.zones.single.zone.code, 'UAa');
    expect(chosen.doubts, isEmpty);
  });

  test('risques : seuls ceux qui arrêtent un projet pèsent', () {
    final l = _l(
      zones: [_zoneU],
      risks: const [
        PlaceRisk(key: 'radon', label: 'Radon'),
        PlaceRisk(key: 'inondation', label: 'Inondation'),
      ],
    );
    expect(_view(l).doubts, ['risque à vérifier : inondation']);
    // Adresse changée : les contrôles ne valent plus.
    final moved = l.withValues({'address': '9 rue Haute'});
    expect(_view(moved).checks, isNull);
    expect(_view(moved).doubts, isEmpty);
  });

  test('une règle lue après le gel vaut pour l’étude figée', () {
    final now = DateTime(2026, 12, 25);
    final frozen = StudyContext(settings: StudySettings())
        .freeze(_l(), '99001', now);
    final l = _l(study: ListingStudy(rentCentsPerSqm: 1200, frozen: frozen));
    expect(_study(l, [_rule('A', confirmed: true)]).urban.refused, isTrue);
  });

  group('Services', () {
    late List<Uri> calls;
    late Map<String, int> status;
    late ProviderContainer c;
    var n = 0;

    setUp(() async {
      calls = [];
      status = {};
      final client = PublicHttpClient(
        MockClient((r) async {
          calls.add(r.url);
          return http.Response.bytes(
            utf8.encode(jsonEncode(_answers[r.url.host])),
            status[r.url.host] ?? 200,
          );
        }),
      );
      c = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(
            await newDatabaseFactoryMemory().openDatabase('urba${n++}'),
          ),
          landServiceProvider.overrideWithValue(
            LandService(client, pace: Duration.zero, retryDelay: Duration.zero),
          ),
        ],
      );
      addTearDown(c.dispose);
    });

    Future<Listing> run(Listing l, {bool ok = true, bool force = false}) async {
      await c.read(listingRepositoryProvider).save(l);
      final store = c.read(listingStoreProvider);
      expect(await store.checkPlace(l.id, force: force), ok);
      return (await c.read(listingRepositoryProvider).getById(l.id))!;
    }

    test('adresse exacte : un point ; rue : un secteur', () async {
      final l = _l().withValues({'checks': null});
      final done = await run(l);
      expect(
        [for (final z in done.checks!.zones!) (z.code, z.url)],
        [('N', ''), ('UB', 'https://r/U.pdf')],
      );
      expect(
        [for (final r in done.checks!.risks!) (r.label, r.status)],
        [('Inondation', 'Concerné'), ('Pollution des sols', 'Commune')],
      );
      String filter() => calls
          .firstWhere((u) => u.host == 'data.geopf.fr')
          .queryParameters['CQL_FILTER']!;
      // Latitude avant longitude : ordre attendu par le service.
      expect(filter(), contains('POINT(47.010000 2.450000)'));
      calls.clear();
      // Déjà fait : aucun nouvel appel.
      await run(done);
      expect(calls, isEmpty);
      await run(
        _l(precision: PlacePrecision.approchee).withValues({'checks': null}),
      );
      expect(filter(), contains('POLYGON(('));
    });

    test('panne : à refaire, l’ancien résultat et les choix restent', () async {
      status['georisques.gouv.fr'] = 503;
      final first = await run(_l().withValues({'checks': null}), ok: false);
      expect((first.checks!.risksFailed, first.checks!.risks), (true, null));
      expect(first.checks!.zones, hasLength(2));
      final chosen = first.withValues({
        'checks': first.checks!.withValues({'chosenZone': 'UB'}).toJson(),
      });
      status = {'data.geopf.fr': 503};
      final second = await run(chosen, ok: false, force: true);
      expect(second.checks!.zonesFailed, isTrue);
      expect(second.checks!.chosenZone, 'UB');
      expect(second.checks!.risks, hasLength(2));
    });

    test('commune seule : risques de la commune, pas de zone', () async {
      final done = await run(
        _l().withValues({'address': '', 'place': null, 'checks': null}),
      );
      expect(done.checks!.zones, isNull);
      expect(done.checks!.risks!.first.status, 'Commune');
      expect(calls.single.queryParameters, {'code_insee': '99001'});
      expect(_view(done).doubts, isEmpty);
    });
  });
}

final _answers = <String, Object>{
  'data.geopf.fr': {
    'features': [
      for (final (code, kind, url) in [
        ('UB', 'U', ''),
        ('UB', 'U', 'https://r/U.pdf'),
        ('N', 'N', null),
      ])
        {
          'properties': {
            'libelle': code,
            'typezone': kind,
            'libelong': null,
            'urlfic': url,
          },
        },
    ],
  },
  'georisques.gouv.fr': {
    'url': 'https://www.georisques.gouv.fr/rapport',
    'risquesNaturels': {
      'inondation': {
        'present': true,
        'libelle': 'Inondation',
        'libelleStatutCommune': 'Commune',
        'libelleStatutAdresse': 'Concerné',
      },
      'radon': {'present': false, 'libelle': 'Radon'},
    },
    'risquesTechnologiques': {
      'pollutionSols': {
        'present': true,
        'libelle': 'Pollution des sols',
        'libelleStatutCommune': 'Commune',
      },
    },
  },
};
