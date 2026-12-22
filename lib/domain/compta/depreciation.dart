/// Jours écoulés du [from] au [to] inclus, en année de 360 jours (mois de 30).
int days360(DateTime from, DateTime to) {
  if (to.isBefore(from)) return 0;
  int day(DateTime d) =>
      d.day >= DateTime(d.year, d.month + 1, 0).day ? 30 : d.day;
  final start = from.day > 30 ? 30 : from.day;
  return (to.year - from.year) * 360 +
      (to.month - from.month) * 30 +
      day(to) -
      start +
      1;
}

/// Amortissement linéaire, au prorata en jours (année de 360 jours).
///
/// Tout part du **cumul** à une date : la dotation d'une période est la
/// différence de deux cumuls. Les arrondis ne s'additionnent donc jamais et la
/// dernière annuité tombe exactement sur la valeur du bien.
class DepreciationPlan {
  const DepreciationPlan({
    required this.valueCents,
    required this.start,
    required this.years,
    this.annualCents,
    this.priorCents = 0,
    this.resumedOn,
  });

  final int valueCents;

  /// Mise en service ; null : pas encore, donc rien à amortir.
  final DateTime? start;

  /// Durée en années ; 0 : ne s'amortit pas (terrain).
  final int years;

  /// Dotation annuelle du plan d'origine, pour un bien repris.
  final int? annualCents;

  /// Amortissements déjà comptés avant [resumedOn] (bien repris).
  final int priorCents;
  final DateTime? resumedOn;

  bool get isDepreciable => start != null && (years > 0 || annualCents != null);

  /// Amortissements cumulés à la fin du jour [day].
  int accumulatedAt(DateTime day) {
    if (!isDepreciable) return 0;
    final resumed = resumedOn;
    var from = start!;
    if (resumed != null) {
      if (day.isBefore(resumed)) return priorCents;
      if (from.isBefore(resumed)) from = resumed;
    }
    final prior = resumed == null ? 0 : priorCents;
    final annual = annualCents;
    // Durée d'origine écoulée : plus rien ne reste, au centime.
    if (annual == null && days360(start!, day) >= years * 360) {
      return valueCents;
    }
    final days = days360(from, day);
    final added = annual != null
        ? (annual * days / 360).round()
        : (valueCents * days / (years * 360)).round();
    final total = prior + added;
    return total > valueCents ? valueCents : total;
  }

  /// Dotation du [from] au [to] inclus.
  int between(DateTime from, DateTime to) =>
      accumulatedAt(to) -
      accumulatedAt(DateTime(from.year, from.month, from.day - 1));

  /// Plan par exercice clos à la fin du mois [endMonth], jusqu'à zéro.
  List<({int year, int chargeCents, int accumulatedCents})> schedule(
    int endMonth, {
    DateTime? until,
  }) {
    if (!isDepreciable) return const [];
    final from = resumedOn != null && resumedOn!.isAfter(start!)
        ? resumedOn!
        : start!;
    var year = from.month > endMonth ? from.year + 1 : from.year;
    var before = resumedOn == null ? 0 : priorCents;
    final out = <({int year, int chargeCents, int accumulatedCents})>[];
    while (before < valueCents && out.length < 100) {
      var end = DateTime(year, endMonth + 1, 0);
      final last = until != null && !until.isAfter(end);
      if (last) end = until;
      final now = accumulatedAt(end);
      out.add((year: year, chargeCents: now - before, accumulatedCents: now));
      before = now;
      year++;
      if (last) break;
    }
    return out;
  }
}

/// Composants proposés à la mise en service, toujours modifiables. Parts en %
/// du bâti (cahier des charges, § 6.2).
typedef ComponentDefault = ({
  String label,
  String account,
  int percent,
  int years,
});

const componentDefaults = <ComponentDefault>[
  (label: 'Gros œuvre', account: '213100', percent: 60, years: 50),
  (
    label: 'Toiture, façade, étanchéité',
    account: '213100',
    percent: 20,
    years: 25,
  ),
  (
    label: 'Installations techniques',
    account: '213500',
    percent: 10,
    years: 20,
  ),
  (label: 'Agencements', account: '213500', percent: 10, years: 15),
];

/// Durées proposées pour les travaux et les meubles (§ 6.2).
int defaultYears(String account) => switch (account) {
  '218400' => 7,
  '213500' => 10,
  '213100' => 25,
  _ => 0,
};
