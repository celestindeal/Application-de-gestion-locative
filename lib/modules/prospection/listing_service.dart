import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../data/repository.dart';
import '../../services/geo_service.dart';
import '../../services/land_service.dart';
import '../../services/open_data_service.dart';
import '../../services/public_http.dart';
import '../patrimoine/models/building.dart';
import '../patrimoine/patrimoine_providers.dart';
import 'listing_providers.dart';
import 'logic/listing_merge.dart';
import 'logic/listing_reader.dart';
import 'logic/market.dart';
import 'logic/urban.dart';
import 'logic/zone.dart';
import 'models/listing.dart';
import 'models/listing_checks.dart';
import 'models/market_sales.dart';
import 'models/opportunity.dart';
import 'models/project_note.dart';
import 'models/prospect_settings.dart';
import 'models/public_rents.dart';
import 'models/study_settings.dart';
import 'models/travel_table.dart';
import 'project_service.dart';
import 'prospection_providers.dart';

/// Opérations sur les annonces, indépendantes de l'interface (testées dans
/// `test/annonces_test.dart`).
class ListingStore {
  ListingStore({
    required this.listings,
    required this.opportunities,
    required this.buildings,
    required this.projects,
    required this.geo,
    required this.zone,
    required this.studySettings,
    required this.publicRents,
    required this.openData,
    required this.marketSales,
    required this.land,
    required this.projectNotes,
  });

  final Repository<Listing> listings;
  final Repository<Opportunity> opportunities;
  final Repository<Building> buildings;
  final ProjectStore projects;
  final GeoService geo;
  final Repository<StudySettings> studySettings;
  final Repository<PublicRents> publicRents;
  final OpenDataService openData;
  final Repository<MarketSales> marketSales;
  final LandService land;
  final Repository<ProjectNote> projectNotes;

  /// Zone actuelle (réglages et table des trajets).
  final Future<Zone> Function() zone;

  /// Annonce déjà enregistrée avec le même lien ou la même référence.
  Future<Listing?> twinOf(Listing l) async => (await listings.getAll())
      .where((x) => x.id != l.id && sameSource(x, l))
      .firstOrNull;

  /// Lit le texte et enregistre la fiche. Aucun service extérieur n'est
  /// attendu : une panne ne bloque jamais l'ajout. Lancer [refresh] ensuite.
  Future<Listing> save(Listing l) async {
    final study = await studySettings.getById(StudySettings.settingsId);
    final z = await zone();
    final read = withReading(
      l,
      dictionary: study?.dictionary ?? const {},
      communes: z.table?.communes ?? const [],
    );
    final saved = withCommune(read, z);
    await listings.save(saved);
    return saved;
  }

  /// Change une fiche à partir de sa version enregistrée. [origin] nul pour ce
  /// qui n'est pas une donnée du bien (étude, éléments retirés).
  Future<void> change(
    String id,
    Map<String, Object?> Function(Listing l) values, {
    ValueOrigin? origin,
  }) async {
    final l = await listings.getById(id);
    if (l != null) await save(l.withValues(values(l), origin: origin));
  }

  /// Complète ou corrige le code INSEE d'après le nom de la commune, qui fait
  /// foi : un code lu ailleurs peut être faux.
  static Listing withCommune(Listing l, Zone zone) {
    if (l.city.trim().isEmpty) {
      return l.inseeCode.isEmpty
          ? l
          : l.withValues({'inseeCode': ''}, origin: ValueOrigin.calcul);
    }
    final known = l.inseeCode.isEmpty ? null : zone.communeOf(l);
    if (known != null && normalizeCity(known.name) == normalizeCity(l.city)) {
      return l;
    }
    final found = zone.findCommune(l.city, postalCode: l.postalCode);
    // Table absente ou commune lointaine : on ne peut pas vérifier le code.
    if (found == null && known == null) return l;
    return l.withValues({
      'inseeCode': found?.code ?? '',
      if (found != null &&
          l.postalCode.isEmpty &&
          found.postalCodes.length == 1)
        'postalCode': found.postalCodes.first,
    }, origin: ValueOrigin.calcul);
  }

  /// Contrôles extérieurs d'une fiche enregistrée. Vrai si tous ont répondu.
  Future<bool> refresh(String id) async {
    final located = await locate(id);
    final rents = await _loadRents(id);
    final market = await loadMarket(id);
    final checked = await checkPlace(id);
    return located && rents && market && checked;
  }

