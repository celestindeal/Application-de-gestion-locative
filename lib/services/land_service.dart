import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../modules/prospection/models/listing_checks.dart';
import 'public_http.dart';

/// Zonage des plans d'urbanisme (Géoportail de l'urbanisme, servi par l'IGN)
/// et risques (Géorisques). Services publics, sans clé.
class LandService extends PublicApi {
  LandService(super.client, {super.pace, super.timeout, super.retryDelay});

  /// Zones du PLU au point, ou à moins de [radiusM] mètres s'il est
  /// approximatif. Vide : rien n'est publié à cet endroit.
  Future<List<PluZone>> zones(
    (double lon, double lat) at, {
    double radiusM = 0,
  }) async {
    final data = await getJson('data.geopf.fr', '/wfs/ows', {
      'SERVICE': 'WFS',
      'VERSION': '2.0.0',
      'REQUEST': 'GetFeature',
      'TYPENAMES': 'wfs_du:zone_urba',
      'OUTPUTFORMAT': 'application/json',
      'PROPERTYNAME': 'libelle,typezone,libelong,urlfic',
      'COUNT': '200',
      'CQL_FILTER': 'INTERSECTS(the_geom,${_shape(at, radiusM)})',
    });
    return readJson(() {
      final out = <String, PluZone>{};
      for (final f in (data as Map)['features'] as List) {
        final p = (f as Map)['properties'] as Map;
        final z = PluZone(
          code: '${p['libelle'] ?? ''}'.trim(),
          label: '${p['libelong'] ?? ''}'.trim(),
          kind: '${p['typezone'] ?? ''}'.trim(),
          url: '${p['urlfic'] ?? ''}'.trim(),
        );
        // Deux versions d'un même plan coexistent parfois : on garde celle
        // qui donne son règlement.
        final known = out[z.code];
        if (z.code.isNotEmpty && (known == null || known.url.isEmpty)) {
          out[z.code] = z;
        }
      }
      return out.values.toList()..sort((a, b) => a.code.compareTo(b.code));
    });
  }

  /// Le service attend la latitude avant la longitude.
  static String _shape((double lon, double lat) at, double radiusM) {
    String point(double lon, double lat) =>
        '${lat.toStringAsFixed(6)} ${lon.toStringAsFixed(6)}';
    if (radiusM <= 0) return 'POINT(${point(at.$1, at.$2)})';
    final dLat = radiusM / 111320;
    final dLon = dLat / math.cos(at.$2 * math.pi / 180);
    final ring = [
      for (var i = 0; i <= 12; i++)
        point(
          at.$1 + dLon * math.cos(i % 12 * math.pi / 6),
          at.$2 + dLat * math.sin(i % 12 * math.pi / 6),
        ),
    ];
    return 'POLYGON((${ring.join(',')}))';
  }

  /// Risques présents au point, sinon dans la commune.
  Future<({List<PlaceRisk> risks, String url})> risks({
    (double lon, double lat)? at,
    String cityCode = '',
  }) async {
    final data = await getJson(
      'georisques.gouv.fr',
      '/api/v1/resultats_rapport_risque',
      at == null ? {'code_insee': cityCode} : {'latlon': '${at.$1},${at.$2}'},
    );
    return readJson(() {
      final map = data as Map;
      return (
        url: '${map['url'] ?? ''}',
        risks: [
          for (final group in ['risquesNaturels', 'risquesTechnologiques'])
            for (final e in (map[group] as Map).entries)
              if (e.value case final Map r when r['present'] == true)
                PlaceRisk(
                  key: '${e.key}',
                  label: '${r['libelle'] ?? e.key}',
                  status:
                      '${(at == null ? null : r['libelleStatutAdresse']) ?? r['libelleStatutCommune'] ?? ''}',
                ),
        ],
      );
    });
  }
}

final landServiceProvider = Provider<LandService>(
  (ref) => LandService(ref.watch(publicHttpProvider)),
);
