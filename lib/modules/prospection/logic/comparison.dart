import '../../../core/format.dart';
import '../../../domain/finance/analysis.dart';
import '../../../domain/finance/rentability.dart';
import '../models/opportunity.dart';
import '../models/simulation.dart';
import '../models/visit_sheet.dart';

/// Ce qu'on compare : une piste avec son scénario retenu, ou un scénario seul.
class Candidate {
  const Candidate({
    required this.id,
    required this.title,
    this.opportunity,
    this.simulation,
    this.surface,
    this.lotCount,
    this.sheet,
  });

  /// Immeuble (pistes) ou simulation (scénarios).
  final String id;
  final String title;
  final Opportunity? opportunity;
  final Simulation? simulation;

  /// Surface et nombre de lots, de l'annonce ou des lots saisis.
  final double? surface;
  final int? lotCount;
  final VisitSheet? sheet;
}

/// Une ligne du comparatif : une valeur par candidat.
class CompareRow {
  const CompareRow(
    this.label,
    this.values, {
    this.best = const {},
    this.problems = const {},
  });
  final String label;
  final List<String> values;

  /// Colonnes à mettre en avant, et celles qui signalent un problème.
  final Set<int> best;
  final Set<int> problems;
}

/// Critère de classement des pistes.
enum CompareSort {
  cashflow('Cash-flow'),
  netYield('Rendement net'),
  irr('TRI'),
  price('Prix au m²'),
  rating('Appréciation');

  const CompareSort(this.label);
  final String label;

  num? _value(Candidate c, RentabilityResult? r) => switch (this) {
    cashflow => r?.monthlyCashflowAfterTax,
    netYield => r?.netYield,
    irr => r?.irr,
    // Le moins cher d'abord.
    price => _pricePerSqm(c) == null ? null : -_pricePerSqm(c)!,
    rating => (c.opportunity?.rating ?? 0) == 0 ? null : c.opportunity!.rating,
  };
}

int? _price(Candidate c) =>
    c.opportunity?.offerPriceCents ?? c.opportunity?.askingPriceCents;

double? _pricePerSqm(Candidate c) =>
    _price(c) == null || (c.surface ?? 0) <= 0 ? null : _price(c)! / c.surface!;

/// Candidats du meilleur au moins bon ; ceux dont la valeur manque à la fin.
List<Candidate> sortCandidates(List<Candidate> list, CompareSort by) {
  final keyed = [
    for (final c in list) (c: c, v: by._value(c, c.simulation?.result)),
  ];
  keyed.sort((a, b) {
    if (a.v == null || b.v == null) {
      return a.v == b.v ? 0 : (a.v == null ? 1 : -1);
    }
    return b.v!.compareTo(a.v!);
  });
  return [for (final k in keyed) k.c];
}

