import '../../../core/format.dart';
import '../models/listing.dart';
import '../models/market_sales.dart';
import '../models/study_settings.dart';

/// Repère de prix tiré des ventes comparables, en centimes par m².
class MarketReference {
  const MarketReference({
    required this.medianCents,
    this.lowCents,
    this.highCents,
    this.count = 0,
    this.from,
    this.to,
    this.widened = const [],
  });
  final int medianCents;

  /// Quart le moins cher, quart le plus cher.
  final int? lowCents;
  final int? highCents;
  final int count;
  final DateTime? from;
  final DateTime? to;

  /// Ce qu'il a fallu élargir pour avoir assez de ventes.
  final List<String> widened;

  Map<String, Object?> toJson() => {
    'medianCents': medianCents,
    'lowCents': lowCents,
    'highCents': highCents,
    'count': count,
    'from': from == null ? null : Dates.isoDate(from!),
    'to': to == null ? null : Dates.isoDate(to!),
    'widened': widened,
  };

  factory MarketReference.fromJson(Map<String, Object?> j) => MarketReference(
    medianCents: (j['medianCents'] as num).toInt(),
    lowCents: (j['lowCents'] as num?)?.toInt(),
    highCents: (j['highCents'] as num?)?.toInt(),
    count: (j['count'] as num?)?.toInt() ?? 0,
    from: Dates.tryParseIso(j['from']),
    to: Dates.tryParseIso(j['to']),
    widened: ((j['widened'] as List?) ?? const []).cast<String>().toList(),
  );
}

/// Regroupe les lignes DVF par vente : le prix total est répété sur chacune.
/// Garde les ventes d'un seul logement ; écarte VEFA, échanges, adjudications,
/// ventes groupées, locaux d'activité et prix symboliques.
List<MarketSale> groupSales(Iterable<Map<String, Object?>> rows) {
  final byMutation = <Object, List<Map<String, Object?>>>{};
  for (final r in rows) {
    final id = r['id_mutation'];
    if (id != null) (byMutation[id] ??= []).add(r);
  }
  final out = <MarketSale>[];
  for (final lines in byMutation.values) {
    if (lines.any((r) => r['nature_mutation'] != 'Vente')) continue;
    final prices = {for (final r in lines) r['valeur_fonciere']};
    final price = prices.first;
    if (prices.length > 1 || price is! num || price < 1000) continue;
    // Un même logement revient une fois par nature de terrain (sol, jardin) :
    // deux lignes de même nature sont donc deux logements.
    final homes = <String, Map<String, int>>{};
    final areas = <String, num>{};
    var other = false;
    for (final r in lines) {
      final type = r['type_local'];
      if (type == null || type == 'Dépendance') continue;
      final area = r['surface_reelle_bati'];
      if (type != 'Maison' && type != 'Appartement' || area is! num) {
        other = true;
        break;
      }
      final key = [
        r['id_parcelle'],
        type,
        area,
        r['nombre_pieces_principales'],
        r['lot1_numero'],
      ].join('|');
      areas[key] = area;
      final ground =
          '${r['code_nature_culture']}|${r['code_nature_culture_speciale']}|'
          '${r['surface_terrain']}';
      final counts = homes[key] ??= {};
      counts[ground] = (counts[ground] ?? 0) + 1;
    }
    if (other || homes.length != 1) continue;
    final home = homes.entries.single;
    if (home.value.values.any((n) => n > 1)) continue;
    final area = areas[home.key]!;
    final date = DateTime.tryParse('${lines.first['date_mutation']}');
    if (area <= 0 || date == null) continue;
    out.add(
      MarketSale(
        date: date,
        house: home.key.contains('|Maison|'),
        area: area.toDouble(),
        priceCents: (price * 100).round(),
      ),
    );
  }
  return out..sort((a, b) => a.date.compareTo(b.date));
}

/// Maison ou appartement, null pour un bien sans vente comparable (immeuble,
/// local, terrain).
bool? comparableHouse(ListingType type) => switch (type) {
  ListingType.maison || ListingType.grange => true,
  ListingType.appartement => false,
  _ => null,
};

/// Ventes comparables à [listing]. Trop peu de ventes : on élargit dans cet
/// ordre, 60 mois, communes à moins de 10 min, toutes les surfaces.
({MarketReference? reference, int count, bool needsNearby}) marketFor(
  Listing listing,
  String cityCode,
  Map<String, MarketSales> table,
  StudySettings settings,
  DateTime now,
) {
  const none = (reference: null, count: 0, needsNearby: false);
  final house = comparableHouse(listing.type), area = listing.livingArea;
  final own = table[cityCode];
  if (house == null || area == null || own == null) return none;
  final months = settings[StudyParam.marketMonths].round();
  final share = settings[StudyParam.marketAreaPct] / 100;
  final minimum = settings[StudyParam.marketMinSales].round();

  List<MarketSale> pick(int months, {bool near = false, bool any = false}) {
    final since = DateTime(now.year, now.month - months, now.day);
    return [
      for (final code in {cityCode, if (near) ...?own.nearby})
        for (final s in table[code]?.sales ?? const <MarketSale>[])
          if (s.house == house &&
              !s.date.isBefore(since) &&
              (any || (s.area - area).abs() <= share * area))
            s,
    ];
  }

  final widened = <String>[];
  var found = pick(months);
  if (found.length < minimum && months < 60) {
    found = pick(60);
    widened.add('ventes sur 60 mois');
  }
  final needsNearby = found.length < minimum && own.nearby == null;
  if (found.length < minimum && (own.nearby?.isNotEmpty ?? false)) {
    found = pick(60, near: true);
    widened.add('communes à moins de 10 min');
  }
  if (found.length < minimum && !needsNearby) {
    found = pick(60, near: true, any: true);
    widened.add('toutes les surfaces');
  }
  if (found.length < minimum) {
    return (reference: null, count: found.length, needsNearby: needsNearby);
  }
  final prices = [for (final s in found) s.perSqmCents]..sort();
  final dates = [for (final s in found) s.date]..sort();
  return (
    reference: MarketReference(
      medianCents: quantile(prices, 0.5).round(),
      lowCents: quantile(prices, 0.25).round(),
      highCents: quantile(prices, 0.75).round(),
      count: found.length,
      from: dates.first,
      to: dates.last,
      widened: widened,
    ),
    count: found.length,
    needsNearby: false,
  );
}

/// Quantile d'une liste triée, par interpolation.
double quantile(List<double> sorted, double q) {
  final at = (sorted.length - 1) * q;
  final low = at.floor();
  return low + 1 < sorted.length
      ? sorted[low] + (sorted[low + 1] - sorted[low]) * (at - low)
      : sorted[low];
}
