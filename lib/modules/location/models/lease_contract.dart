import '../../../core/format.dart';

/// Garantie apportée par le locataire.
enum GuaranteeType {
  none('Aucune'),
  person('Caution personne physique'),
  visale('Garantie Visale'),
  organization('Autre organisme de cautionnement');

  const GuaranteeType(this.label);
  final String label;

  static GuaranteeType fromName(Object? name) => GuaranteeType.values
      .firstWhere((g) => g.name == name, orElse: () => GuaranteeType.none);
}

/// Modes de paiement proposés (sinon « autre », texte libre). Le
/// prélèvement automatique ne peut pas être imposé : seulement s'il est
/// choisi par le locataire, via « autre ».
const paymentMethodOptions = [
  'virement bancaire',
  'chèque',
  'espèces, dans la limite prévue à l’article L. 112-6 du code monétaire '
      'et financier',
];

/// Plafond des paiements en espèces d'un particulier (art. L. 112-6 et
/// D. 112-3 du code monétaire et financier), en centimes.
const cashPaymentCapCents = 100000;

/// Clauses du contrat de bail à générer (clé JSON `contract` de Lease).
/// Complète les champs historiques du bail (durée, IRL, modalité de
/// paiement, travaux, conditions particulières…).
class LeaseContract {
  const LeaseContract({
    this.mixedUse = false,
    this.agent = '',
    this.reducedDurationEvent = '',
    this.rentRevision = true,
    this.revisionDate = '',
    this.previousTenantRecent,
    this.previousRentPaidDate,
    this.previousRentRevisionDate,
    this.savingsContribution = '',
    this.paidInArrears = false,
    this.paymentPlace = '',
    this.worksAmountCents,
    this.landlordWorksIncrease = '',
    this.tenantWorksDecrease = '',
    this.guarantee = GuaranteeType.none,
    this.guarantorName = '',
    this.guarantorAddress = '',
    this.guarantorOpenEnded = true,
    this.guarantorDuration = '',
    this.guarantorMaxCents,
    this.guaranteeOrganization = '',
    this.gli = false,
    this.clauseInsurance = true,
    this.clauseNuisance = true,
    this.clauseMainResidence = true,
    this.signPlace = '',
    this.signDate,
    this.backdatedConfirmed = false,
    this.electronicSignature = false,
    this.providedAnnexes = const [],
  });

  /// Usage mixte professionnel et d'habitation (sinon habitation seule).
  final bool mixedUse;

  /// Mandataire (nom, adresse, activité, carte professionnelle). Vide =
  /// bail conclu directement entre les parties.
  final String agent;

  /// Événement précis justifiant une durée réduite (bail nu, bailleur
  /// personne physique).
  final String reducedDurationEvent;

  /// Loyer révisable chaque année selon l'IRL.
  final bool rentRevision;

  /// Date de révision (vide = date anniversaire du contrat).
  final String revisionDate;

  /// Le précédent locataire est parti moins de 18 mois avant la signature
  /// (null = non renseigné).
  final bool? previousTenantRecent;
  final DateTime? previousRentPaidDate;
  final DateTime? previousRentRevisionDate;

  /// Contribution pour le partage des économies de charges (bail nu).
  final String savingsContribution;

  /// Paiement à terme échu (sinon à échoir, d'avance).
  final bool paidInArrears;
  final String paymentPlace;

  /// Montant des travaux depuis le dernier contrat.
  final int? worksAmountCents;

  /// Majoration de loyer pour travaux du bailleur en cours de bail.
  final String landlordWorksIncrease;

  /// Diminution de loyer pour travaux du locataire.
  final String tenantWorksDecrease;

  final GuaranteeType guarantee;
  final String guarantorName;
  final String guarantorAddress;

  /// Engagement de caution à durée indéterminée (sinon [guarantorDuration]).
  final bool guarantorOpenEnded;
  final String guarantorDuration;

  /// Montant maximal garanti par la caution.
  final int? guarantorMaxCents;

  /// Visale / organisme : nom et référence du visa ou du contrat.
  final String guaranteeOrganization;

  /// Assurance loyers impayés (GLI) souscrite par le bailleur.
  final bool gli;

  /// Clauses résolutoires facultatives.
  final bool clauseInsurance;
  final bool clauseNuisance;
  final bool clauseMainResidence;

  final String signPlace;
  final DateTime? signDate;

  /// Bail régularisé a posteriori : le bailleur confirme une prise d'effet
  /// antérieure à la signature.
  final bool backdatedConfirmed;
  final bool electronicSignature;

  /// Annexes cochées « fournie » dans la liste de contrôle.
  final List<String> providedAnnexes;

