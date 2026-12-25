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
