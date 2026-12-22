/// État d'une règle fiscale.
enum FiscalRuleStatus { enVigueur, enAttente, abrogee }

/// Une valeur fiscale datée : taux, plafond, seuil, durée.
///
/// Aucune de ces valeurs n'est écrite ailleurs dans le code : les calculs les
/// demandent à [FiscalRules.at] pour la date concernée. La table s'étoffe avec
/// les lots suivants (amortissements, IS, liasse).
class FiscalRule {
  const FiscalRule({
    required this.code,
    required this.value,
    required this.source,
    required this.checkedOn,
    this.from,
    this.to,
    this.status = FiscalRuleStatus.enVigueur,
  });

  final String code;

  /// Montant en centimes, ou nombre selon la règle.
  final int value;
  final DateTime? from;
  final DateTime? to;
  final String source;

  /// Dernière vérification, « aaaa-mm-jj ».
  final String checkedOn;
  final FiscalRuleStatus status;
}

abstract final class FiscalRules {
  /// Meubles et petit matériel : prix unitaire HT, en centimes, jusqu'auquel
  /// la dépense peut passer en charge.
  static const smallEquipment = 'petit_equipement.seuil_ht';

  /// Location meublée : amortissement annuel maximal des locaux, en centièmes
  /// de % de leur valeur, et plafond par foyer, en centimes.
  static const premisesMaxRate = 'lmnp.locaux.taux_max';
  static const premisesHouseholdCap = 'lmnp.locaux.plafond_foyer';

  /// Amortissements non déduits : reportables (1) ou perdus (0).
  static const deferralAllowed = 'lmnp.ard.reportable';

  /// Dernier exercice où un ancien report d'amortissement peut servir.
  static const deferralEnd = 'lmnp.ard.dernier_exercice';

  /// Durée de vie d'un déficit de location meublée, en années.
  static const deficitYears = 'lmnp.deficit.duree_ans';

  /// Recettes meublées du foyer, en centimes par an, au-delà desquelles le
  /// statut professionnel est à examiner.
  static const professionalIncome = 'lmp.seuil_recettes';

  /// Prélèvements sociaux sur les bénéfices, en centièmes de pour cent.
  static const socialRate = 'lmnp.prelevements_sociaux';

  static const reducedRate = 'is.taux_reduit';
  static const normalRate = 'is.taux_normal';
  static const reducedThreshold = 'is.seuil_taux_reduit';
  static const reducedTurnover = 'is.taux_reduit.ca_max';
  static const reducedShare = 'is.taux_reduit.part_personnes';
  static const deficitCap = 'is.deficit.plafond';
  static const deficitShare = 'is.deficit.part_au_dela';
  static const instalmentExemption = 'is.acompte.dispense';
  static const rentTaxRate = 'crl.taux';
  static const rentTaxAge = 'crl.age_logement';
  static const dividendTax = 'dividendes.pfu';

  /// Règles propres aux sociétés ; les règles « lmnp » et « lmp » sont propres
  /// à la location meublée.
  static bool concerns(String code, {required bool sci}) => sci
      ? !code.startsWith('lm')
      : !code.startsWith('is.') &&
            !code.startsWith('crl.') &&
            !code.startsWith('dividendes.');

  static const labels = {
    reducedRate: 'IS : taux réduit',
    normalRate: 'IS : taux normal',
    reducedThreshold: 'IS : bénéfice au taux réduit, par an',
    reducedTurnover: 'IS réduit : recettes maximales',
    reducedShare: 'IS réduit : part minimale des personnes',
    deficitCap: 'IS : déficits utilisables sans limite jusqu’à',
    deficitShare: 'IS : part utilisable au-delà',
    instalmentExemption: 'IS : dispense d’acomptes jusqu’à',
    rentTaxRate: 'Contribution sur les revenus locatifs',
    rentTaxAge: 'CRL : logement de plus de (années)',
    dividendTax: 'Dividendes : prélèvement forfaitaire',
    smallEquipment: 'Petit équipement : seuil hors taxes',
    premisesMaxRate: 'Amortissement des locaux : taux maximal',
    premisesHouseholdCap: 'Amortissement des locaux : plafond du foyer',
    deferralAllowed: 'Amortissements non déduits : reportables',
    deferralEnd: 'Anciens reports utilisables jusqu’à l’exercice',
    deficitYears: 'Déficit reportable, en années',
    professionalIncome: 'Loueur professionnel : seuil de recettes',
    socialRate: 'Prélèvements sociaux',
  };

  /// Règles applicables ce jour-là, en vigueur ou annoncées.
  static List<FiscalRule> onDay(DateTime day, {required bool sci}) => [
    for (final code in labels.keys)
      if (concerns(code, sci: sci)) ?find(code, day),
  ];

