import '../../../core/format.dart';
import '../../parametres/models/landlord_settings.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/models/lease_info.dart';
import '../../patrimoine/models/property.dart';
import '../../societes/models/company.dart';
import '../models/lease.dart';
import '../models/lease_contract.dart';
import '../models/tenant.dart';
import 'irl.dart';

/// Règles réglementaires du contrat de bail, réunies ici plutôt que
/// dispersées dans le code (à mettre à jour quand la loi change).
abstract final class LeaseRules {
  /// Version du contrat type appliquée, imprimée en pied de page.
  static const contractTypeVersion =
      'Contrat type : décret n° 2015-587 du 29 mai 2015 modifié en dernier '
      'lieu par le décret n° 2026-596 du 6 juillet 2026';

  // Durées minimales (mois).
  static const unfurnishedPersonMonths = 36;
  static const unfurnishedCompanyMonths = 72;
  static const furnishedMonths = 12;
  static const studentMonths = 9;
  static const reducedMinMonths = 12;

  // Dépôt de garantie maximal, en mois de loyer hors charges.
  static const unfurnishedDepositMonths = 1;
  static const furnishedDepositMonths = 2;

  /// Départ du précédent locataire en deçà duquel son loyer doit figurer.
  static const previousTenantMonths = 18;

  // Diagnostic de performance énergétique.
  static final dpeInvalidBefore = DateTime(2018);
  static final dpeOldMethodUntil = DateTime(2021, 7);
  static final dpeOldMethodExpiry = DateTime(2025);
  static const dpeValidityYears = 10;

  /// État des risques : moins de 6 mois à la signature.
  static const erpValidityMonths = 6;

  // Décence : une pièce principale d'au moins 9 m² et 2,20 m sous
  // plafond, ou un volume habitable d'au moins 20 m³.
  static const decentRoomSurface = 9.0;
  static const decentHeight = 2.20;
  static const decentVolume = 20.0;
}

/// Bailleur tel qu'il apparaît au contrat.
class LandlordParty {
  const LandlordParty({
    required this.lines,
    required this.signatureTitle,
    required this.signatureName,
  });

  /// Lignes « libellé : valeur » de la désignation des parties.
  final List<(String, String)> lines;
  final String signatureTitle;
  final String signatureName;
}

/// Tout ce qu'il faut pour rédiger le contrat de bail et le contrôler.
class LeaseDocData {
  const LeaseDocData({
    required this.lease,
    required this.property,
    required this.tenants,
    required this.landlord,
    this.building,
    this.company,
    this.notice = '',
    this.previousLease,
  });

  final Lease lease;
  final Property property;
  final Building? building;

  /// Propriétaire de l'immeuble : une société, ou la fiche « Nom propre »
  /// (le bailleur est alors la personne qui y est renseignée).
  final Company? company;
  final LandlordSettings landlord;
  final List<Tenant> tenants;

  /// Texte officiel de la notice d'information (arrêté du 29 mai 2015),
  /// lu dans `assets/lease/` ; joint à la fin du bail.
  final String notice;

  /// Bail précédent du même lot enregistré dans l'application (le dernier
  /// commencé avant celui-ci), pour proposer le dernier loyer du précédent
  /// locataire.
  final Lease? previousLease;

  /// Fin du bail précédent : sa date de fin, à défaut la veille de l'entrée
  /// du locataire actuel.
  DateTime? get previousLeaseEnd {
    final prev = previousLease;
    if (prev == null) return null;
    return prev.endDate ??
        DateTime(
          lease.startDate.year,
          lease.startDate.month,
          lease.startDate.day - 1,
        );
  }

  /// Le précédent locataire est-il parti moins de 18 mois avant l'entrée du
  /// nouveau ? null si aucun bail précédent n'est enregistré.
  bool? get previousTenantRecentSuggestion {
    final end = previousLeaseEnd;
    if (end == null) return null;
    final limit = DateTime(
      lease.startDate.year,
      lease.startDate.month - 18,
      lease.startDate.day,
    );
    return !end.isBefore(limit);
  }

  /// Champs facultatifs au sens du contrat type pour lesquels « Néant » est
  /// imprimé faute d'information (libellés pour l'avertissement).
  List<String> get neantDefaults => [
    if (property.otherParts.trim().isEmpty) 'autres parties du logement',
    if (property.privateAnnexes.trim().isEmpty) 'locaux accessoires privatifs',
    if (property.commonAreas.trim().isEmpty) 'locaux à usage commun',
    if (property.itAccess.trim().isEmpty)
      'accès aux technologies de l’information',
    if (lease.worksDescription.trim().isEmpty)
      'travaux depuis le dernier contrat',
  ];

  /// La notice contient du texte (pas seulement les commentaires « // »
  /// du fichier).
  bool get hasNotice => notice
      .split('\n')
      .any((l) => l.trim().isNotEmpty && !l.trimLeft().startsWith('//'));