/// Lignes chiffrées d'une simulation, communes aux pistes et aux scénarios.
List<CompareRow> _simulationRows(List<Simulation?> sims) {
  final results = [for (final s in sims) s?.result];
  CompareRow row(
    String label,
    num? Function(RentabilityResult r) value,
    String Function(RentabilityResult r) text, {
    bool? higher,
    bool Function(RentabilityResult r)? problem,
  }) => CompareRow(
    label,
    [for (final r in results) r == null ? '—' : text(r)],
    best: higher == null
        ? const {}
        : bestIndexes([
            for (final r in results) r == null ? null : value(r),
          ], higher: higher),
    problems: {
      for (final (k, r) in results.indexed)
        if (r != null && (problem?.call(r) ?? false)) k,
    },
  );
  return [
    row('Prix étudié', (r) => null, (r) => moneyShort(r.inputs.priceCents)),
    row('Travaux', (r) => null, (r) => moneyShort(r.inputs.worksCents)),
    row(
      'Chantier',
      (r) => null,
      (r) => r.inputs.hasConstruction
          ? '${r.inputs.constructionMonths} mois, différé '
                '${r.inputs.loanDeferral.label.toLowerCase()}'
          : 'Aucun',
    ),
    row(
      'Coût total',
      (r) => r.inputs.totalCostCents,
      (r) => moneyShort(r.inputs.totalCostCents),
      higher: false,
    ),
    row(
      'Loyers par mois',
      (r) => r.inputs.monthlyRentCents,
      (r) => moneyShort(r.inputs.monthlyRentCents),
      higher: true,
    ),
    row(
      'Rendement brut',
      (r) => r.grossYield,
      (r) => Pct.ratio(r.grossYield),
      higher: true,
    ),
    row(
      'Rendement net',
      (r) => r.netYield,
      (r) => Pct.ratio(r.netYield),
      higher: true,
    ),
    row(
      'Cash-flow par mois',
      (r) => r.monthlyCashflowAfterTax,
      (r) => moneyShort(r.monthlyCashflowAfterTax),
      higher: true,
      problem: (r) => r.monthlyCashflowAfterTax < 0,
    ),
    row('TRI', (r) => r.irr, (r) => Pct.ratio(r.irr), higher: true),
    row(
      'Enrichissement',
      (r) => r.netGainCents,
      (r) => moneyShort(r.netGainCents),
      higher: true,
    ),
    row(
      'Revente',
      (r) => null,
      (r) =>
          '${moneyShort(r.resaleCents)}, année ${r.saleYear}'
          '${r.inputs.hasConstruction ? ' de location '
                    '(${durationText(r.monthsToSale)} après l’achat)' : ''}',
    ),
    row('Apport', (r) => null, (r) => moneyShort(r.inputs.downPaymentCents)),
    row(
      'Prêt',
      (r) => null,
      (r) =>
          '${r.inputs.loanYears} ans à ${Pct.toInput(r.inputs.loanRatePct)} %',
    ),
    row(
      'Capital à rembourser',
      (r) => null,
      (r) => moneyShort(r.inputs.repaidCapitalCents),
    ),
    row(
      'Mensualité',
      (r) => null,
      (r) => moneyShort(r.inputs.loan.monthlyTotalCents),
    ),
    row('Régime', (r) => null, (r) => r.inputs.regime.label),
  ];
}

/// Comparatif de pistes : l'annonce, la rentabilité, la visite.
List<CompareRow> compareProjects(List<Candidate> list) {
  CompareRow text(String label, String Function(Candidate c) value) =>
      CompareRow(label, [for (final c in list) value(c)]);
  return [
    text('Étape', (c) => c.opportunity?.status.label ?? '—'),
    text('Ville', (c) {
      final city = c.opportunity?.city ?? '';
      return city.isEmpty ? '—' : city;
    }),
    text(
      'Prix affiché',
      (c) => switch (c.opportunity?.askingPriceCents) {
        final p? => moneyShort(p),
        null => '—',
      },
    ),
    text(
      'Surface',
      (c) => c.surface == null ? '—' : '${c.surface!.round()} m²',
    ),
    text('Lots', (c) => '${c.lotCount ?? '—'}'),
    CompareRow(
      'Prix au m²',
      [
        for (final c in list)
          _pricePerSqm(c) == null ? '—' : moneyShort(_pricePerSqm(c)!.round()),
      ],
      best: bestIndexes([for (final c in list) _pricePerSqm(c)], higher: false),
    ),
    text('DPE', (c) {
      final dpe = c.opportunity?.dpe ?? '';
      return dpe.isEmpty ? '—' : dpe;
    }),
    ..._simulationRows([for (final c in list) c.simulation]),
    CompareRow('Visite : à reprendre', [
      for (final c in list)
        (c.sheet?.checkedCount ?? 0) == 0
            ? 'Pas de grille'
            : '${c.sheet!.count(CheckState.aReprendre)} '
                  'sur ${c.sheet!.checkedCount} vus',
    ]),
    CompareRow(
      'Appréciation',
      [
        for (final c in list)
          (c.opportunity?.rating ?? 0) == 0
              ? '—'
              : '${c.opportunity!.rating} sur 5',
      ],
      best: bestIndexes([
        for (final c in list)
          (c.opportunity?.rating ?? 0) == 0 ? null : c.opportunity!.rating,
      ]),
    ),
  ];
}

/// Comparatif des scénarios d'un même projet.
List<CompareRow> compareScenarios(List<Simulation> sims) =>
    _simulationRows(sims);