  /// Autour d'une rue, le bien peut être dans plusieurs zones du PLU.
  static const _streetRadiusM = 300.0;

  /// Zone du PLU et risques du lieu, refaits après six mois ou si [force].
  /// Une panne est notée « à refaire ». Vrai si tout a répondu.
  Future<bool> checkPlace(String id, {bool force = false}) async {
    final l = await listings.getById(id);
    if (l == null) return true;
    final code = (await zone()).communeOf(l)?.code ?? l.inseeCode;
    final key = checksKey(l, code);
    if (key.isEmpty) return true;
    final known = l.checks?.key == key ? l.checks : null;
    final now = DateTime.now();
    if (!force &&
        known?.at != null &&
        !known!.zonesFailed &&
        !known.risksFailed &&
        now.difference(known.at!).inDays < 180) {
      return true;
    }
    final place = l.currentPlace;
    final point = place != null && place.hasPoint
        ? (place.lon!, place.lat!)
        : null;
    Future<T?> attempt<T>(Future<T> Function() call) async {
      try {
        return await call();
      } on ServiceException {
        return null;
      }
    }

    final (zones, risks) = await (
      attempt(
        () async => point == null
            ? const <PluZone>[]
            : await land.zones(
                point,
                radiusM: place!.precision == PlacePrecision.exacte
                    ? 0
                    : _streetRadiusM,
              ),
      ),
      attempt(() => land.risks(at: point, cityCode: code)),
    ).wait;
    // La fiche a pu changer pendant l'appel.
    final latest = await listings.getById(id);
    if (latest == null || checksKey(latest, code) != key) return false;
    final before = latest.checks?.key == key ? latest.checks : null;
    final found = point == null ? null : zones ?? before?.zones;
    await listings.save(
      latest.withValues({
        'checks': ListingChecks(
          key: key,
          zones: found,
          zonesFailed: zones == null,
          risks: risks?.risks ?? before?.risks,
          risksUrl: risks?.url ?? before?.risksUrl ?? '',
          risksFailed: risks == null,
          // Un choix ne vaut que si la zone existe toujours.
          chosenZone: found?.any((z) => z.code == before?.chosenZone) ?? false
              ? before!.chosenZone
              : '',
          verified: before?.verified ?? false,
          at: now,
        ).toJson(),
      }),
    );
    return zones != null && risks != null;
  }

  /// Choix de l'utilisateur sur les contrôles (zone retenue, « vérifié »).
  Future<void> changeChecks(String id, Map<String, Object?> values) =>
      change(id, (l) => {'checks': l.checks?.withValues(values).toJson()});

  /// Ventes de la commune, relues tous les six mois (deux livraisons par an),
  /// et des communes proches s'il y en a trop peu. Vrai si tout a répondu.
  Future<bool> loadMarket(String id) async {
    final l = await listings.getById(id);
    if (l == null || comparableHouse(l.type) == null) return true;
    final z = await zone();
    final code = z.communeOf(l)?.code ?? l.inseeCode;
    if (code.isEmpty) return true;
    try {
      final own = await _sales(code);
      final settings =
          await studySettings.getById(StudySettings.settingsId) ??
          StudySettings();
      final enough = marketFor(l, code, {code: own}, settings, DateTime.now());
      final center = z.communeOf(l);
      if (!enough.needsNearby || center == null) return true;
      final ring = await geo.outline((center.lon, center.lat), 10);
      final near = [
        for (final c in z.table!.communes)
          if (c.code != code &&
              !z.settings.excluded.contains(c.code) &&
              insideOutline((c.lon, c.lat), ring))
            c.code,
      ];
      for (final c in near) {
        await _sales(c);
      }
      await marketSales.save(
        MarketSales(
          cityCode: code,
          sales: own.sales,
          nearby: near,
          fetchedAt: own.fetchedAt,
        ),
      );
      return true;
    } on ServiceException {
      return false;
    }
  }

  Future<MarketSales> _sales(String code) async {
    final known = await marketSales.getById(MarketSales.idOf(code));
    final now = DateTime.now();
    if (known != null && now.difference(known.fetchedAt).inDays < 180) {
      return known;
    }
    final fresh = MarketSales(
      cityCode: code,
      nearby: known?.nearby,
      sales: groupSales(
        await openData.sales(code, DateTime(now.year, now.month - 60, now.day)),
      ),
    );
    await marketSales.save(fresh);
    return fresh;
  }

