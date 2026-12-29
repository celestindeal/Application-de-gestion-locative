import 'dart:math' as math;

import 'loan_math.dart';

/// Régime fiscal de l'investissement (simplifié).
enum TaxRegime {
  microFoncier('Micro-foncier (nu)'),
  reelFoncier('Réel foncier (nu)'),
  lmnpMicro('LMNP micro-BIC (meublé)'),
  lmnpReel('LMNP réel (meublé)'),
  sciIs('SCI à l\'IS');

  const TaxRegime(this.label);
  final String label;

  static TaxRegime fromName(Object? name) => TaxRegime.values.firstWhere(
    (t) => t.name == name,
    orElse: () => TaxRegime.reelFoncier,
  );

  /// Les amortissements ne s'appliquent qu'en LMNP réel et à l'IS.
  bool get amortizes => this == lmnpReel || this == sciIs;
}

/// Différé du prêt pendant le chantier : ce que deviennent les intérêts.
enum LoanDeferral {
  /// Ajoutés au capital à rembourser.
  total('Total'),

  /// Payés chaque mois ; le capital ne change pas.
  partial('Partiel');

  const LoanDeferral(this.label);
  final String label;

  static LoanDeferral fromName(Object? name) => LoanDeferral.values.firstWhere(
    (d) => d.name == name,
    orElse: () => LoanDeferral.total,
  );
}

/// Hypothèses d'une simulation. Montants en centimes, taux en %.
/// Sérialisées en JSON dans la simulation enregistrée : ajouter des champs
/// avec valeur par défaut, ne jamais en renommer.
class RentabilityInputs {
  const RentabilityInputs({
    this.priceCents = 0,
    this.notaryFeesCents,
    this.agencyFeesCents = 0,
    this.worksCents = 0,
    this.furnitureCents = 0,
    this.bankFeesCents = 0,
    this.downPaymentCents = 0,
    this.loanRatePct = 3.5,
    this.loanYears = 20,
    this.loanInsurancePct = 0.3,
    this.monthlyRentCents = 0,
    this.vacancyPct = 4,
    this.propertyTaxCents = 0,
    this.insuranceCents = 0,
    this.coproChargesCents = 0,
    this.managementPct = 0,
    this.maintenanceCents = 0,
    this.otherChargesCents = 0,
    this.regime = TaxRegime.reelFoncier,
    this.marginalTaxPct = 30,
    this.rentIndexPct = 1.5,
    this.chargesIndexPct = 2,
    this.appreciationPct = 1,
    this.holdYears = 20,
    this.landSharePct = 15,
    this.resalePriceCents,
    this.resaleAtFirstTax = false,
    this.constructionMonths = 0,
    this.constructionMonthlyCents = 0,
    this.loanDeferral = LoanDeferral.total,
    this.drawnSharePct = 75,
    this.maxLoanCents,
    this.resaleFeesPct = 0,
    this.prepaymentPenaltyPct = 0,
    this.landSaleNetCents,
  });

  final int priceCents;

  /// Frais de notaire ; null = estimation à 8 % du prix (ancien).
  final int? notaryFeesCents;
  final int agencyFeesCents;
  final int worksCents;
  final int furnitureCents;

  /// Frais de dossier, de garantie, de courtier.
  final int bankFeesCents;

  /// Apport personnel ; le reste du coût total est emprunté.
  final int downPaymentCents;
  final double loanRatePct;
  final int loanYears;
  final double loanInsurancePct;

  /// Loyers encaissés par mois, tous lots confondus ; les dépenses du
  /// propriétaire sont dans les charges annuelles.
  final int monthlyRentCents;

  /// Vacance locative et impayés, en % des loyers.
  final double vacancyPct;

  // Charges annuelles non récupérables.
  final int propertyTaxCents;
  final int insuranceCents;
  final int coproChargesCents;

  /// Frais de gestion, en % des loyers encaissés.
  final double managementPct;
  final int maintenanceCents;
  final int otherChargesCents;

  final TaxRegime regime;

  /// Tranche marginale d'imposition (régimes à l'IR).
  final double marginalTaxPct;

  /// Revalorisation annuelle des loyers et des charges.
  final double rentIndexPct;
  final double chargesIndexPct;

