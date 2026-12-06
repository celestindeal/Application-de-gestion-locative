import '../../../core/format.dart';
import '../../patrimoine/models/lease_info.dart';
import '../models/lease_contract.dart';
import 'lease_doc_data.dart';

/// Gravité d'un point de contrôle du contrat.
enum IssueLevel { blocking, warning }

/// Fiche à compléter pour corriger le point.
enum FixTarget {
  contract('Contrat de bail'),
  lease('Bail'),
  lot('Lot'),
  building('Immeuble'),
  company('Société'),
  settings('Paramètres'),
  tenant('Locataire');

  const FixTarget(this.label);
  final String label;
}

class LeaseIssue {
  const LeaseIssue(this.level, this.target, this.message, {this.targetId});
  final IssueLevel level;
  final FixTarget target;
  final String message;

  /// Locataire concerné (pour [FixTarget.tenant]).
  final String? targetId;

  bool get blocking => level == IssueLevel.blocking;

  @override
  String toString() =>
      '${blocking ? 'BLOQUANT' : 'Avertissement'} [${target.label}] $message';
}

/// Idées de clauses réputées non écrites (art. 4 de la loi du 6 juillet
/// 1989) : mot-clé recherché → explication.
const forbiddenClauseHints = <String, String>{
  'prélèvement': 'imposer le prélèvement automatique',
  'prelevement': 'imposer le prélèvement automatique',
  'retenue sur salaire': 'imposer une retenue sur salaire',
  'frais de quittance': "facturer l'envoi ou l'établissement des quittances",
  'envoi de quittance': "facturer l'envoi ou l'établissement des quittances",
  'pénalité': 'prévoir des pénalités en cas de manquement',
  'penalite': 'prévoir des pénalités en cas de manquement',
  'amende': 'prévoir des amendes en cas de manquement',
  'héberger': "interdire d'héberger des proches",
  'hébergement': "interdire d'héberger des proches",
  'animal': "interdire la détention d'un animal familier",
  'animaux': "interdire la détention d'un animal familier",
  'compagnie d’assurance': "imposer une compagnie d'assurance",
  "compagnie d'assurance": "imposer une compagnie d'assurance",
  'assureur': "imposer une compagnie d'assurance",
  'jours fériés': 'imposer des visites les jours fériés',
  'visite': 'imposer des visites hors des limites légales',
  'résiliation': 'prévoir une résiliation pour un motif non prévu par la loi',
  'résilié': 'prévoir une résiliation pour un motif non prévu par la loi',
  'collectivement responsable':
      'rendre les locataires collectivement responsables des parties communes',
  'frais de relance': 'faire supporter des frais de relance ou de contentieux',
  'frais de contentieux':
      'faire supporter des frais de relance ou de contentieux',
  'politique':
      "interdire une activité politique, syndicale, associative ou "
      'confessionnelle',
  'syndical':
      "interdire une activité politique, syndicale, associative ou "
      'confessionnelle',
  'religieu':
      "interdire une activité politique, syndicale, associative ou "
      'confessionnelle',
  'renonce': 'faire renoncer le locataire à un droit ou à un recours',
  'location d’équipement':
      "imposer la souscription d'un contrat de location d'équipements",
  "location d'équipement":
      "imposer la souscription d'un contrat de location d'équipements",
};

/// Clauses interdites possiblement présentes dans un texte libre.
Set<String> forbiddenClausesIn(String text) {
  final t = text.toLowerCase();
  return {
    for (final e in forbiddenClauseHints.entries)
      if (t.contains(e.key)) e.value,
  };
}

