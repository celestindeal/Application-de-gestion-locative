import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../modules/prospection/models/public_rents.dart';
import 'public_http.dart';

/// Données publiques de data.gouv.fr, lues ligne par ligne par son API : ni
/// clé, ni fichier entier à télécharger.
class OpenDataService extends PublicApi {
  OpenDataService(super.client, {super.pace, super.timeout, super.retryDelay});

  static const _tables = 'tabular-api.data.gouv.fr';

  /// Carte des loyers. À remplacer chaque année par le nouveau jeu de données
  /// (« Carte des loyers », data.gouv.fr).
  static const rentsYear = 2025;
  static const _rents = {
    PublicRentKind.small: '14a1fe11-b2d1-49b3-9f6b-83d12df9482c',
    PublicRentKind.large: '5e3b28a4-cf56-43a3-ae79-43cceeb27f8c',
    PublicRentKind.house: '129f764d-b613-44e4-952c-5ff50a8c9b73',
  };

  /// Toutes les lignes d'une table qui répondent à [filter].
  Future<List<Map<String, Object?>>> rows(
    String resource,
    Map<String, String> filter, {
    int maxPages = 60,
  }) async {
    const size = 200;
    final out = <Map<String, Object?>>[];
    for (var page = 1; page <= maxPages; page++) {
      final data = await getJson(_tables, '/api/resources/$resource/data/', {
        ...filter,
        'page': '$page',
        'page_size': '$size',
      });
      final total = readJson(() {
        final map = data as Map;
        for (final r in map['data'] as List) {
          out.add((r as Map).cast<String, Object?>());
        }
        return (map['meta'] as Map)['total'] as int;
      });
      if (page * size >= total) return out;
    }
    throw const ServiceException('Trop de lignes : précisez la recherche.');
  }

  static const _salesDataset = 'demandes-de-valeurs-foncieres-geolocalisees';

  /// Fichier unique des cinq dernières années, tel que connu au 25/12/2026.
  static const _knownSales = 'd7933994-2c66-4131-a4da-cf7cd18040a4';
  String? _sales;

  /// Table des ventes : son identifiant peut changer à chaque livraison
  /// (avril et octobre), on le relit donc une fois par session.
  Future<String> _salesTable() async {
    if (_sales case final known?) return known;
    try {
      final data = await getJson(
        'www.data.gouv.fr',
        '/api/1/datasets/$_salesDataset/',
        const {},
      );
      return _sales =
          readJson(() => (data as Map)['resources'] as List)
                  .cast<Map>()
                  .firstWhere(
                    (r) => '${r['title']}'.contains('fichier unique'),
                  )['id']
              as String;
    } on ServiceException {
      return _knownSales;
    } on StateError {
      return _knownSales;
    }
  }

  /// Lignes de ventes d'une commune depuis [since]. Les lignes sans logement
  /// (terrains, dépendances seules) ne sont pas demandées.
  Future<List<Map<String, Object?>>> sales(
    String cityCode,
    DateTime since,
  ) async => rows(await _salesTable(), {
    'code_commune__exact': cityCode,
    'code_type_local__in': '1,2,4',
    'date_mutation__greater': since.toIso8601String().substring(0, 10),
    'columns': _salesColumns,
  });

  static const _salesColumns =
      'id_mutation,date_mutation,nature_mutation,valeur_fonciere,id_parcelle,'
      'type_local,surface_reelle_bati,nombre_pieces_principales,lot1_numero,'
      'code_nature_culture,code_nature_culture_speciale,surface_terrain';

  /// Loyers au m² des communes de [departments], ou de la seule [cityCode].
  Future<Map<String, Map<String, int>>> rents({
    List<String> departments = const [],
    String? cityCode,
  }) async {
    final out = <String, Map<String, int>>{};
    for (final e in _rents.entries) {
      for (final filter in [
        if (cityCode != null) {'INSEE_C__exact': cityCode},
        for (final d in departments) {'DEP__exact': d},
      ]) {
        for (final r in await rows(e.value, filter)) {
          final code = '${r['INSEE_C']}';
          final rent = r['loypredm2'];
          if (rent is num && rent > 0) {
            (out[code] ??= {})[e.key.name] = (rent * 100).round();
          }
        }
      }
    }
    return out;
  }
}

final openDataServiceProvider = Provider<OpenDataService>(
  (ref) => OpenDataService(ref.watch(publicHttpProvider)),
);