  /// Revalorisation annuelle du bien, si [resalePriceCents] n'est pas donné.
  final double appreciationPct;

  /// Durée de détention pour la projection et le TRI.
  final int holdYears;

  /// Part du terrain (non amortissable), en % du prix.
  final double landSharePct;

  /// Prix de revente choisi ; null = prix d'achat revalorisé chaque année.
  final int? resalePriceCents;

  /// Revente à la fin de la première année où la société paie de l'impôt
  /// (SCI à l'IS seulement), au lieu de [holdYears].
  final bool resaleAtFirstTax;

  /// Durée du chantier, sans loyer, avant la première année de location.
  /// À 0, les autres hypothèses du chantier sont sans effet.
  final int constructionMonths;

  /// Frais fixes par mois de chantier (taxe foncière, assurance, eau,
  /// électricité), compris dans le coût total.
  final int constructionMonthlyCents;

  /// Différé du prêt, aussi long que le chantier.
  final LoanDeferral loanDeferral;

  /// Part du prêt débloquée en moyenne pendant le chantier, en %.
  final double drawnSharePct;

  /// Prêt maximum accordé par la banque ; null = pas de limite.
  final int? maxLoanCents;

  /// Frais de vente à la charge du vendeur, en % du prix de revente.
  final double resaleFeesPct;

  /// Indemnités de remboursement anticipé, en % du capital restant dû.
  final double prepaymentPenaltyPct;

  /// Revente du terrain à la fin du chantier, net après frais, TVA et impôt ;
  /// null = non envisagée. N'entre dans aucun résultat : seule `LandSale`
  /// (analysis.dart) la lit.
  final int? landSaleNetCents;

  bool get hasConstruction => constructionMonths > 0;

  bool get sellsAtFirstTax => resaleAtFirstTax && regime == TaxRegime.sciIs;

  /// Prélèvements sociaux des revenus fonciers (location nue).
  static const socialTaxPct = 17.2;

  /// Prélèvements sociaux de la location meublée, revenus 2025 et suivants
  /// (même taux que `FiscalRules.socialRate`).
  static const furnishedSocialTaxPct = 18.6;

  int get effectiveNotaryFeesCents =>
      notaryFeesCents ?? (priceCents * 0.08).round();

  /// Frais fixes de tout le chantier.
  int get constructionFeesCents =>
      constructionMonths * constructionMonthlyCents;

  /// Coût total de l'opération (prix + frais + travaux + mobilier +
  /// frais fixes du chantier).
  int get totalCostCents =>
      priceCents +
      effectiveNotaryFeesCents +
      agencyFeesCents +
      worksCents +
      furnitureCents +
      bankFeesCents +
      constructionFeesCents;

  /// Emprunt initial, versé par la banque.
  int get loanCents => math.max(0, totalCostCents - downPaymentCents);

  /// Ce qui manque si l'emprunt dépasse le prêt maximum, sinon 0.
  int get loanShortfallCents =>
      maxLoanCents == null ? 0 : math.max(0, loanCents - maxLoanCents!);

  /// Intérêts du chantier. Estimation simple : part débloquée moyenne, sans
  /// intérêts sur les intérêts.
  int get constructionInterestCents =>
      (loanCents *
              drawnSharePct /
              100 *
              loanRatePct /
              100 /
              12 *
              constructionMonths)
          .round();

  /// Intérêts du chantier ajoutés au capital (différé total).
  int get capitalizedInterestCents =>
      loanDeferral == LoanDeferral.total ? constructionInterestCents : 0;

  /// Capital à rembourser à partir de la première année de location.
  int get repaidCapitalCents => loanCents + capitalizedInterestCents;

  /// Assurance du prêt payée pendant le chantier.
  int get constructionInsuranceCents =>
      constructionMonths * loan.monthlyInsuranceCents;

  /// À payer de sa poche pendant le chantier : assurance, et intérêts si le
  /// différé est partiel. Les frais fixes sont dans le coût total.
  int get constructionPaymentsCents =>
      constructionInsuranceCents +
      constructionInterestCents -
      capitalizedInterestCents;