/// Contrôle du contrat avant génération (spécification §8). Un point
/// bloquant empêche de produire le document.
List<LeaseIssue> checkLease(LeaseDocData d) {
  final issues = <LeaseIssue>[];
  void block(FixTarget t, String m, {String? id}) =>
      issues.add(LeaseIssue(IssueLevel.blocking, t, m, targetId: id));
  void warn(FixTarget t, String m, {String? id}) =>
      issues.add(LeaseIssue(IssueLevel.warning, t, m, targetId: id));
  bool empty(String? s) => s == null || s.trim().isEmpty;
  const neant = ' (écrivez « Néant » s’il n’y en a pas)';

  final lease = d.lease;
  final c = lease.contract;
  final p = d.property;
  final dw = d.dwelling;
  final bi = d.buildingInfo;
  final sign = d.signDate;

  // --- Bailleur ---
  if (d.personal) {
    final me = d.company;
    if (me == null || empty(me.landlordName)) {
      block(
        FixTarget.company,
        'Nom et prénom du bailleur manquants (fiche « Nom propre »).',
      );
    }
    if (me == null || empty(me.address) || empty(me.city)) {
      block(
        FixTarget.company,
        'Domicile du bailleur incomplet (fiche « Nom propre »).',
      );
    }
    for (final co in bi.coLandlords) {
      if (empty(co.name) || (!bi.coLandlordsMandate && empty(co.address))) {
        block(
          FixTarget.building,
          'Copropriétaire indivis incomplet (nom et domicile).',
        );
      }
    }
  } else {
    final co = d.company!;
    if (empty(co.name)) block(FixTarget.company, 'Dénomination manquante.');
    if (empty(co.address) || empty(co.city)) {
      block(FixTarget.company, 'Siège social incomplet.');
    }
    if (co.capitalCents == null) {
      block(FixTarget.company, 'Capital social manquant.');
    }
    if (empty(co.rcsCity)) {
      block(FixTarget.company, 'Ville du RCS manquante.');
    }
    if (!RegExp(r'^\d{9}$').hasMatch(co.siren.replaceAll(' ', ''))) {
      block(
        FixTarget.company,
        'Numéro SIREN manquant ou invalide (9 chiffres).',
      );
    }
    if (empty(co.managerName) || empty(co.managerTitle)) {
      block(FixTarget.company, 'Représentant (nom et qualité) manquant.');
    }
    if (empty(co.managerAuthority)) {
      block(
        FixTarget.company,
        'Origine des pouvoirs du gérant manquante (ex. « article 15 des '
        'statuts »).',
      );
    }
    if (co.isSci && co.familyCompany == null) {
      block(
        FixTarget.company,
        'Indiquez si la SCI est familiale (associés tous parents ou alliés '
        "jusqu'au 4e degré).",
      );
    }
    if (co.isSci && co.familyCompany == false) {
      warn(
        FixTarget.company,
        'SCI non familiale : bail nu de 6 ans minimum, pas de congé pour '
        'reprise, caution personne physique interdite (sauf étudiant non '
        'boursier) — Visale reste possible.',
      );
    }
    if (co.kind.name == 'sciIr' && d.furnished) {
      warn(
        FixTarget.company,
        "SCI à l'IR qui loue en meublé : risque d'assujettissement à l'IS "
        '(activité commerciale). À vérifier avec votre comptable.',
      );
    }
  }
  if (!empty(c.agent)) {
    block(
      FixTarget.contract,
      'Bail conclu avec un mandataire : la rubrique « Honoraires de '
      'location » n’est pas gérée par l’application.',
    );
  }

  // --- Locataires ---
  if (d.tenants.isEmpty) block(FixTarget.lease, 'Aucun locataire.');
  for (final t in d.tenants) {
    if (empty(t.lastName) || empty(t.firstName) || empty(t.civility)) {
      block(
        FixTarget.tenant,
        'Civilité, prénom et nom de ${t.displayName} requis.',
        id: t.id,
      );
    }
    if (!empty(t.email) &&
        d.landlordEmails.contains(t.email.trim().toLowerCase())) {
      block(
        FixTarget.tenant,
        "L'e-mail de ${t.displayName} est celui du bailleur.",
        id: t.id,
      );
    }
  }

  // --- Logement ---
  if (d.building == null) {
    block(FixTarget.lot, "Le lot n'est rattaché à aucun immeuble.");
  }
  if (empty(p.address) || empty(p.postalCode) || empty(p.city)) {
    block(FixTarget.lot, 'Adresse du logement incomplète.');
  }
  if (bi.collective == null) {
    block(
      FixTarget.building,
      'Type d’habitat (collectif / individuel) manquant.',
    );
  }
  if (bi.collective == true && (empty(p.floor) || empty(p.door))) {
    block(
      FixTarget.lot,
      'Étage et porte du logement requis en immeuble collectif.',
    );
  }
  if (!RegExp(r'^\d{12}$').hasMatch(dw.fiscalId.replaceAll(' ', ''))) {
    block(
      FixTarget.lot,
      'Identifiant fiscal du logement manquant ou invalide (12 chiffres, '
      'sur impots.gouv › Gérer mes biens immobiliers ou l’avis de taxe '
      'foncière).',
    );
  }
  if (d.constructionPeriod.isEmpty) {
    block(FixTarget.building, 'Période de construction manquante.');
  }
  if (p.surface == null || p.surface! <= 0) {
    block(FixTarget.lot, 'Surface habitable manquante.');
  }
  if (p.rooms == null || p.rooms! <= 0) {
    block(FixTarget.lot, 'Nombre de pièces principales manquant.');
  }
  if (empty(p.otherParts)) {
    block(FixTarget.lot, 'Autres parties du logement manquantes$neant.');
  }
  if (empty(p.equipment)) {
    block(FixTarget.lot, "Éléments d'équipement du logement manquants.");
  }
  if (d.heatingMode.isEmpty) {
    block(FixTarget.lot, 'Chauffage : individuel ou collectif ?');
  } else if (d.heatingMode == 'collectif' && empty(dw.heatingSplit)) {
    block(
      FixTarget.lot,
      'Chauffage collectif : modalités de répartition de la consommation '
      'manquantes.',
    );
  }
  if (d.hotWaterMode.isEmpty) {
    block(FixTarget.lot, 'Eau chaude : individuelle ou collective ?');
  } else if (d.hotWaterMode == 'collective' && empty(dw.hotWaterSplit)) {
    block(
      FixTarget.lot,
      'Eau chaude collective : modalités de répartition de la consommation '
      'manquantes.',
    );
  }
  if (empty(p.privateAnnexes)) {
    block(FixTarget.lot, 'Locaux accessoires privatifs manquants$neant.');
  }
  if (empty(p.commonAreas)) {
    block(
      FixTarget.lot,
      'Locaux et équipements à usage commun manquants$neant.',
    );
  }
  if (empty(p.itAccess)) {
    block(
      FixTarget.lot,
      "Équipements d'accès aux technologies de l'information manquants"
      '$neant.',
    );
  }

  // Décence (surface / hauteur / volume).
  final s = p.surface;
  final h = dw.ceilingHeight;
  if (s != null && s > 0) {
    if (h != null) {
      final volumeOk = s * h >= LeaseRules.decentVolume;
      final roomOk =
          s >= LeaseRules.decentRoomSurface && h >= LeaseRules.decentHeight;
      if (!roomOk && !volumeOk) {
        block(
          FixTarget.lot,
          'Logement non décent : ni pièce de 9 m² sous 2,20 m, ni volume '
          'habitable de 20 m³.',
        );
      } else if (s < 12 || h < 2.3) {
        warn(FixTarget.lot, 'Surface ou hauteur proche des seuils de décence.');
      }
    } else if (s < 12) {
      warn(
        FixTarget.lot,
        'Petite surface : renseignez la hauteur sous plafond pour vérifier '
        'la décence (9 m² sous 2,20 m ou 20 m³).',
      );
    }
  }

  // DPE.
  final dpe = d.dpeClass;
  if (dpe.isEmpty) {
    block(FixTarget.lot, 'Classe énergie (DPE) manquante.');
  } else if (dpe == 'G') {
    block(
      FixTarget.lot,
      'DPE classé G : logement non décent depuis le 1er janvier 2025, '
      'nouvelle location impossible en l’état.',
    );
  } else if (dpe == 'F') {
    warn(
      FixTarget.lot,
      'DPE classé F : logement non décent à partir du 1er janvier 2028. '
      'Le loyer ne peut être ni révisé ni majoré.',
    );
  }
  if (dw.dpeDate == null || empty(dw.dpeNumber)) {
    block(FixTarget.lot, 'Date et numéro ADEME du DPE manquants.');
  } else {
    final dd = dw.dpeDate!;
    final DateTime expiry;
    if (dd.isBefore(LeaseRules.dpeInvalidBefore)) {
      expiry = dd; // jamais valide
    } else if (dd.isBefore(LeaseRules.dpeOldMethodUntil)) {
      expiry = LeaseRules.dpeOldMethodExpiry;
    } else {
      expiry = DateTime(
        dd.year + LeaseRules.dpeValidityYears,
        dd.month,
        dd.day,
      );
    }
    if (!sign.isBefore(expiry)) {
      block(
        FixTarget.lot,
        'DPE du ${Dates.day(dd)} périmé à la date de signature : faites '
        'réaliser un nouveau diagnostic.',
      );
    }
  }
  if (dw.energyCostMinEuros == null ||
      dw.energyCostMaxEuros == null ||
      dw.energyPriceYear == null) {
    block(
      FixTarget.lot,
      "Fourchette des dépenses annuelles d'énergie (DPE) et année de "
      'référence des prix manquantes.',
    );
  }

  // Meublé : inventaire et mobilier minimal.
  if (d.furnished) {
    final present = {
      for (final f in dw.furniture)
        if (f.minimal != null) f.minimal!,
    };
    final missing = MinimalFurniture.values.where((m) => !present.contains(m));
    if (missing.isNotEmpty) {
      block(
        FixTarget.lot,
        'Inventaire du mobilier incomplet (décret 2015-981), il manque : '
        '${missing.map((m) => m.label.toLowerCase()).join(' ; ')}.',
      );
    }
  }

  // Immeuble / commune.
  if (bi.tenseZone == null) {
    block(FixTarget.building, 'Indiquez si la commune est en zone tendue.');
  }
  if (bi.rentControl == null) {
    block(
      FixTarget.building,
      'Indiquez si la commune applique l’encadrement des loyers.',
    );
  } else if (bi.rentControl == true) {
    block(
      FixTarget.building,
      'Encadrement des loyers (loyer de référence) : non géré par '
      'l’application.',
    );
  }
  if (bi.rentalPermit == RentalPermit.unknown) {
    block(
      FixTarget.building,
      'Permis de louer : indiquez la formalité exigée par la commune '
      '(ou « aucune »).',
    );
  } else if (bi.rentalPermit != RentalPermit.none &&
      empty(bi.rentalPermitRef)) {
    warn(
      FixTarget.building,
      'Permis de louer exigé : numéro de l’autorisation ou du récépissé non '
      'renseigné.',
    );
  }
  if (bi.erpDate == null) {
    warn(
      FixTarget.building,
      'Date de l’état des risques (ERP) non renseignée.',
    );
  } else {
    final limit = DateTime(
      bi.erpDate!.year,
      bi.erpDate!.month + LeaseRules.erpValidityMonths,
      bi.erpDate!.day,
    );
    if (sign.isAfter(limit)) {
      warn(
        FixTarget.building,
        'État des risques du ${Dates.day(bi.erpDate!)} de plus de 6 mois : '
        'à refaire.',
      );
    }
  }

  // --- Durée ---
  final dur = d.durationMonths;
  if (d.furnished) {
    final student = dur == LeaseRules.studentMonths && d.allStudents;
    if (dur < LeaseRules.furnishedMonths && !student) {
      block(
        FixTarget.contract,
        'Durée de ${durationLabel(dur)} inférieure au minimum d’un an '
        '(9 mois seulement si tous les locataires sont étudiants).',
      );
    }
  } else if (dur < d.minDurationMonths) {
    final reducedOk =
        d.personal &&
        dur >= LeaseRules.reducedMinMonths &&
        !empty(c.reducedDurationEvent);
    if (!reducedOk) {
      block(
        FixTarget.contract,
        'Durée de ${durationLabel(dur)} inférieure au minimum de '
        '${durationLabel(d.minDurationMonths)}'
        '${d.personal ? ' (durée réduite d’un an au moins possible seulement '
                  'avec un événement précis justifiant la reprise)' : ''}.',
      );
    }
  }

  // --- Conditions financières ---
  if (lease.rentCents <= 0) block(FixTarget.lease, 'Loyer manquant.');
  if (c.previousTenantRecent == null) {
    block(
      FixTarget.contract,
      'Indiquez si le précédent locataire est parti il y a moins de '
      '18 mois.',
    );
  } else if (c.previousTenantRecent == true &&
      (lease.previousRentCents == null ||
          c.previousRentPaidDate == null ||
          c.previousRentRevisionDate == null)) {
    block(
      FixTarget.contract,
      'Dernier loyer du précédent locataire : montant, date de versement et '
      'date de dernière révision requis.',
    );
  }
  if (d.revisionApplies) {
    if (empty(lease.irlQuarter) || lease.irlValue == null) {
      block(
        FixTarget.contract,
        'Révision du loyer : trimestre et valeur de l’IRL de référence '
        'requis.',
      );
    }
  } else if (!d.revisionForbidden) {
    warn(
      FixTarget.contract,
      'Sans révision prévue, le loyer ne pourra pas être révisé pendant le '
      'bail. Est-ce voulu ?',
    );
  }
  if (lease.chargesFlat && !d.furnished && !d.colocation) {
    block(
      FixTarget.contract,
      'Bail nu : les charges au forfait ne sont permises qu’en colocation.',
    );
  }
  if (empty(lease.paymentMethod)) {
    block(FixTarget.contract, 'Mode de paiement manquant (ex. virement).');
  } else if (forbiddenClausesIn(lease.paymentMethod).isNotEmpty) {
    warn(
      FixTarget.contract,
      'Le prélèvement automatique ne peut pas être imposé au locataire : '
      'il doit l’avoir choisi.',
    );
  }
  if (empty(lease.worksDescription)) {
    block(
      FixTarget.contract,
      'Travaux depuis le dernier contrat manquants$neant.',
    );
  }
  if (lease.depositCents > d.depositCapCents) {
    block(
      FixTarget.lease,
      'Dépôt de garantie de ${Money.format(lease.depositCents)} supérieur au '
      'plafond de ${Money.format(d.depositCapCents)} '
      '(${d.furnished ? 'deux mois' : 'un mois'} de loyer hors charges).',
    );
  }

  // --- Garanties ---
  if (c.guarantee == GuaranteeType.person) {
    final studentNoGrant =
        d.allStudents && d.tenants.every((t) => !t.scholarship);
    if (!d.threeYearLandlord && !studentNoGrant) {
      block(
        FixTarget.contract,
        'Une SCI non familiale (personne morale) ne peut pas exiger de '
        'caution personne physique, sauf locataire étudiant non boursier. '
        'Visale reste possible.',
      );
    }
    if (c.gli && !d.allStudents) {
      block(
        FixTarget.contract,
        'Assurance loyers impayés souscrite : caution personne physique '
        'interdite (sauf locataire étudiant ou apprenti).',
      );
    }
    if (empty(c.guarantorName) ||
        empty(c.guarantorAddress) ||
        c.guarantorMaxCents == null ||
        (!c.guarantorOpenEnded && empty(c.guarantorDuration))) {
      block(
        FixTarget.contract,
        'Caution : identité, adresse, montant maximal garanti et durée '
        'requis.',
      );
    }
  }

  // --- Signature et conditions particulières ---
  if (empty(c.signPlace)) {
    block(FixTarget.contract, 'Lieu de signature manquant.');
  }
  if (c.signDate == null) {
    block(FixTarget.contract, 'Date de signature manquante.');
  }
  for (final why in forbiddenClausesIn(lease.specialConditions)) {
    warn(
      FixTarget.contract,
      'Conditions particulières : clause peut-être interdite ($why). '
      'Vérifiez la rédaction.',
    );
  }
  return issues;
}