  /// Loyers de la commune, si elle n'est pas déjà dans la table.
  Future<bool> _loadRents(String id) async {
    final l = await listings.getById(id);
    if (l == null) return true;
    final code = (await zone()).communeOf(l)?.code ?? l.inseeCode;
    final known = await publicRents.getById(PublicRents.fixedId);
    if (code.isEmpty || (known?.communes.containsKey(code) ?? false)) {
      return true;
    }
    try {
      await _addRents(await openData.rents(cityCode: code));
      return true;
    } on ServiceException {
      return false;
    }
  }

  /// Charge les loyers des [departments], limités aux communes de la zone.
  Future<void> loadAreaRents(List<String> departments) async {
    final codes = {
      for (final c in (await zone()).table?.communes ?? const <CommuneTravel>[])
        c.code,
    };
    final all = await openData.rents(departments: departments);
    await _addRents({
      // Une commune sans loyer publié est notée aussi : inutile de la
      // redemander.
      for (final c in codes) c: all[c] ?? const {},
    });
  }

  Future<void> _addRents(Map<String, Map<String, int>> found) async {
    final known = await publicRents.getById(PublicRents.fixedId);
    await publicRents.save(
      PublicRents(
        year: OpenDataService.rentsYear,
        communes: {
          // Un nouveau millésime remplace l'ancien.
          if (known?.year == OpenDataService.rentsYear) ...known!.communes,
          ...found,
        },
      ),
    );
  }

  /// Situe l'adresse et calcule le trajet exact. En cas de panne, le contrôle
  /// est noté « à refaire ». Vrai si la position est à jour.
  Future<bool> locate(String id) async {
    final l = await listings.getById(id);
    if (l == null || l.placeQuery.isEmpty) return true;
    final z = await zone();
    final s = z.settings;
    if (!s.hasOrigin) return true;
    final origin = TravelTable.keyOf(s.originLon!, s.originLat!);
    final current = l.currentPlace;
    if (current != null &&
        !current.failed &&
        (!current.hasPoint || current.originKey == origin)) {
      return true;
    }
    ListingPlace place;
    try {
      place = current != null && current.hasPoint ? current : await _find(l, z);
      if (place.hasPoint) {
        final t = await geo.travel(
          (s.originLon!, s.originLat!),
          (place.lon!, place.lat!),
        );
        place = ListingPlace(
          query: place.query,
          lon: place.lon,
          lat: place.lat,
          label: place.label,
          precision: place.precision,
          originKey: origin,
          minutes: t.minutes,
          km: t.km,
        );
      }
    } on ServiceException {
      place = ListingPlace(query: l.placeQuery, failed: true);
    }
    // La fiche a pu changer pendant l'appel.
    final latest = await listings.getById(id);
    if (latest == null || latest.placeQuery != place.query) return false;
    await listings.save(latest.withValues({'place': place.toJson()}));
    return !place.failed;
  }

  /// Relevé sur le service : une rue seulement ressemblante (« Rue de la
  /// Métairie » pour « place de la mairie ») obtient jusqu'à 0,68, une adresse
  /// exacte mal écrite au moins 0,76.
  static const _minScore = 0.75;

  /// Point d'une adresse. Sans correspondance sûre dans la bonne commune, pas
  /// de point : on ne devine pas.
  Future<ListingPlace> _find(Listing l, Zone z) async {
    final code = z.communeOf(l)?.code ?? l.inseeCode;
    for (final a in await geo.searchAddress(l.placeQuery)) {
      if (a.score < _minScore) continue;
      final sameCity = code.isEmpty
          ? normalizeCity(a.city) == normalizeCity(l.city)
          : a.cityCode == code;
      if (!sameCity || a.kind == 'municipality') continue;
      return ListingPlace(
        query: l.placeQuery,
        lon: a.lon,
        lat: a.lat,
        label: a.label,
        precision: a.kind == 'housenumber'
            ? PlacePrecision.exacte
            : PlacePrecision.approchee,
      );
    }
    return ListingPlace(query: l.placeQuery);
  }