  /// Coût du crédit, intérêts et assurance du chantier compris.
  int get creditCostCents =>
      loan.totalCostCents +
      constructionInterestCents +
      constructionInsuranceCents;

  /// Remboursement du prêt, une fois le chantier fini.
  LoanMath get loan => LoanMath(
    principalCents: repaidCapitalCents,
    insuredCents: loanCents,
    annualRatePct: loanRatePct,
    years: loanYears,
    insuranceRatePct: loanInsurancePct,
  );

  RentabilityInputs copyWith({
    int? priceCents,
    int? notaryFeesCents,
    bool clearNotaryFees = false,
    int? agencyFeesCents,
    int? worksCents,
    int? furnitureCents,
    int? bankFeesCents,
    int? downPaymentCents,
    double? loanRatePct,
    int? loanYears,
    double? loanInsurancePct,
    int? monthlyRentCents,
    double? vacancyPct,
    int? propertyTaxCents,
    int? insuranceCents,
    int? coproChargesCents,
    double? managementPct,
    int? maintenanceCents,
    int? otherChargesCents,
    TaxRegime? regime,
    double? marginalTaxPct,
    double? rentIndexPct,
    double? chargesIndexPct,
    double? appreciationPct,
    int? holdYears,
    double? landSharePct,
    int? resalePriceCents,
    bool? resaleAtFirstTax,
    int? constructionMonths,
    int? constructionMonthlyCents,
    LoanDeferral? loanDeferral,
    double? drawnSharePct,
    int? maxLoanCents,
    double? resaleFeesPct,
    double? prepaymentPenaltyPct,
    int? landSaleNetCents,
  }) => RentabilityInputs(
    priceCents: priceCents ?? this.priceCents,
    notaryFeesCents: clearNotaryFees
        ? null
        : (notaryFeesCents ?? this.notaryFeesCents),
    agencyFeesCents: agencyFeesCents ?? this.agencyFeesCents,
    worksCents: worksCents ?? this.worksCents,
    furnitureCents: furnitureCents ?? this.furnitureCents,
    bankFeesCents: bankFeesCents ?? this.bankFeesCents,
    downPaymentCents: downPaymentCents ?? this.downPaymentCents,
    loanRatePct: loanRatePct ?? this.loanRatePct,
    loanYears: loanYears ?? this.loanYears,
    loanInsurancePct: loanInsurancePct ?? this.loanInsurancePct,
    monthlyRentCents: monthlyRentCents ?? this.monthlyRentCents,
    vacancyPct: vacancyPct ?? this.vacancyPct,
    propertyTaxCents: propertyTaxCents ?? this.propertyTaxCents,
    insuranceCents: insuranceCents ?? this.insuranceCents,
    coproChargesCents: coproChargesCents ?? this.coproChargesCents,
    managementPct: managementPct ?? this.managementPct,
    maintenanceCents: maintenanceCents ?? this.maintenanceCents,
    otherChargesCents: otherChargesCents ?? this.otherChargesCents,
    regime: regime ?? this.regime,
    marginalTaxPct: marginalTaxPct ?? this.marginalTaxPct,
    rentIndexPct: rentIndexPct ?? this.rentIndexPct,
    chargesIndexPct: chargesIndexPct ?? this.chargesIndexPct,
    appreciationPct: appreciationPct ?? this.appreciationPct,
    holdYears: holdYears ?? this.holdYears,
    landSharePct: landSharePct ?? this.landSharePct,
    resalePriceCents: resalePriceCents ?? this.resalePriceCents,
    resaleAtFirstTax: resaleAtFirstTax ?? this.resaleAtFirstTax,
    constructionMonths: constructionMonths ?? this.constructionMonths,
    constructionMonthlyCents:
        constructionMonthlyCents ?? this.constructionMonthlyCents,
    loanDeferral: loanDeferral ?? this.loanDeferral,
    drawnSharePct: drawnSharePct ?? this.drawnSharePct,
    maxLoanCents: maxLoanCents ?? this.maxLoanCents,
    resaleFeesPct: resaleFeesPct ?? this.resaleFeesPct,
    prepaymentPenaltyPct: prepaymentPenaltyPct ?? this.prepaymentPenaltyPct,
    landSaleNetCents: landSaleNetCents ?? this.landSaleNetCents,
  );

