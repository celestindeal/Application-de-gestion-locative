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

  static final _rules = [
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

  static FiscalRule at(String code, DateTime day) => _rules.firstWhere(
    (r) =>
        r.code == code &&
        r.status == FiscalRuleStatus.enVigueur &&
        (r.from == null || !day.isBefore(r.from!)) &&
        (r.to == null || !day.isAfter(r.to!)),
    orElse: () => throw StateError('Règle fiscale absente : $code au $day'),
  );
}