/// Pièce à joindre au bail, pour la liste de contrôle du bailleur.
class AnnexItem {
  const AnnexItem(
    this.key,
    this.label, {
    this.detail = '',
    this.inLease = true,
  });
  final String key;
  final String label;
  final String detail;

  /// Listée dans la rubrique XI du contrat (sinon pièce à remettre à part).
  final bool inLease;
}

/// Pièces à joindre selon la situation (spécification §5).
List<AnnexItem> annexChecklist(LeaseDocData d) {
  final bi = d.buildingInfo;
  final dw = d.dwelling;
  final c = d.lease.contract;
  return [
    if (d.building?.coOwnership == true)
      const AnnexItem(
        'reglement',
        'Extrait du règlement de copropriété',
        detail:
            'destination de l’immeuble, jouissance et usage des parties '
            'privatives et communes, quote-part du lot dans chaque catégorie '
            'de charges',
      ),
    AnnexItem(
      'dpe',
      'Diagnostic de performance énergétique',
      detail: dw.dpeNumber.isEmpty ? '' : 'n° ADEME ${dw.dpeNumber}',
    ),
    if (d.builtBefore1949)
      const AnnexItem(
        'plomb',
        "Constat de risque d'exposition au plomb (CREP)",
        detail: 'immeuble construit avant le 1er janvier 1949',
      ),
    if (d.maybeBuiltBefore1997 && bi.collective != false)
      const AnnexItem(
        'amiante',
        'État mentionnant la présence ou l’absence d’amiante (parties '
            'privatives)',
        detail: 'permis de construire antérieur au 1er juillet 1997',
      ),
    if (dw.electricityOver15Years != false)
      AnnexItem(
        'electricite',
        "État de l'installation intérieure d'électricité",
        detail: dw.electricityOver15Years == true
            ? 'installation de plus de 15 ans (valable 6 ans)'
            : 'si l’installation a plus de 15 ans (âge non renseigné)',
      ),
    if (dw.gas == GasInstallation.old || dw.gas == GasInstallation.unknown)
      AnnexItem(
        'gaz',
        "État de l'installation intérieure de gaz",
        detail: dw.gas == GasInstallation.old
            ? 'installation de plus de 15 ans (valable 6 ans)'
            : 'si une installation de gaz de plus de 15 ans existe',
      ),
    AnnexItem(
      'erp',
      'État des risques (ERP)',
      detail: bi.erpDate == null
          ? 'daté de moins de 6 mois'
          : 'du ${Dates.day(bi.erpDate!)}, valable 6 mois',
    ),
    if (bi.noiseZone)
      const AnnexItem(
        'bruit',
        "Information sur la zone d'exposition au bruit d'un aérodrome",
      ),
    const AnnexItem(
      'notice',
      "Notice d'information relative aux droits et obligations des "
          'locataires et des bailleurs',
      detail: 'arrêté du 29 mai 2015 (modèle officiel sur service-public.fr)',
    ),
    AnnexItem(
      'edl',
      d.furnished
          ? 'État des lieux, inventaire et état détaillé du mobilier'
          : 'État des lieux',
      detail: 'établi lors de la remise des clés',
    ),
    if (bi.rentalPermit == RentalPermit.authorization ||
        bi.rentalPermit == RentalPermit.declaration)
      AnnexItem(
        'permis',
        bi.rentalPermit == RentalPermit.authorization
            ? 'Autorisation préalable de mise en location'
            : 'Récépissé de la déclaration de mise en location',
        detail: bi.rentalPermitRef,
      ),
    if (c.guarantee == GuaranteeType.person)
      const AnnexItem(
        'caution',
        'Acte de cautionnement signé par la caution',
        inLease: false,
      ),
    if (c.guarantee == GuaranteeType.visale ||
        c.guarantee == GuaranteeType.organization)
      AnnexItem(
        'garantie',
        c.guarantee == GuaranteeType.visale
            ? 'Visa Visale du locataire'
            : 'Attestation de l’organisme de cautionnement',
        inLease: false,
      ),
    const AnnexItem(
      'assurance',
      "Attestation d'assurance des risques locatifs",
      detail: 'fournie par le locataire',
      inLease: false,
    ),
  ];
}