  /// Situe les annonces dont la position est absente, en échec, ou calculée
  /// depuis un autre point de départ.
  Future<int> locateAll() async {
    var failures = 0;
    for (final l in await listings.getAll()) {
      if (l.placeQuery.isEmpty || l.stage == ListingStage.ecartee) continue;
      if (!await locate(l.id)) failures++;
    }
    return failures;
  }

  Future<Listing> setStage(
    Listing l,
    ListingStage stage, {
    DismissalReason? reason,
  }) async {
    final updated = l.withValues({
      'stage': stage.name,
      'dismissalReason': stage == ListingStage.ecartee ? reason?.name : null,
      'dismissedAt': stage == ListingStage.ecartee
          ? DateTime.now().toIso8601String()
          : null,
    });
    await listings.save(updated);
    return updated;
  }

  /// Réunit [other] dans [keep] : une seule fiche, tous les liens et les prix.
  /// Refusé si chacune a déjà sa piste.
  Future<bool> merge(String keep, String other) async {
    final a = await listings.getById(keep), b = await listings.getById(other);
    if (a == null || b == null) return false;
    if (a.opportunityId != null && b.opportunityId != null) return false;
    await save(mergeListings(a, b));
    await listings.delete(b.id);
    return true;
  }

  /// L'utilisateur dit que ce sont deux biens différents.
  Future<void> markDifferent(String id, String other) => change(
    id,
    (l) => {
      'notSameAs': {...l.notSameAs, other}.toList(),
    },
  );

  /// « À visiter » : crée la piste et son projet à partir de la fiche, sans
  /// ressaisie. Si la piste existe déjà, la renvoie. [notes] : étude et
  /// questions, rangées dans le carnet de la nouvelle piste.
  Future<Opportunity> promote(
    Listing listing, {
    List<ProjectNote> Function(String? buildingId)? notes,
  }) async {
    final l = await listings.getById(listing.id) ?? listing;
    final existing = l.opportunityId == null
        ? null
        : await opportunities.getById(l.opportunityId!);
    if (existing != null) {
      if (l.stage != ListingStage.aVisiter) {
        await setStage(l, ListingStage.aVisiter);
      }
      return existing;
    }
    final o = await projects.createProject(opportunityFrom(l));
    final b = await buildings.getById(o.buildingId!);
    if (b != null && (l.year != null || l.coOwnership != null)) {
      await buildings.save(
        b.copyWith(constructionYear: l.year, coOwnership: l.coOwnership),
      );
    }
    await listings.save(
      l.withValues({
        'stage': ListingStage.aVisiter.name,
        'dismissalReason': null,
        'opportunityId': o.id,
      }),
    );
    for (final n in notes?.call(o.buildingId) ?? const <ProjectNote>[]) {
      await projectNotes.save(n);
    }
    return o;
  }

  static Opportunity opportunityFrom(Listing l) => Opportunity(
    id: const Uuid().v4(),
    title: l.title,
    url: l.url,
    address: l.address,
    postalCode: l.postalCode,
    city: l.city,
    askingPriceCents: l.priceCents,
    surface: l.livingArea,
    lotCount: (l.existingUnits ?? 0) > 0 ? l.existingUnits : null,
    currentRentCents: l.currentRentCents,
    dpe: l.dpe,
    notes: l.notes,
  );
}

final listingStoreProvider = Provider<ListingStore>(
  (ref) => ListingStore(
    listings: ref.watch(listingRepositoryProvider),
    opportunities: ref.watch(opportunityRepositoryProvider),
    buildings: ref.watch(buildingRepositoryProvider),
    projects: ref.watch(projectStoreProvider),
    geo: ref.watch(geoServiceProvider),
    studySettings: ref.watch(studySettingsRepositoryProvider),
    publicRents: ref.watch(publicRentsRepositoryProvider),
    openData: ref.watch(openDataServiceProvider),
    marketSales: ref.watch(marketSalesRepositoryProvider),
    land: ref.watch(landServiceProvider),
    projectNotes: ref.watch(projectNoteRepositoryProvider),
    zone: () => loadZone(
      ref.read(prospectSettingsRepositoryProvider),
      ref.read(travelTableRepositoryProvider),
    ),
  ),
);

