import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';

/// Une commune et son temps de trajet depuis le point de départ.
class CommuneTravel {
  const CommuneTravel({
    required this.code,
    required this.name,
    required this.lon,
    required this.lat,
    this.postalCodes = const [],
    this.minutes,
    this.km,
  });

  /// Code INSEE.
  final String code;
  final String name;

  /// Position de la mairie.
  final double lon;
  final double lat;
  final List<String> postalCodes;

  /// Temps de l'IGN, sans correction ; null : à calculer.
  final double? minutes;
  final double? km;

  CommuneTravel withTravel(double minutes, double km) => CommuneTravel(
    code: code,
    name: name,
    lon: lon,
    lat: lat,
    postalCodes: postalCodes,
    minutes: minutes,
    km: km,
  );

  Map<String, Object?> toJson() => {
    'code': code,
    'name': name,
    'lon': lon,
    'lat': lat,
    'postalCodes': postalCodes,
    'minutes': minutes,
    'km': km,
  };

  factory CommuneTravel.fromJson(Map<String, Object?> j) => CommuneTravel(
    code: j['code'] as String? ?? '',
    name: j['name'] as String? ?? '',
    lon: (j['lon'] as num?)?.toDouble() ?? 0,
    lat: (j['lat'] as num?)?.toDouble() ?? 0,
    postalCodes: ((j['postalCodes'] as List?) ?? const [])
        .cast<String>()
        .toList(),
    minutes: (j['minutes'] as num?)?.toDouble(),
    km: (j['km'] as num?)?.toDouble(),
  );
}

/// Point d'un contour : longitude, latitude.
typedef GeoPoint = (double lon, double lat);

/// Temps de trajet vers les communes, calculés une fois par point de départ
/// (id fixe) : bouger le curseur ne fait que filtrer cette table. Les contours
/// de la carte y sont gardés par nombre de minutes.
class TravelTable implements Entity {
  TravelTable({
    required this.originLon,
    required this.originLat,
    this.communes = const [],
    this.outlines = const {},
    DateTime? computedAt,
  }) : computedAt = computedAt ?? DateTime.now();

  /// Point de départ arrondi à environ 10 m.
  static String keyOf(double lon, double lat) =>
      '${lon.toStringAsFixed(4)},${lat.toStringAsFixed(4)}';

  static String idOf(double lon, double lat) => const Uuid().v5(
    Namespace.url.value,
    'gestion-locative:trajets:${keyOf(lon, lat)}',
  );

  @override
  String get id => idOf(originLon, originLat);

  String get originKey => keyOf(originLon, originLat);

  final double originLon;
  final double originLat;
  final List<CommuneTravel> communes;

  /// Contours de la zone accessible, par minutes.
  final Map<int, List<GeoPoint>> outlines;
  final DateTime computedAt;

  int get missingCount => communes.where((c) => c.minutes == null).length;
  bool get isComplete => communes.isNotEmpty && missingCount == 0;

  TravelTable copyWith({
    List<CommuneTravel>? communes,
    Map<int, List<GeoPoint>>? outlines,
    DateTime? computedAt,
  }) => TravelTable(
    originLon: originLon,
    originLat: originLat,
    communes: communes ?? this.communes,
    outlines: outlines ?? this.outlines,
    computedAt: computedAt ?? this.computedAt,
  );

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'originLon': originLon,
    'originLat': originLat,
    'communes': [for (final c in communes) c.toJson()],
    'outlines': {
      for (final e in outlines.entries)
        '${e.key}': [
          for (final p in e.value) [p.$1, p.$2],
        ],
    },
    'computedAt': computedAt.toIso8601String(),
  };

  factory TravelTable.fromJson(Map<String, Object?> j) => TravelTable(
    originLon: (j['originLon'] as num?)?.toDouble() ?? 0,
    originLat: (j['originLat'] as num?)?.toDouble() ?? 0,
    communes: [
      for (final c in (j['communes'] as List?) ?? const [])
        CommuneTravel.fromJson((c as Map).cast<String, Object?>()),
    ],
    outlines: {
      for (final e in ((j['outlines'] as Map?) ?? const {}).entries)
        int.parse('${e.key}'): [
          for (final p in e.value as List)
            (((p as List)[0] as num).toDouble(), (p[1] as num).toDouble()),
        ],
    },
    computedAt: Dates.tryParseIso(j['computedAt']),
  );
}

const travelTableType = EntityType<TravelTable>(
  store: 'travel_tables',
  sync: SyncType('trajets', '1e'),
  fromJson: TravelTable.fromJson,
  label: 'Temps de trajet',
);