  Map<String, Object?> toJson() => {
    'priceCents': priceCents,
    'notaryFeesCents': notaryFeesCents,
    'agencyFeesCents': agencyFeesCents,
    'worksCents': worksCents,
    'furnitureCents': furnitureCents,
    'bankFeesCents': bankFeesCents,
    'downPaymentCents': downPaymentCents,
    'loanRatePct': loanRatePct,
    'loanYears': loanYears,
    'loanInsurancePct': loanInsurancePct,
    'monthlyRentCents': monthlyRentCents,
    'vacancyPct': vacancyPct,
    'propertyTaxCents': propertyTaxCents,
    'insuranceCents': insuranceCents,
    'coproChargesCents': coproChargesCents,
    'managementPct': managementPct,
    'maintenanceCents': maintenanceCents,
    'otherChargesCents': otherChargesCents,
    'regime': regime.name,
    'marginalTaxPct': marginalTaxPct,
    'rentIndexPct': rentIndexPct,
    'chargesIndexPct': chargesIndexPct,
    'appreciationPct': appreciationPct,
    'holdYears': holdYears,
    'landSharePct': landSharePct,
    'resalePriceCents': resalePriceCents,
    'resaleAtFirstTax': resaleAtFirstTax,
    'constructionMonths': constructionMonths,
    'constructionMonthlyCents': constructionMonthlyCents,
    'loanDeferral': loanDeferral.name,
    'drawnSharePct': drawnSharePct,
    'maxLoanCents': maxLoanCents,
    'resaleFeesPct': resaleFeesPct,
    'prepaymentPenaltyPct': prepaymentPenaltyPct,
    'landSaleNetCents': landSaleNetCents,
  };

  factory RentabilityInputs.fromJson(Map<String, Object?>? j) {
    if (j == null) return const RentabilityInputs();
    int i(String k, [int d = 0]) => (j[k] as num?)?.toInt() ?? d;
    double f(String k, double d) => (j[k] as num?)?.toDouble() ?? d;
    return RentabilityInputs(
      priceCents: i('priceCents'),
      notaryFeesCents: (j['notaryFeesCents'] as num?)?.toInt(),
      agencyFeesCents: i('agencyFeesCents'),
      worksCents: i('worksCents'),
      furnitureCents: i('furnitureCents'),
      bankFeesCents: i('bankFeesCents'),
      downPaymentCents: i('downPaymentCents'),
      loanRatePct: f('loanRatePct', 3.5),
      loanYears: i('loanYears', 20),
      loanInsurancePct: f('loanInsurancePct', 0.3),
      monthlyRentCents: i('monthlyRentCents'),
      vacancyPct: f('vacancyPct', 4),
      propertyTaxCents: i('propertyTaxCents'),
      insuranceCents: i('insuranceCents'),
      coproChargesCents: i('coproChargesCents'),
      managementPct: f('managementPct', 0),
      maintenanceCents: i('maintenanceCents'),
      otherChargesCents: i('otherChargesCents'),
      regime: TaxRegime.fromName(j['regime']),
      marginalTaxPct: f('marginalTaxPct', 30),
      rentIndexPct: f('rentIndexPct', 1.5),
      chargesIndexPct: f('chargesIndexPct', 2),
      appreciationPct: f('appreciationPct', 1),
      holdYears: i('holdYears', 20),
      landSharePct: f('landSharePct', 15),
      resalePriceCents: (j['resalePriceCents'] as num?)?.toInt(),
      resaleAtFirstTax: j['resaleAtFirstTax'] as bool? ?? false,
      constructionMonths: math.max(0, i('constructionMonths')),
      constructionMonthlyCents: i('constructionMonthlyCents'),
      loanDeferral: LoanDeferral.fromName(j['loanDeferral']),
      drawnSharePct: f('drawnSharePct', 75),
      maxLoanCents: (j['maxLoanCents'] as num?)?.toInt(),
      resaleFeesPct: f('resaleFeesPct', 0),
      prepaymentPenaltyPct: f('prepaymentPenaltyPct', 0),
      landSaleNetCents: (j['landSaleNetCents'] as num?)?.toInt(),
    );
  }
}