/// Réglages et table lus en base (hors interface).
Future<Zone> loadZone(
  Repository<ProspectSettings> settings,
  Repository<TravelTable> tables,
) async {
  final s =
      await settings.getById(ProspectSettings.settingsId) ?? ProspectSettings();
  return Zone(
    s,
    s.hasOrigin
        ? await tables.getById(TravelTable.idOf(s.originLon!, s.originLat!))
        : null,
  );
}

// ---- Réglages --------------------------------------------------------------

String exportSettings(ProspectSettings s, StudySettings study) {
  Map<String, Object?> bare(Map<String, Object?> json) => json
    ..remove('id')
    ..remove('updatedAt');
  return const JsonEncoder.withIndent('  ').convert({
    'format': ProspectSettings.format,
    ...bare(s.toJson()),
    'study': bare(study.toJson()),
  });
}

/// Réglages d'un fichier ; ce qu'il ne contient pas reste inchangé. Lève
/// [FormatException] si le fichier n'est pas le bon.
({ProspectSettings zone, StudySettings study}) importSettings(
  String content,
  ProspectSettings zone,
  StudySettings study,
) {
  final Object? data;
  try {
    data = jsonDecode(content);
  } on FormatException {
    throw const FormatException('Ce fichier n’est pas un JSON lisible.');
  }
  if (data is! Map || data['format'] != ProspectSettings.format) {
    throw const FormatException(
      'Ce fichier ne contient pas de réglages de prospection.',
    );
  }
  final now = {'updatedAt': DateTime.now().toIso8601String()};
  try {
    return (
      zone: ProspectSettings.fromJson({
        ...zone.toJson(),
        ...data.cast<String, Object?>(),
        ...now,
      }),
      study: StudySettings.fromJson({
        ...study.toJson(),
        ...((data['study'] as Map?) ?? const {}).cast<String, Object?>(),
        ...now,
      }),
    );
  } catch (_) {
    throw const FormatException('Ce fichier contient une valeur invalide.');
  }
}

// ---- Calcul des trajets ----------------------------------------------------

class TravelProgress {
  const TravelProgress({
    this.running = false,
    this.done = 0,
    this.total = 0,
    this.message = '',
    this.failed = false,
  });
  final bool running;
  final int done;
  final int total;
  final String message;
  final bool failed;
}

/// Charge les communes et calcule les temps de trajet, une seule fois par
/// point de départ. Continue si on change d'écran ; une interruption reprend
/// là où elle s'était arrêtée.
class TravelNotifier extends Notifier<TravelProgress> {
  static const _batch = 40;
  static const _parallel = 4;

  @override
  TravelProgress build() => const TravelProgress();

  Future<void> compute({bool restart = false}) async {
    if (state.running) return;
    state = const TravelProgress(
      running: true,
      message: 'Chargement des communes…',
    );
    try {
      final failures = await _compute(restart);
      state = TravelProgress(
        done: state.done,
        total: state.total,
        failed: failures > 0,
        message: failures == 0
            ? 'Temps de trajet à jour'
            : 'À refaire : $failures calcul${failures > 1 ? 's' : ''} sans '
                  'réponse. Relancez pour compléter.',
      );
    } on ServiceException catch (e) {
      state = TravelProgress(
        done: state.done,
        total: state.total,
        failed: true,
        message: e.message,
      );
    } catch (e) {
      state = TravelProgress(failed: true, message: 'Calcul interrompu : $e');
    }
  }