  LeaseContract copyWith({List<String>? providedAnnexes}) => LeaseContract(
    mixedUse: mixedUse,
    agent: agent,
    reducedDurationEvent: reducedDurationEvent,
    rentRevision: rentRevision,
    revisionDate: revisionDate,
    previousTenantRecent: previousTenantRecent,
    previousRentPaidDate: previousRentPaidDate,
    previousRentRevisionDate: previousRentRevisionDate,
    savingsContribution: savingsContribution,
    paidInArrears: paidInArrears,
    paymentPlace: paymentPlace,
    worksAmountCents: worksAmountCents,
    landlordWorksIncrease: landlordWorksIncrease,
    tenantWorksDecrease: tenantWorksDecrease,
    guarantee: guarantee,
    guarantorName: guarantorName,
    guarantorAddress: guarantorAddress,
    guarantorOpenEnded: guarantorOpenEnded,
    guarantorDuration: guarantorDuration,
    guarantorMaxCents: guarantorMaxCents,
    guaranteeOrganization: guaranteeOrganization,
    gli: gli,
    clauseInsurance: clauseInsurance,
    clauseNuisance: clauseNuisance,
    clauseMainResidence: clauseMainResidence,
    signPlace: signPlace,
    signDate: signDate,
    backdatedConfirmed: backdatedConfirmed,
    electronicSignature: electronicSignature,
    providedAnnexes: providedAnnexes ?? this.providedAnnexes,
  );

  static String? _d(DateTime? d) => d == null ? null : Dates.isoDate(d);

  Map<String, Object?> toJson() => {
    'mixedUse': mixedUse,
    'agent': agent,
    'reducedDurationEvent': reducedDurationEvent,
    'rentRevision': rentRevision,
    'revisionDate': revisionDate,
    'previousTenantRecent': previousTenantRecent,
    'previousRentPaidDate': _d(previousRentPaidDate),
    'previousRentRevisionDate': _d(previousRentRevisionDate),
    'savingsContribution': savingsContribution,
    'paidInArrears': paidInArrears,
    'paymentPlace': paymentPlace,
    'worksAmountCents': worksAmountCents,
    'landlordWorksIncrease': landlordWorksIncrease,
    'tenantWorksDecrease': tenantWorksDecrease,
    'guarantee': guarantee.name,
    'guarantorName': guarantorName,
    'guarantorAddress': guarantorAddress,
    'guarantorOpenEnded': guarantorOpenEnded,
    'guarantorDuration': guarantorDuration,
    'guarantorMaxCents': guarantorMaxCents,
    'guaranteeOrganization': guaranteeOrganization,
    'gli': gli,
    'clauseInsurance': clauseInsurance,
    'clauseNuisance': clauseNuisance,
    'clauseMainResidence': clauseMainResidence,
    'signPlace': signPlace,
    'signDate': _d(signDate),
    'backdatedConfirmed': backdatedConfirmed,
    'electronicSignature': electronicSignature,
    'providedAnnexes': providedAnnexes,
  };

  factory LeaseContract.fromJson(Object? raw) {
    if (raw is! Map) return const LeaseContract();
    final j = raw.cast<String, Object?>();
    String s(String k) => j[k] as String? ?? '';
    bool b(String k, bool def) => j[k] as bool? ?? def;
    return LeaseContract(
      mixedUse: b('mixedUse', false),
      agent: s('agent'),
      reducedDurationEvent: s('reducedDurationEvent'),
      rentRevision: b('rentRevision', true),
      revisionDate: s('revisionDate'),
      previousTenantRecent: j['previousTenantRecent'] as bool?,
      previousRentPaidDate: Dates.tryParseIso(j['previousRentPaidDate']),
      previousRentRevisionDate: Dates.tryParseIso(
        j['previousRentRevisionDate'],
      ),
      savingsContribution: s('savingsContribution'),
      paidInArrears: b('paidInArrears', false),
      paymentPlace: s('paymentPlace'),
      worksAmountCents: (j['worksAmountCents'] as num?)?.toInt(),
      landlordWorksIncrease: s('landlordWorksIncrease'),
      tenantWorksDecrease: s('tenantWorksDecrease'),
      guarantee: GuaranteeType.fromName(j['guarantee']),
      guarantorName: s('guarantorName'),
      guarantorAddress: s('guarantorAddress'),
      guarantorOpenEnded: b('guarantorOpenEnded', true),
      guarantorDuration: s('guarantorDuration'),
      guarantorMaxCents: (j['guarantorMaxCents'] as num?)?.toInt(),
      guaranteeOrganization: s('guaranteeOrganization'),
      gli: b('gli', false),
      clauseInsurance: b('clauseInsurance', true),
      clauseNuisance: b('clauseNuisance', true),
      clauseMainResidence: b('clauseMainResidence', true),
      signPlace: s('signPlace'),
      signDate: Dates.tryParseIso(j['signDate']),
      backdatedConfirmed: b('backdatedConfirmed', false),
      electronicSignature: b('electronicSignature', false),
      providedAnnexes:
          (j['providedAnnexes'] as List?)?.cast<String>().toList() ?? const [],
    );
  }
}
