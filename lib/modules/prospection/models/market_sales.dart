import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';

/// Vente d'un seul logement, avec ou sans dépendance.
class MarketSale {
  const MarketSale({
    required this.date,
    required this.house,
    required this.area,
    required this.priceCents,
  });
  final DateTime date;

  /// Maison, sinon appartement.
  final bool house;
  final double area;
  final int priceCents;

  double get perSqmCents => priceCents / area;

  /// Forme courte : une commune peut avoir des centaines de ventes.
  List<Object?> toJson() => [Dates.isoDate(date), house, area, priceCents];

  factory MarketSale.fromJson(List<Object?> j) => MarketSale(
    date: DateTime.parse(j[0]! as String),
    house: j[1]! as bool,
    area: (j[2]! as num).toDouble(),
    priceCents: (j[3]! as num).toInt(),
  );
}

/// Ventes réelles d'une commune sur cinq ans (DVF), déjà regroupées.
class MarketSales implements Entity {
  MarketSales({
    required this.cityCode,
    this.sales = const [],
    this.nearby,
    DateTime? fetchedAt,
  }) : fetchedAt = fetchedAt ?? DateTime.now();

  static const credit =
      'Demandes de valeurs foncières géolocalisées, data.gouv.fr';

  static String idOf(String cityCode) =>
      const Uuid().v5(Namespace.url.value, 'gestion-locative:ventes:$cityCode');

  @override
  String get id => idOf(cityCode);
  final String cityCode;
  final List<MarketSale> sales;

  /// Communes à moins de 10 min, null si elles n'ont pas été cherchées.
  final List<String>? nearby;
  final DateTime fetchedAt;

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'cityCode': cityCode,
    'sales': [for (final s in sales) s.toJson()],
    'nearby': nearby,
    'fetchedAt': fetchedAt.toIso8601String(),
  };

  factory MarketSales.fromJson(Map<String, Object?> j) => MarketSales(
    cityCode: j['cityCode'] as String? ?? '',
    sales: [
      for (final s in (j['sales'] as List?) ?? const [])
        MarketSale.fromJson((s as List).cast<Object?>()),
    ],
    nearby: (j['nearby'] as List?)?.cast<String>().toList(),
    fetchedAt: Dates.tryParseIso(j['fetchedAt']),
  );
}

const marketSalesType = EntityType<MarketSales>(
  store: 'market_sales',
  sync: SyncType('ventes_dvf', '1j'),
  fromJson: MarketSales.fromJson,
  label: 'Ventes par commune',
);