  Future<int> _compute(bool restart) async {
    final geo = ref.read(geoServiceProvider);
    final tables = ref.read(travelTableRepositoryProvider);
    final s = await ref
        .read(prospectSettingsRepositoryProvider)
        .getById(ProspectSettings.settingsId);
    if (s == null || !s.hasOrigin) {
      throw const ServiceException('Choisissez d’abord un point de départ.');
    }
    if (s.departments.isEmpty) {
      throw const ServiceException('Indiquez au moins un département.');
    }
    final origin = (s.originLon!, s.originLat!);
    final before = await tables.getById(TravelTable.idOf(origin.$1, origin.$2));
    final known = {
      if (!restart)
        for (final c in before?.communes ?? const <CommuneTravel>[]) c.code: c,
    };
    final found = <GeoCommune>[
      for (final d in s.departments) ...await geo.communesOf(d),
    ];
    final near =
        [
          for (final c in found)
            if (distanceKm(origin, (c.lon, c.lat)) <= s.radiusKm) c,
        ]..sort(
          (a, b) => distanceKm(origin, (
            a.lon,
            a.lat,
          )).compareTo(distanceKm(origin, (b.lon, b.lat))),
        );
    if (near.isEmpty) {
      throw const ServiceException(
        'Aucune commune trouvée : vérifiez les départements et le rayon.',
      );
    }
    final communes = [
      for (final c in near)
        CommuneTravel(
          code: c.code,
          name: c.name,
          lon: c.lon,
          lat: c.lat,
          postalCodes: c.postalCodes,
          minutes: known[c.code]?.minutes,
          km: known[c.code]?.km,
        ),
    ];
    var table = TravelTable(
      originLon: origin.$1,
      originLat: origin.$2,
      communes: communes,
      outlines: restart ? const {} : before?.outlines ?? const {},
    );
    final todo = [
      for (final (i, c) in communes.indexed)
        if (c.minutes == null) i,
    ];
    var failures = 0, streak = 0, done = communes.length - todo.length;
    void progress(String message) => state = TravelProgress(
      running: true,
      done: done,
      total: communes.length,
      message: message,
    );
    progress('Calcul des temps de trajet…');
    for (var k = 0; k < todo.length; k += _parallel) {
      final slice = todo.skip(k).take(_parallel).toList();
      await Future.wait([
        for (final i in slice)
          geo
              .travel(origin, (communes[i].lon, communes[i].lat))
              .then(
                (t) {
                  communes[i] = communes[i].withTravel(t.minutes, t.km);
                  streak = 0;
                },
                onError: (Object _) {
                  failures++;
                  streak++;
                },
              ),
      ]);
      done += slice.length;
      progress('Calcul des temps de trajet…');
      if (streak >= _parallel * 2) {
        await tables.save(table.copyWith(communes: List.of(communes)));
        throw const ServiceException(
          'Le service de l’IGN ne répond pas. Ce qui est calculé est gardé : '
          'relancez plus tard pour compléter.',
        );
      }
      // Sauvegarde régulière : fermer l'onglet ne perd pas tout.
      if ((k ~/ _parallel) % (_batch ~/ _parallel) == 0) {
        await tables.save(table.copyWith(communes: List.of(communes)));
      }
    }
    table = table.copyWith(
      communes: List.of(communes),
      computedAt: DateTime.now(),
    );
    await tables.save(table);

    progress('Contours de la carte…');
    final latest =
        await ref
            .read(prospectSettingsRepositoryProvider)
            .getById(ProspectSettings.settingsId) ??
        s;
    for (final m in {...ProspectSettings.shortcuts, latest.maxMinutes}) {
      if (table.outlines.containsKey(m)) continue;
      try {
        table = table.copyWith(
          outlines: {...table.outlines, m: await geo.outline(origin, m)},
        );
      } on ServiceException {
        failures++;
      }
    }
    await tables.save(table);
    // Les tables des anciens points de départ ne servent plus.
    for (final t in await tables.getAll()) {
      if (t.id != table.id) await tables.delete(t.id);
    }

    final store = ref.read(listingStoreProvider);
    progress('Loyers par commune…');
    try {
      final rents = await ref.read(publicRentsRepositoryProvider).getAll();
      final known = rents.firstOrNull;
      if (restart ||
          known?.year != OpenDataService.rentsYear ||
          communes.any((c) => !known!.communes.containsKey(c.code))) {
        await store.loadAreaRents(s.departments);
      }
    } on ServiceException {
      failures++;
    }

    progress('Adresses des annonces…');
    return failures + await store.locateAll();
  }

  /// Contour manquant pour une position du curseur, à la demande.
  Future<String?> addOutline(int minutes) async {
    final t = ref.read(travelTableProvider);
    if (t == null) return 'Calculez d’abord les temps de trajet.';
    try {
      final points = await ref.read(geoServiceProvider).outline((
        t.originLon,
        t.originLat,
      ), minutes);
      final tables = ref.read(travelTableRepositoryProvider);
      final latest = await tables.getById(t.id) ?? t;
      await tables.save(
        latest.copyWith(outlines: {...latest.outlines, minutes: points}),
      );
      return null;
    } on ServiceException catch (e) {
      return e.message;
    }
  }
}

final travelProgressProvider = NotifierProvider<TravelNotifier, TravelProgress>(
  TravelNotifier.new,
);
