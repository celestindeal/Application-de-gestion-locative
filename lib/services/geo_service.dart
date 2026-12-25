import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'public_http.dart';

/// Une commune et la position de sa mairie.
typedef GeoCommune = ({
  String code,
  String name,
  double lon,
  double lat,
  List<String> postalCodes,
});

/// Une adresse reconnue. [kind] : `housenumber`, `street`, `locality` ou
/// `municipality`.
typedef GeoAddress = ({
  String label,
  String kind,
  double score,
  double lon,
  double lat,
  String cityCode,
  String city,
  String postalCode,
});

typedef GeoTravel = ({double minutes, double km});

/// Communes (API Géo), adresses, temps de trajet et contours (IGN). Services
/// publics gratuits, sans clé.
class GeoService extends PublicApi {
  GeoService(super.client, {super.pace, super.timeout, super.retryDelay});

  Future<List<GeoCommune>> communesOf(String department) async {
    final data = await getJson(
      'geo.api.gouv.fr',
      '/departements/$department/communes',
      {'fields': 'nom,code,mairie,centre,codesPostaux', 'format': 'json'},
    );
    return readJson(
      () => [
        for (final c in data as List)
          if (((c['mairie'] ?? c['centre']) as Map?)?['coordinates']
              case final List p)
            (
              code: c['code'] as String,
              name: c['nom'] as String,
              lon: (p[0] as num).toDouble(),
              lat: (p[1] as num).toDouble(),
              postalCodes: ((c['codesPostaux'] as List?) ?? const [])
                  .cast<String>()
                  .toList(),
            ),
      ],
    );
  }

  Future<GeoTravel> travel(
    (double lon, double lat) from,
    (double lon, double lat) to,
  ) async {
    final data = await getJson('data.geopf.fr', '/navigation/itineraire', {
      'resource': 'bdtopo-valhalla',
      'start': '${from.$1},${from.$2}',
      'end': '${to.$1},${to.$2}',
      'profile': 'car',
      'optimization': 'fastest',
      'getSteps': 'false',
      'timeUnit': 'minute',
      'distanceUnit': 'kilometer',
    });
    return readJson(
      () => (
        minutes: ((data as Map)['duration'] as num).toDouble(),
        km: (data['distance'] as num).toDouble(),
      ),
    );
  }

  /// Contour de la zone accessible en [minutes], allégé (points à plus de
  /// 100 m environ les uns des autres).
  Future<List<(double, double)>> outline(
    (double lon, double lat) from,
    int minutes,
  ) async {
    final data = await getJson('data.geopf.fr', '/navigation/isochrone', {
      'point': '${from.$1},${from.$2}',
      'resource': 'bdtopo-valhalla',
      'costType': 'time',
      'costValue': '$minutes',
      'timeUnit': 'minute',
      'profile': 'car',
      'direction': 'departure',
      'geometryFormat': 'geojson',
      'crs': 'EPSG:4326',
    });
    return readJson(() {
      final geometry = (data as Map)['geometry'] as Map;
      final coordinates = geometry['coordinates'] as List;
      // Plusieurs morceaux : le plus détaillé est la zone principale.
      final rings = geometry['type'] == 'MultiPolygon'
          ? [for (final p in coordinates) (p as List).first as List]
          : [coordinates.first as List];
      final ring = rings.reduce((a, b) => a.length >= b.length ? a : b);
      final out = <(double, double)>[];
      for (final p in ring) {
        final lon = ((p as List)[0] as num).toDouble();
        final lat = (p[1] as num).toDouble();
        if (out.isEmpty ||
            distanceKm((lon, lat), out.last) > 0.1 ||
            identical(p, ring.last)) {
          out.add((_round(lon), _round(lat)));
        }
      }
      return out;
    });
  }

  static double _round(double v) => (v * 100000).round() / 100000;

  Future<List<GeoAddress>> searchAddress(String query, {int limit = 5}) async {
    final data = await getJson('data.geopf.fr', '/geocodage/search', {
      'q': query,
      'limit': '$limit',
      'index': 'address',
    });
    return readJson(
      () => [
        for (final f in (data as Map)['features'] as List)
          (
            label: f['properties']['label'] as String? ?? '',
            kind: f['properties']['type'] as String? ?? '',
            score: (f['properties']['score'] as num?)?.toDouble() ?? 0,
            lon: (f['geometry']['coordinates'][0] as num).toDouble(),
            lat: (f['geometry']['coordinates'][1] as num).toDouble(),
            cityCode: f['properties']['citycode'] as String? ?? '',
            city: f['properties']['city'] as String? ?? '',
            postalCode: f['properties']['postcode'] as String? ?? '',
          ),
      ],
    );
  }
}

/// Distance à vol d'oiseau.
double distanceKm((double lon, double lat) a, (double lon, double lat) b) {
  double rad(double d) => d * math.pi / 180;
  final h =
      math.pow(math.sin(rad(b.$2 - a.$2) / 2), 2) +
      math.cos(rad(a.$2)) *
          math.cos(rad(b.$2)) *
          math.pow(math.sin(rad(b.$1 - a.$1) / 2), 2);
  return 2 * 6371 * math.asin(math.sqrt(h));
}

final geoServiceProvider = Provider<GeoService>(
  (ref) => GeoService(ref.watch(publicHttpProvider)),
);