  DwellingInfo get dwelling => property.leaseInfo;
  BuildingLeaseInfo get buildingInfo =>
      building?.leaseInfo ?? const BuildingLeaseInfo();

  bool get furnished => property.furnished;

  /// Bailleur personne physique (nom propre).
  bool get personal => company == null || company!.isPersonal;

  /// SCI constituée exclusivement entre parents et alliés jusqu'au 4e degré.
  bool get familySci =>
      !personal && company!.isSci && company!.familyCompany == true;

  /// Bailleur soumis à la durée de 3 ans (personne physique ou SCI
  /// familiale) ; sinon 6 ans.
  bool get threeYearLandlord => personal || familySci;

  bool get colocation => tenants.length > 1;

  bool get allStudents => tenants.isNotEmpty && tenants.every((t) => t.student);

  /// Durée minimale légale du régime.
  int get minDurationMonths {
    if (furnished) return LeaseRules.furnishedMonths;
    return threeYearLandlord
        ? LeaseRules.unfurnishedPersonMonths
        : LeaseRules.unfurnishedCompanyMonths;
  }

  int get durationMonths => lease.durationMonths ?? minDurationMonths;

  /// Bail meublé étudiant de 9 mois (sans reconduction tacite).
  bool get studentLease =>
      furnished && allStudents && durationMonths == LeaseRules.studentMonths;

  /// Bail nu de durée réduite (événement précis, bailleur personne
  /// physique).
  bool get reducedLease =>
      !furnished &&
      personal &&
      durationMonths < LeaseRules.unfurnishedPersonMonths &&
      lease.contract.reducedDurationEvent.trim().isNotEmpty;

  int get depositCapCents =>
      lease.rentCents *
      (furnished
          ? LeaseRules.furnishedDepositMonths
          : LeaseRules.unfurnishedDepositMonths);

  /// Classe DPE normalisée (A à G, vide si inconnue).
  String get dpeClass {
    final c = property.energyClass.trim().toUpperCase();
    return RegExp(r'^[A-G]$').hasMatch(c) ? c : '';
  }

  /// Révision du loyer interdite (logement classé F ou G).
  bool get revisionForbidden => dpeClass == 'F' || dpeClass == 'G';

  bool get revisionApplies => lease.contract.rentRevision && !revisionForbidden;

  /// « individuel » / « collectif » (vide si non renseigné).
  static String normalizeMode(String raw, {bool feminine = false}) {
    final v = raw.trim().toLowerCase();
    if (v.startsWith('indiv')) return feminine ? 'individuelle' : 'individuel';
    if (v.startsWith('coll')) return feminine ? 'collective' : 'collectif';
    return '';
  }

  String get heatingMode => normalizeMode(property.heating);
  String get hotWaterMode => normalizeMode(property.hotWater, feminine: true);

  /// Période de construction selon la liste du contrat type.
  String get constructionPeriod {
    final y = building?.constructionYear;
    if (y != null) {
      if (y < 1949) return constructionPeriods[0];
      if (y <= 1974) return constructionPeriods[1];
      if (y <= 1989) return constructionPeriods[2];
      if (y <= 2005) return constructionPeriods[3];
      return constructionPeriods[4];
    }
    return buildingInfo.constructionPeriod;
  }

  bool get builtBefore1949 => constructionPeriod == constructionPeriods.first;

  /// Permis de construire antérieur au 1er juillet 1997 (amiante) : certain,
  /// ou possible si seule la période « 1989 à 2005 » est connue.
  bool get maybeBuiltBefore1997 {
    final y = building?.constructionYear;
    if (y != null) return y <= 1997;
    return constructionPeriod.isNotEmpty &&
        constructionPeriod != constructionPeriods.last;
  }

  DateTime get signDate => lease.contract.signDate ?? DateTime.now();

  /// Prise d'effet antérieure à la signature (bail régularisé a posteriori).
  bool get backdated {
    final s = signDate;
    return lease.startDate.isBefore(DateTime(s.year, s.month, s.day));
  }

  /// Dernier trimestre de l'IRL publié par l'INSEE à la signature (proposé
  /// par défaut).
  IrlQuarter get suggestedIrlQuarter => IrlQuarter.latestPublished(signDate);

  /// Éléments d'équipement du logement : cases cochées puis texte libre.
  String get equipmentText => [
    for (final e in dwelling.equipmentItems) e.label,
    if (property.equipment.trim().isNotEmpty) property.equipment.trim(),
  ].join(', ');

  /// Mobilier de la liste minimale (décret 2015-981) présent dans
  /// l'inventaire. Lu aujourd'hui sur le lot ; à brancher sur le futur
  /// module inventaire / état des lieux.
  Set<MinimalFurniture> get minimalFurniturePresent => {
    for (final f in dwelling.furniture)
      if (f.minimal != null) f.minimal!,
  };

  /// Diagnostics gaz / électricité exigés (installation de plus de 15 ans
  /// à la signature ; null = non renseigné).
  bool? get gasDiagnosticRequired => dwelling.gasOver15(signDate);
  bool? get electricityDiagnosticRequired =>
      dwelling.electricityOver15(signDate);

