import '../../../core/format.dart';
import '../models/listing.dart';
import 'comparison.dart';
import 'listing_import.dart';
import 'study.dart';
import 'zone.dart';

/// Nombre de biens comparés à la fois.
const compareLimit = 4;

/// Annonces côte à côte. Une valeur inconnue s'affiche « Inconnu » et n'est
/// jamais la meilleure.
List<CompareRow> compareListings(List<ListingAnalysis> all) {
  CompareRow row(
    String label,
    num? Function(ListingAnalysis) value,
    String Function(num) text, {
    bool? higherIsBetter,
    bool Function(num)? problem,
  }) {
    final values = [for (final a in all) value(a)];
    final known = values.nonNulls.toList();
    final best = higherIsBetter == null || known.length < 2
        ? null
        : known.reduce((a, b) => (a > b) == higherIsBetter ? a : b);
    return CompareRow(
      label,
      [for (final v in values) v == null ? 'Inconnu' : text(v)],
      best: {
        // Tous à égalité : aucun meilleur.
        if (best != null && known.any((v) => v != best))
          for (final (i, v) in values.indexed)
            if (v == best) i,
      },
      problems: {
        for (final (i, v) in values.indexed)
          if (v != null && (problem?.call(v) ?? false)) i,
      },
    );
  }

  CompareRow words(String label, String Function(ListingAnalysis) text) =>
      CompareRow(label, [
        for (final a in all) text(a).isEmpty ? 'Inconnu' : text(a),
      ]);
  String money(num cents) => moneyShort(cents.round());
  String pct(num v) => Pct.ratio(v.toDouble());

  return [
    words('Avis', (a) => a.opinion.verdict.label),
    row(
      'Score',
      // Sur trop peu de critères, une note ne se compare pas.
      (a) => a.completeness < 0.6 ? null : a.score,
      (v) => '${v.round()}',
      higherIsBetter: true,
    ),
    row(
      'Prix affiché',
      (a) => a.listing.priceCents,
      money,
      higherIsBetter: false,
    ),
    row(
      'Prix maximum',
      (a) => a.maxPriceCents,
      (v) => v <= 0 ? 'Aucun' : money(v),
      problem: (v) => v <= 0,
    ),
    row(
      'Négociation nécessaire',
      (a) => a.negotiation,
      (v) => v <= 0 ? 'Aucune' : pct(v),
      higherIsBetter: false,
    ),
    row(
      'Surface habitable',
      (a) => a.listing.livingArea,
      (v) => areaText(v.toDouble()),
      higherIsBetter: true,
    ),
    row(
      'Surface en plus possible',
      (a) => a.extraArea,
      (v) => v == 0 ? 'Aucune connue' : areaText(v.toDouble()),
      higherIsBetter: true,
    ),
    row(
      'Prix au m²',
      (a) => a.listing.pricePerSqmCents,
      money,
      higherIsBetter: false,
    ),
    row(
      'Écart à la médiane',
      (a) => a.marketGap,
      (v) => gapText(v.toDouble()),
      higherIsBetter: false,
    ),
    row(
      'Travaux (meilleur scénario)',
      (a) => a.best?.worksCents,
      money,
      higherIsBetter: false,
    ),
    row(
      'Rendement tel quel',
      (a) => a.hasPrice ? a.asIs?.quick.grossYield : null,
      pct,
      higherIsBetter: true,
    ),
    row(
      'Rendement du meilleur scénario',
      (a) => a.hasPrice ? a.best?.quick.grossYield : null,
      pct,
      higherIsBetter: true,
    ),
    row(
      'Cash-flow du meilleur scénario',
      (a) => a.hasPrice ? a.best?.quick.monthlyCashflowCents : null,
      (v) => '${money(v)}/mois',
      higherIsBetter: true,
      problem: (v) => v < 0,
    ),
    words('Trajet', (a) {
      final t = a.zone.travelOf(a.listing);
      return t == null ? '' : travelLabel(t);
    }),
    words(
      'Zone du PLU',
      (a) => a.urban.zones.map((z) => z.zone.code).join(' ou '),
    ),
    words('DPE', (a) => a.listing.dpe),
    words(
      'État',
      (a) => a.listing.condition == ListingCondition.inconnu
          ? ''
          : a.listing.condition.label,
    ),
  ];
}

/// Refus d'un mois : raisons, de la plus fréquente à la plus rare, et annonces
/// bien notées malgré tout.
typedef MonthlyRefusals = ({
  DateTime month,
  List<({String label, int count})> reasons,
  List<ListingAnalysis> wellRated,
});

List<MonthlyRefusals> refusalsByMonth(
  Iterable<ListingAnalysis> all, {
  required double goodScore,
}) {
  final months = <DateTime, List<ListingAnalysis>>{};
  for (final a in all) {
    final l = a.listing;
    if (l.stage != ListingStage.ecartee) continue;
    final at = l.dismissedAt ?? l.updatedAt;
    (months[DateTime(at.year, at.month)] ??= []).add(a);
  }
  return [
    for (final e in months.entries)
      (
        month: e.key,
        reasons: [
          for (final r in [...DismissalReason.values, null])
            if (e.value.where((a) => a.listing.dismissalReason == r).length
                case final n when n > 0)
              (label: r?.label ?? 'Sans raison', count: n),
        ]..sort((a, b) => b.count.compareTo(a.count)),
        wellRated: [
          for (final a in e.value)
            if (a.opinion.verdict != Verdict.completer &&
                (a.score ?? 0) >= goodScore)
              a,
        ]..sort((a, b) => b.score!.compareTo(a.score!)),
      ),
  ]..sort((a, b) => b.month.compareTo(a.month));
}
