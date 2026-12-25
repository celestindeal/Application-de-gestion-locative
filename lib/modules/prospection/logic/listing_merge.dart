import '../../../core/format.dart';
import '../models/listing.dart';
import 'listing_catalog.dart';
import 'listing_import.dart';
import 'listing_text.dart';
import 'zone.dart';

/// Même annonce sur le même site : même lien, ou même référence.
bool sameSource(Listing a, Listing b) => a.sources.any(
  (x) => b.sources.any(
    (y) =>
        (x.url.isNotEmpty && sameLink(x.url, y.url)) ||
        (x.reference.isNotEmpty &&
            x.site.isNotEmpty &&
            x.site == y.site &&
            x.reference == y.reference),
  ),
);

/// Peut-être le même bien vu sur deux sites : même commune, même type, surface
/// à 3 % près, prix à 5 % près, terrain identique s'il est connu. Si un site ne
/// dit pas le type, il faut exactement le même prix. Sans surface ni prix, on
/// ne suppose rien.
bool maybeSame(Listing a, Listing b) {
  if (a.id == b.id ||
      a.notSameAs.contains(b.id) ||
      b.notSameAs.contains(a.id)) {
    return false;
  }
  if (sameSource(a, b)) return true;
  final sameCity = a.inseeCode.isNotEmpty && b.inseeCode.isNotEmpty
      ? a.inseeCode == b.inseeCode
      : a.city.isNotEmpty && normalizeCity(a.city) == normalizeCity(b.city);
  bool close(num? x, num? y, double share) =>
      x != null && y != null && (x - y).abs() <= share * (x > y ? x : y);
  return sameCity &&
      (a.type == ListingType.inconnu || b.type == ListingType.inconnu
          ? a.priceCents == b.priceCents
          : a.type == b.type) &&
      close(a.livingArea, b.livingArea, 0.03) &&
      close(a.priceCents, b.priceCents, 0.05) &&
      (a.landArea == null || b.landArea == null || a.landArea == b.landArea);
}

/// Réunit deux fiches du même bien. [keep] l'emporte ; [other] complète ce qui
/// manque, avec ses liens, ses prix et son ancienneté.
Listing mergeListings(Listing keep, Listing other) {
  final a = keep.toJson(), b = other.toJson();
  final origins = {...a['origins']! as Map<String, Object?>};
  final merged = {...a};
  for (final key in listingFieldLabels.keys) {
    if (findingKeys.containsKey(key) || key == 'toCheck') continue;
    if (key != 'priceCents' &&
        keep.valueOf(key) == null &&
        other.valueOf(key) != null) {
      merged[key] = b[key];
      final origin = (b['origins']! as Map)[key];
      if (origin != null) origins[key] = origin;
    }
  }
  for (final key in findingKeys.keys) {
    final known = {for (final x in a[key]! as List) (x as Map)['type']};
    merged[key] = [
      ...a[key]! as List,
      for (final x in b[key]! as List)
        if (!known.contains((x as Map)['type'])) x,
    ];
  }
  final prices = [...keep.prices, ...other.prices]
    ..sort((x, y) => x.date.compareTo(y.date));
  return Listing.fromJson({
    ...merged,
    'origins': origins,
    'sources': [
      ...a['sources']! as List,
      for (final s in other.sources)
        if (!keep.sources.any(
          (k) => s.url.isNotEmpty && sameLink(k.url, s.url),
        ))
          s.toJson(),
    ],
    'prices': [
      for (final (i, p) in prices.indexed)
        if (i == 0 || prices[i - 1].priceCents != p.priceCents) p.toJson(),
    ],
    'toCheck': {...keep.toCheck, ...other.toCheck}.toList(),
    'notes': {keep.notes, other.notes}.where((n) => n.isNotEmpty).join('\n\n'),
    'opportunityId': keep.opportunityId ?? other.opportunityId,
    'stage':
        (keep.opportunityId == null && other.opportunityId != null
                ? other
                : keep)
            .stage
            .name,
    'createdAt': (keep.createdAt.isBefore(other.createdAt) ? keep : other)
        .createdAt
        .toIso8601String(),
    'updatedAt': DateTime.now().toIso8601String(),
  });
}

/// « −18 % en 4 mois, 3 baisses » ; null si le prix n'a jamais bougé.
String? priceTrend(List<PricePoint> prices) {
  if (prices.length < 2) return null;
  final first = prices.first, last = prices.last;
  final ratio = last.priceCents / first.priceCents - 1;
  var cuts = 0;
  for (var i = 1; i < prices.length; i++) {
    if (prices[i].priceCents < prices[i - 1].priceCents) cuts++;
  }
  final days = last.date.difference(first.date).inDays;
  final months = (days / 30.4).round();
  final time = months >= 1 ? '$months mois' : '$days j';
  final sign = ratio < 0 ? '−' : '+';
  return [
    '$sign${Pct.ratio(ratio.abs(), digits: 0)} en $time',
    if (cuts > 0) '$cuts baisse${cuts > 1 ? 's' : ''}',
  ].join(', ');
}