  /// Désignation du ou des bailleurs.
  List<LandlordParty> get landlords {
    if (personal) {
      final l =
          company ?? Company(id: '', name: '', kind: CompanyKind.personal);
      final info = buildingInfo;
      final mandate = info.coLandlordsMandate && info.coLandlords.isNotEmpty;
      final main = LandlordParty(
        lines: [
          ('Nom et prénom', l.landlordName),
          ('Domicile', l.fullAddress),
          ('Qualité', 'personne physique'),
          if (mandate)
            (
              'Agissant',
              'tant en son nom personnel qu’au nom et pour le compte de '
                  '${info.coLandlords.map((c) => c.name).join(', ')}, '
                  'propriétaire(s) indivis, en vertu d’un mandat écrit',
            ),
          if (l.phone.trim().isNotEmpty) ('Téléphone portable', l.phone.trim()),
          if (l.email.trim().isNotEmpty)
            ('Adresse électronique', l.email.trim()),
        ],
        signatureTitle: 'Le bailleur',
        signatureName: l.landlordName,
      );
      return [
        main,
        if (!mandate)
          for (final c in info.coLandlords)
            LandlordParty(
              lines: [
                ('Nom et prénom', c.name.trim()),
                ('Domicile', c.address.trim()),
                ('Qualité', 'personne physique'),
              ],
              signatureTitle: 'Le bailleur',
              signatureName: c.name.trim(),
            ),
      ];
    }
    final c = company!;
    final form = switch (c.kind) {
      CompanyKind.sciIr || CompanyKind.sciIs => 'société civile immobilière',
      CompanyKind.sarlFamille => 'société à responsabilité limitée',
      _ => 'société',
    };
    final quality = c.isSci
        ? (c.familyCompany == true
              ? 'personne morale – société civile constituée exclusivement '
                    'entre parents et alliés jusqu’au quatrième degré inclus '
                    '(SCI familiale)'
              : 'personne morale – société civile non constituée '
                    'exclusivement entre parents et alliés jusqu’au '
                    'quatrième degré inclus')
        : 'personne morale';
    final capital = c.capitalCents == null
        ? ''
        : ' au capital de ${Money.format(c.capitalCents!)}';
    final rcs = c.siren.trim().isEmpty
        ? ''
        : ', immatriculée au registre du commerce et des sociétés de '
              '${c.rcsCity.trim()} sous le numéro ${_siren(c.siren)}';
    final email = c.email.trim().isNotEmpty ? c.email.trim() : '';
    return [
      LandlordParty(
        lines: [
          ('Dénomination', '${c.name.trim()}, $form$capital$rcs'),
          ('Siège social', c.fullAddress),
          ('Qualité', quality),
          (
            'Représentée par',
            '${c.managerName.trim()}, ${c.managerTitle.trim()}, en vertu des '
                'pouvoirs qu’il tient de ${c.managerAuthority.trim()}',
          ),
          if (c.phone.trim().isNotEmpty) ('Téléphone portable', c.phone.trim()),
          if (email.isNotEmpty) ('Adresse électronique', email),
        ],
        signatureTitle: 'Le bailleur',
        signatureName:
            'Pour ${c.name.trim()}, son ${c.managerTitle.trim()} '
            '${c.managerName.trim()}',
      ),
    ];
  }

  static String _siren(String s) {
    final d = s.replaceAll(RegExp(r'\s'), '');
    if (d.length != 9) return s.trim();
    return '${d.substring(0, 3)} ${d.substring(3, 6)} ${d.substring(6)}';
  }

  /// Nombre d'exemplaires originaux : un par partie (et un pour la caution).
  int get copies =>
      landlords.length +
      tenants.length +
      (lease.contract.guarantee == GuaranteeType.person ? 1 : 0);

  /// Adresses électroniques du bailleur (contrôle : jamais celle d'un
  /// locataire).
  Set<String> get landlordEmails => {
    if (landlord.email.trim().isNotEmpty) landlord.email.trim().toLowerCase(),
    if (company != null && company!.email.trim().isNotEmpty)
      company!.email.trim().toLowerCase(),
  };

  /// Montant de la première échéance, au prorata si l'entrée a lieu en
  /// cours de mois.
  int get firstPaymentCents =>
      lease.totalForMonth(lease.startDate.year, lease.startDate.month);

  bool get firstMonthProrated =>
      lease.isProrated(lease.startDate.year, lease.startDate.month);

  String get fileStem {
    String clean(String s) => s.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    final who = tenants.isEmpty ? '' : '_${clean(tenants.first.lastName)}';
    return 'Bail_${clean(property.name)}$who';
  }
}

/// « 3 ans », « 9 mois »…
String durationLabel(int months) {
  if (months % 12 == 0) {
    final y = months ~/ 12;
    return '$y an${y > 1 ? 's' : ''}';
  }
  return '$months mois';
}