/// Une année de la projection (centimes).
class ProjectionYear {
  const ProjectionYear({
    required this.year,
    required this.rents,
    required this.charges,
    required this.interest,
    required this.loanPayments,
    required this.amortization,
    required this.taxableIncome,
    required this.tax,
    required this.cashflowBeforeTax,
    required this.cashflowAfterTax,
    required this.remainingLoan,
  });

  final int year;

  /// Loyers encaissés (après vacance).
  final int rents;

  /// Charges non récupérables (gestion incluse).
  final int charges;
  final int interest;

  /// Échéances du prêt (capital + intérêts + assurance).
  final int loanPayments;
  final int amortization;
  final int taxableIncome;
  final int tax;
  final int cashflowBeforeTax;
  final int cashflowAfterTax;
  final int remainingLoan;
}

/// Résultats d'une simulation.
class RentabilityResult {
  /// [loan] : prêt à rembourser, s'il diffère de celui des hypothèses.
  RentabilityResult(this.inputs, {LoanMath? loan})
    : _loan = loan ?? inputs.loan {
    _compute();
  }

  final RentabilityInputs inputs;
  final LoanMath _loan;

  /// Années de location ; le chantier, avant la première, n'en est pas une.
  late final List<ProjectionYear> years;

  /// Prix de revente, choisi ou estimé.
  late final int resaleCents;

  /// Impôt sur les sociétés dû à cause de la revente (SCI à l'IS) : la
  /// plus-value se calcule sur la valeur après amortissements. Toujours nul
  /// dans les autres régimes, où elle n'est pas estimée.
  late final int resaleTaxCents;

  /// Première année où un impôt est dû ; null si aucune avant la revente.
  late final int? firstTaxYear;

  /// Enrichissement net à la revente : [saleNetCents] + cash-flows cumulés
  /// (chantier compris) − apport.
  late final int netGainCents;

  /// Taux de rendement interne sur l'apport (null si non calculable).
  late final double? irr;

  RentabilityInputs get i => inputs;

  /// Année de location de la revente (à la fin de celle-ci).
  int get saleYear => years.length;

  /// Mois écoulés entre l'achat et la revente, chantier compris.
  int get monthsToSale => i.constructionMonths + saleYear * 12;

  /// La revente à la première année d'impôt est demandée, mais aucun impôt
  /// n'est dû sur [_horizon] ans : la durée de détention s'applique.
  bool get neverTaxed => i.sellsAtFirstTax && firstTaxYear == null;

  /// Frais de vente à la charge du vendeur.
  int get resaleFeesCents => (resaleCents * i.resaleFeesPct / 100).round();

  /// Indemnités dues à la banque pour solder le prêt à la revente.
  int get prepaymentPenaltyCents =>
      (years.last.remainingLoan * i.prepaymentPenaltyPct / 100).round();

  /// Ce que rapporte la vente, frais, prêt soldé et impôt payés.
  int get saleNetCents =>
      resaleCents -
      resaleFeesCents -
      years.last.remainingLoan -
      prepaymentPenaltyCents -
      resaleTaxCents;

  /// Impôt sur les dividendes si les associés sortent tout l'enrichissement de
  /// la société, au taux [rate] en centièmes de % (`FiscalRules.dividendTax`).
  /// L'apport, repris sans impôt (compte courant d'associé), n'y est pas.
  int dividendTaxCents(int rate) =>
      (math.max(0, netGainCents) * rate / 10000).round();

  /// Cash-flows des années de location, moins ce qui est payé pendant le
  /// chantier.
  int get cumulatedCashflowCents => years.fold(
    -i.constructionPaymentsCents,
    (s, y) => s + y.cashflowAfterTax,
  );

  /// Recherche de la première année d'impôt : au-delà, on renonce.
  static const _horizon = 40;

  int get annualRentCents => i.monthlyRentCents * 12;

  /// Rendement brut : loyers annuels / coût total.
  double get grossYield =>
      i.totalCostCents == 0 ? 0 : annualRentCents / i.totalCostCents;

  ProjectionYear get firstYear => years.first;

