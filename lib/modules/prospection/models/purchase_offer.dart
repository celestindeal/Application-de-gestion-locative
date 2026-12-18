import '../../../core/format.dart';

/// Qui paie les honoraires de négociation de l'agence.
enum AgencyFeesPayer {
  seller('Vendeur (inclus dans le prix)'),
  buyer("Acquéreur (en plus du prix)"),
  none('Pas d’agence');

  const AgencyFeesPayer(this.label);
  final String label;

  static AgencyFeesPayer fromName(Object? name) => AgencyFeesPayer.values
      .firstWhere((t) => t.name == name, orElse: () => AgencyFeesPayer.seller);
}

/// Mode de financement annoncé dans l'offre.
enum OfferFinancing {
  loan('Avec prêt'),
  cash('Sans prêt (fonds propres)');

  const OfferFinancing(this.label);
  final String label;

  static OfferFinancing fromName(Object? name) => OfferFinancing.values
      .firstWhere((t) => t.name == name, orElse: () => OfferFinancing.loan);
}

/// Conditions suspensives proposées dans le formulaire (l'obtention du
/// prêt est ajoutée d'office quand l'achat est financé par un prêt).
const offerConditionSuggestions = [
  'Obtention, purgée de tout recours, des autorisations d’urbanisme '
      'nécessaires aux travaux envisagés',
  'Diagnostics techniques ne révélant aucune anomalie majeure (amiante, '
      'plomb, termites, électricité, gaz, assainissement)',
  'Communication des baux en cours et des justificatifs des loyers, '
      'conformes aux loyers annoncés',
  'Absence de procédure judiciaire et de travaux votés non encore appelés '
      'au sein de la copropriété',
];

/// Clauses particulières proposées (texte libre complété au besoin).
const offerTermSuggestions = [
  'Le bien sera vendu libre de toute occupation au jour de l’acte '
      'authentique.',
  'Le bien est vendu loué : les baux en cours seront transférés à '
      'l’acquéreur, les dépôts de garantie lui étant restitués à l’acte.',
  'Le mobilier présent lors de la visite est inclus dans la vente, sans '
      'supplément de prix.',
];

/// Termes d'une offre d'achat, enregistrés sur la piste pour pouvoir
/// régénérer ou ajuster l'offre (voir `offer/offer_text.dart`).
class PurchaseOffer {
  PurchaseOffer({
    required this.date,
    required this.priceCents,
    this.agencyFeesPayer = AgencyFeesPayer.seller,
    this.agencyFeesCents,
    this.financing = OfferFinancing.loan,
    this.loanCents,
    this.loanYears,
    this.loanRatePct,
    this.downPaymentCents,
    this.loanDelayDays = 60,
    this.conditions = const [],
    this.otherTerms = '',
    this.validUntil,
    this.compromisBy,
    this.deedBy,
    this.notary = '',
    this.recipient = '',
    this.place = '',
    this.substitution = true,
    this.buyerCompanyId,
  });

  /// Date de l'offre (« Fait à …, le … »).
  final DateTime date;

  /// Prix proposé (honoraires inclus si [agencyFeesPayer] = vendeur).
  final int priceCents;
  final AgencyFeesPayer agencyFeesPayer;
  final int? agencyFeesCents;

  final OfferFinancing financing;

  /// Montant maximal du ou des prêts.
  final int? loanCents;
  final int? loanYears;

  /// Taux nominal maximal (hors assurance), en %.
  final double? loanRatePct;
  final int? downPaymentCents;

  /// Délai d'obtention du prêt, à compter de l'avant-contrat.
  final int loanDelayDays;

  /// Conditions suspensives particulières (hors prêt et conditions d'usage).
  final List<String> conditions;

  /// Clauses particulières, une par ligne.
  final String otherTerms;

  /// Fin de validité de l'offre (incluse).
  final DateTime? validUntil;

  /// Date limite de signature de l'avant-contrat.
  final DateTime? compromisBy;

  /// Date limite de l'acte authentique.
  final DateTime? deedBy;

  /// Notaire de l'acquéreur.
  final String notary;

  /// Destinataire (vendeur ou agence), sur plusieurs lignes.
  final String recipient;

  /// Lieu de signature (« Fait à … »).
  final String place;

  /// Faculté de substitution de l'acquéreur.
  final bool substitution;

  /// Société acquéreuse si l'immeuble du projet n'en a pas encore.
  final String? buyerCompanyId;

  /// Total payé par l'acquéreur hors frais d'acte.
  int get totalCents =>
      priceCents +
      (agencyFeesPayer == AgencyFeesPayer.buyer ? agencyFeesCents ?? 0 : 0);

  Map<String, Object?> toJson() => {
    'date': Dates.isoDate(date),
    'priceCents': priceCents,
    'agencyFeesPayer': agencyFeesPayer.name,
    'agencyFeesCents': agencyFeesCents,
    'financing': financing.name,
    'loanCents': loanCents,
    'loanYears': loanYears,
    'loanRatePct': loanRatePct,
    'downPaymentCents': downPaymentCents,
    'loanDelayDays': loanDelayDays,
    'conditions': conditions,
    'otherTerms': otherTerms,
    'validUntil': validUntil == null ? null : Dates.isoDate(validUntil!),
    'compromisBy': compromisBy == null ? null : Dates.isoDate(compromisBy!),
    'deedBy': deedBy == null ? null : Dates.isoDate(deedBy!),
    'notary': notary,
    'recipient': recipient,
    'place': place,
    'substitution': substitution,
    'buyerCompanyId': buyerCompanyId,
  };

  factory PurchaseOffer.fromJson(Map<String, Object?> j) => PurchaseOffer(
    date: Dates.tryParseIso(j['date']) ?? DateTime.now(),
    priceCents: (j['priceCents'] as num?)?.toInt() ?? 0,
    agencyFeesPayer: AgencyFeesPayer.fromName(j['agencyFeesPayer']),
    agencyFeesCents: (j['agencyFeesCents'] as num?)?.toInt(),
    financing: OfferFinancing.fromName(j['financing']),
    loanCents: (j['loanCents'] as num?)?.toInt(),
    loanYears: (j['loanYears'] as num?)?.toInt(),
    loanRatePct: (j['loanRatePct'] as num?)?.toDouble(),
    downPaymentCents: (j['downPaymentCents'] as num?)?.toInt(),
    loanDelayDays: (j['loanDelayDays'] as num?)?.toInt() ?? 60,
    conditions: ((j['conditions'] as List?) ?? const [])
        .whereType<String>()
        .toList(),
    otherTerms: j['otherTerms'] as String? ?? '',
    validUntil: Dates.tryParseIso(j['validUntil']),
    compromisBy: Dates.tryParseIso(j['compromisBy']),
    deedBy: Dates.tryParseIso(j['deedBy']),
    notary: j['notary'] as String? ?? '',
    recipient: j['recipient'] as String? ?? '',
    place: j['place'] as String? ?? '',
    substitution: j['substitution'] as bool? ?? true,
    buyerCompanyId: j['buyerCompanyId'] as String?,
  );
}