  static final _rules = [
    const FiscalRule(
      code: reducedRate,
      value: 1500,
      source: 'CGI, art. 219, I, b',
      checkedOn: '2026-12-22',
    ),
    const FiscalRule(
      code: normalRate,
      value: 2500,
      source: 'CGI, art. 219, I',
      checkedOn: '2026-12-22',
    ),
    const FiscalRule(
      code: reducedThreshold,
      value: 4250000,
      source: 'CGI, art. 219, I, b',
      checkedOn: '2026-12-22',
    ),
    const FiscalRule(
      code: reducedTurnover,
      value: 1000000000,
      source: 'CGI, art. 219, I, b',
      checkedOn: '2026-12-22',
    ),
    const FiscalRule(
      code: reducedShare,
      value: 7500,
      source: 'CGI, art. 219, I, b',
      checkedOn: '2026-12-22',
    ),
    const FiscalRule(
      code: deficitCap,
      value: 100000000,
      source: 'CGI, art. 209, I',
      checkedOn: '2026-12-22',
    ),
    const FiscalRule(
      code: deficitShare,
      value: 5000,
      source: 'CGI, art. 209, I',
      checkedOn: '2026-12-22',
    ),
    const FiscalRule(
      code: instalmentExemption,
      value: 300000,
      source: 'CGI, art. 1668',
      checkedOn: '2026-12-22',
    ),
    const FiscalRule(
      code: rentTaxRate,
      value: 250,
      source: 'CGI, art. 234 nonies et suivants',
      checkedOn: '2026-12-22',
    ),
    const FiscalRule(
      code: rentTaxAge,
      value: 15,
      source: 'CGI, art. 234 nonies et suivants',
      checkedOn: '2026-12-22',
    ),
    FiscalRule(
      code: dividendTax,
      value: 3140,
      from: DateTime(2026),
      source: 'cahier des charges, § 13',
      checkedOn: '2026-12-22',
    ),

    FiscalRule(
      code: deferralAllowed,
      value: 1,
      to: DateTime(2026, 12, 31),
      source: 'CGI, art. 39 C',
      checkedOn: '2026-12-22',
    ),
    FiscalRule(
      code: deferralAllowed,
      value: 0,
      from: DateTime(2027),
      status: FiscalRuleStatus.enAttente,
      source: 'budget 2027 (location meublée)',
      checkedOn: '2026-12-22',
    ),
    FiscalRule(
      code: deferralEnd,
      value: 2036,
      from: DateTime(2027),
      status: FiscalRuleStatus.enAttente,
      source: 'budget 2027 (location meublée)',
      checkedOn: '2026-12-22',
    ),
    const FiscalRule(
      code: deficitYears,
      value: 10,
      source: 'CGI, art. 156, I, 1° ter',
      checkedOn: '2026-12-22',
    ),
    FiscalRule(
      code: socialRate,
      value: 1860,
      from: DateTime(2025),
      source: 'cahier des charges, § 13',
      checkedOn: '2026-12-22',
    ),
    const FiscalRule(
      code: professionalIncome,
      value: 2300000,
      source: 'CGI, art. 155, IV',
      checkedOn: '2026-12-22',
    ),
    FiscalRule(
      code: premisesMaxRate,
      value: 250,
      from: DateTime(2027),
      status: FiscalRuleStatus.enAttente,
      source: 'budget 2027 (location meublée)',
      checkedOn: '2026-12-22',
    ),
    FiscalRule(
      code: premisesHouseholdCap,
      value: 1000000,
      from: DateTime(2027),
      status: FiscalRuleStatus.enAttente,
      source: 'budget 2027 (location meublée)',
      checkedOn: '2026-12-22',
    ),
    const FiscalRule(
      code: smallEquipment,
      value: 50000,
      source: 'BOFiP, petit matériel jusqu’à 500 € HT',
      checkedOn: '2026-12-22',
    ),
  ];

  /// Règles annoncées pour ce jour, mais pas encore confirmées.
  static List<FiscalRule> awaiting(DateTime day) => [
    for (final r in _rules)
      if (r.status == FiscalRuleStatus.enAttente &&
          (r.from == null || !day.isBefore(r.from!)) &&
          (r.to == null || !day.isAfter(r.to!)))
        r,
  ];

  /// Règle connue pour ce jour, y compris annoncée : pour une simulation, la
  /// clôture étant refusée tant qu'une règle est en attente.
  static FiscalRule? find(String code, DateTime day) => _rules
      .where(
        (r) =>
            r.code == code &&
            r.status != FiscalRuleStatus.abrogee &&
            (r.from == null || !day.isBefore(r.from!)) &&
            (r.to == null || !day.isAfter(r.to!)),
      )
      .firstOrNull;

  static FiscalRule at(String code, DateTime day) => _rules.firstWhere(
    (r) =>
        r.code == code &&
        r.status == FiscalRuleStatus.enVigueur &&
        (r.from == null || !day.isBefore(r.from!)) &&
        (r.to == null || !day.isAfter(r.to!)),
    orElse: () => throw StateError('Règle fiscale absente : $code au $day'),
  );
}