  /// Rendement net de charges (année 1).
  double get netYield => i.totalCostCents == 0
      ? 0
      : (firstYear.rents - firstYear.charges) / i.totalCostCents;

  /// Rendement net d'impôt (année 1).
  double get netNetYield => i.totalCostCents == 0
      ? 0
      : (firstYear.rents - firstYear.charges - firstYear.tax) /
            i.totalCostCents;

  int get monthlyCashflowBeforeTax =>
      (firstYear.cashflowBeforeTax / 12).round();
  int get monthlyCashflowAfterTax => (firstYear.cashflowAfterTax / 12).round();

  /// Prix au-delà duquel le cash-flow avant impôt devient négatif, à
  /// financement identique (prix « d'équilibre »), null si non pertinent.
  int? get breakEvenPriceCents {
    if (i.priceCents == 0) return null;
    var lo = 0, hi = i.priceCents * 3;
    int cf(int price) =>
        RentabilityResult._firstYearCashflow(i.copyWith(priceCents: price));
    if (cf(lo) < 0) return null;
    for (var k = 0; k < 40; k++) {
      final mid = (lo + hi) ~/ 2;
      if (cf(mid) >= 0) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  static int _firstYearCashflow(RentabilityInputs i) =>
      RentabilityResult(i.copyWith(holdYears: 1, resaleAtFirstTax: false))
          .firstYear
          .cashflowBeforeTax;

  int _annualCharges(int year, int rents) {
    final idx = math.pow(1 + i.chargesIndexPct / 100, year - 1);
    final fixed =
        (i.propertyTaxCents +
            i.insuranceCents +
            i.coproChargesCents +
            i.maintenanceCents +
            i.otherChargesCents) *
        idx;
    return (fixed + rents * i.managementPct / 100).round();
  }

  /// Amortissements de l'année (LMNP réel, IS) : bâti sur 30 ans, travaux sur
  /// 15 ans, mobilier sur 7 ans, frais d'acquisition sur 1 an... simplifié :
  /// frais de notaire et d'agence amortis avec le bâti.
  int _amortization(int year) {
    if (!i.regime.amortizes) return 0;
    final building =
        (i.priceCents + i.effectiveNotaryFeesCents + i.agencyFeesCents) *
        (1 - i.landSharePct / 100);
    var a = 0.0;
    if (year <= 30) a += building / 30;
    if (year <= 15) a += i.worksCents / 15;
    if (year <= 7) a += i.furnitureCents / 7;
    return a.round();
  }

  /// Impôt sur les sociétés d'une base : 15 % jusqu'à 42 500 €, puis 25 %.
  static int _corporateTax(int base) {
    if (base <= 0) return 0;
    const threshold = 4250000;
    final low = math.min(base, threshold);
    return (low * 0.15 + (base - low) * 0.25).round();
  }

  /// [deficit] : déficits du chantier et des années précédentes, déduits à
  /// l'IS seulement.
  int _tax(
    int rents,
    int charges,
    int interest,
    int insurance,
    int amort,
    int deficit,
  ) {
    final irRate = (i.marginalTaxPct + RentabilityInputs.socialTaxPct) / 100;
    final furnishedRate =
        (i.marginalTaxPct + RentabilityInputs.furnishedSocialTaxPct) / 100;
    switch (i.regime) {
      case TaxRegime.microFoncier:
        return (rents * 0.7 * irRate).round();
      case TaxRegime.lmnpMicro:
        return (rents * 0.5 * furnishedRate).round();
      case TaxRegime.reelFoncier:
        final base = rents - charges - interest - insurance;
        return base <= 0 ? 0 : (base * irRate).round();
      case TaxRegime.lmnpReel:
        final base = rents - charges - interest - insurance - amort;
        return base <= 0 ? 0 : (base * furnishedRate).round();
      case TaxRegime.sciIs:
        return _corporateTax(
          rents - charges - interest - insurance - amort - deficit,
        );
    }
  }

  /// Valeur de l'impôt dans un tableau « avant/après » : base imposable.
  int _taxable(
    int rents,
    int charges,
    int interest,
    int insurance,
    int amort,
    int deficit,
  ) {
    switch (i.regime) {
      case TaxRegime.microFoncier:
        return (rents * 0.7).round();
      case TaxRegime.lmnpMicro:
        return (rents * 0.5).round();
      case TaxRegime.reelFoncier:
        return rents - charges - interest - insurance;
      case TaxRegime.lmnpReel:
        return math.max(0, rents - charges - interest - insurance - amort);
      case TaxRegime.sciIs:
        return math.max(
          0,
          rents - charges - interest - insurance - amort - deficit,
        );
    }
  }

  void _compute() {
    final rows = _loan.schedule();
    final hold = math.max(1, i.holdYears);
    final list = <ProjectionYear>[];
    // Résultat fiscal de chaque année, déficits antérieurs déduits : négatif,
    // il se reporte sur la suivante. En tête, le déficit du chantier.
    final bases = <int>[
      -(i.constructionInterestCents +
          i.constructionInsuranceCents +
          i.constructionFeesCents),
    ];
    int? firstTax;
    for (var y = 1; y <= (i.sellsAtFirstTax ? _horizon : hold); y++) {
      final rentIdx = math.pow(1 + i.rentIndexPct / 100, y - 1);
      final rents = (annualRentCents * rentIdx * (1 - i.vacancyPct / 100))
          .round();
      final charges = _annualCharges(y, rents);
      var interest = 0, insurance = 0, payments = 0;
      for (final r in rows.skip((y - 1) * 12).take(12)) {
        interest += r.interestCents;
        insurance += r.insuranceCents;
        payments += r.totalCents;
      }
      final paid = math.min(y * 12, rows.length);
      final remaining = paid == 0
          ? i.loanCents
          : (y * 12 >= rows.length ? 0 : rows[paid - 1].remainingCents);
      final amort = _amortization(y);
      final deficit = math.max(0, -bases.last);
      bases.add(rents - charges - interest - insurance - amort - deficit);
      final tax = _tax(rents, charges, interest, insurance, amort, deficit);
      final taxable = _taxable(
        rents,
        charges,
        interest,
        insurance,
        amort,
        deficit,
      );
      final before = rents - charges - payments;
      list.add(
        ProjectionYear(
          year: y,
          rents: rents,
          charges: charges,
          interest: interest,
          loanPayments: payments,
          amortization: amort,
          taxableIncome: taxable,
          tax: tax,
          cashflowBeforeTax: before,
          cashflowAfterTax: before - tax,
          remainingLoan: rows.isEmpty ? 0 : remaining,
        ),
      );
      if (tax > 0) firstTax ??= y;
      if (i.sellsAtFirstTax && firstTax != null) break;
    }
    // Jamais d'impôt : on s'en tient à la durée de détention.
    if (firstTax == null && list.length > hold) {
      list.removeRange(hold, list.length);
    }
    years = list;
    firstTaxYear = firstTax;
    // Début de la location, en années depuis l'achat.
    final start = i.constructionMonths / 12;
    resaleCents =
        i.resalePriceCents ??
        (i.priceCents *
                math.pow(1 + i.appreciationPct / 100, start + list.length))
            .round();
    if (i.regime == TaxRegime.sciIs) {
      final bookValue =
          i.priceCents +
          i.effectiveNotaryFeesCents +
          i.agencyFeesCents +
          i.worksCents +
          i.furnitureCents -
          list.fold<int>(0, (s, y) => s + y.amortization);
      // Celui de l'année de vente, même si la projection a été raccourcie.
      final base = bases[list.length];
      resaleTaxCents =
          _corporateTax(
            base +
                resaleCents -
                resaleFeesCents -
                prepaymentPenaltyCents -
                bookValue,
          ) -
          _corporateTax(base);
    } else {
      resaleTaxCents = 0;
    }
    netGainCents = saleNetCents + cumulatedCashflowCents - i.downPaymentCents;
    final flows = <double>[
      -i.downPaymentCents.toDouble(),
      -i.constructionPaymentsCents.toDouble(),
      for (final y in list) y.cashflowAfterTax.toDouble(),
    ];
    flows[flows.length - 1] += saleNetCents;
    irr = i.downPaymentCents <= 0
        ? null
        : internalRateOfReturn(
            flows,
            dates: [0, start, for (final y in list) start + y.year],
          );
  }
}
