import '../../../core/format.dart';

/// Mobilier minimal d'un logement meublé (décret n° 2015-981 du
/// 31 juillet 2015). Il doit figurer en entier dans l'inventaire.
enum MinimalFurniture {
  bedding('Literie comprenant couette ou couverture'),
  blackout(
    "Dispositif d'occultation des fenêtres dans les pièces destinées à "
    'être utilisées comme chambre à coucher',
  ),
  hob('Plaques de cuisson'),
  oven('Four ou four à micro-ondes'),
  fridge(
    'Réfrigérateur et congélateur, ou réfrigérateur doté d’un compartiment '
    'de congélation à −6 °C maximum',
  ),
  dishes('Vaisselle nécessaire à la prise des repas'),
  utensils('Ustensiles de cuisine'),
  tableChairs('Table et sièges'),
  shelves('Étagères de rangement'),
  lights('Luminaires'),
  cleaning(
    "Matériel d'entretien ménager adapté aux caractéristiques du logement",
  );

  const MinimalFurniture(this.label);
  final String label;

  static MinimalFurniture? fromName(Object? name) =>
      MinimalFurniture.values.where((m) => m.name == name).firstOrNull;
}

/// Une ligne de l'inventaire du mobilier.
class FurnitureItem {
  const FurnitureItem({
    this.minimal,
    required this.label,
    this.quantity = 1,
    this.condition = '',
  });

  /// Élément de la liste minimale auquel la ligne correspond (null = autre).
  final MinimalFurniture? minimal;
  final String label;
  final int quantity;

  /// État saisi avant les états des lieux : proposé au premier d'entre eux.
  final String condition;

  Map<String, Object?> toJson() => {
    'minimal': minimal?.name,
    'label': label,
    'quantity': quantity,
    'condition': condition,
  };

  factory FurnitureItem.fromJson(Map<String, Object?> json) => FurnitureItem(
    minimal: MinimalFurniture.fromName(json['minimal']),
    label: json['label'] as String? ?? '',
    quantity: (json['quantity'] as num?)?.toInt() ?? 1,
    condition: json['condition'] as String? ?? '',
  );
}

/// Installation intérieure de gaz. Avec l'année d'installation
/// ([DwellingInfo.gasInstallationYear]), l'âge se calcule à la signature ;
/// [recent] / [old] servent quand l'année est inconnue.
enum GasInstallation {
  unknown('Non renseigné'),
  none('Pas de gaz'),
  present('Gaz, âge non renseigné'),
  recent('Gaz, installation de moins de 15 ans'),
  old('Gaz, installation de plus de 15 ans');

  const GasInstallation(this.label);
  final String label;

  static GasInstallation fromName(Object? name) => GasInstallation.values
      .firstWhere((g) => g.name == name, orElse: () => GasInstallation.unknown);
}

/// Âge au-delà duquel une installation intérieure de gaz ou d'électricité
/// doit faire l'objet d'un diagnostic annexé au bail.
const installationDiagnosticYears = 15;

/// Installation de plus de 15 ans à la date [at], d'après son année ou, à
/// défaut, l'âge déclaré. Avec la seule année, l'installation de l'année
/// « limite » est comptée comme ancienne (le diagnostic est alors exigé).
bool? installationOver15({required DateTime at, int? year, bool? declaredOld}) {
  if (year != null) return at.year - year >= installationDiagnosticYears;
  return declaredOld;
}

/// Élément d'équipement du logement (rubrique II.A du contrat type).
enum DwellingEquipment {
  kitchen('cuisine équipée', EquipmentGroup.kitchen),
  kitchenette('coin cuisine (kitchenette) équipé', EquipmentGroup.kitchen),
  kitchenUnequipped(
    'cuisine non équipée (arrivées et évacuations d’eau, alimentation des '
    'appareils de cuisson)',
    EquipmentGroup.kitchen,
  ),
  showerRoom('salle d’eau avec douche', EquipmentGroup.sanitary),
  bathroom('salle de bains avec baignoire', EquipmentGroup.sanitary),
  separateWc('WC séparés', EquipmentGroup.sanitary),
  wcInBathroom('WC dans la salle d’eau', EquipmentGroup.sanitary),
  washingMachine('branchement pour lave-linge', EquipmentGroup.other),
  dishwasher('branchement pour lave-vaisselle', EquipmentGroup.other),
  wardrobes('placards intégrés', EquipmentGroup.other),
  ventilation('ventilation mécanique contrôlée (VMC)', EquipmentGroup.other),
  doubleGlazing('double vitrage', EquipmentGroup.other),
  intercom('interphone ou visiophone', EquipmentGroup.other);

  const DwellingEquipment(this.label, this.group);
  final String label;
  final EquipmentGroup group;

  static DwellingEquipment? fromName(Object? name) =>
      DwellingEquipment.values.where((e) => e.name == name).firstOrNull;
}

enum EquipmentGroup {
  kitchen('Cuisine'),
  sanitary('Sanitaires'),
  other('Autres');

  const EquipmentGroup(this.label);
  final String label;
}

/// Modalités de répartition de la consommation d'un chauffage ou d'une
/// eau chaude collectifs : choix proposés (sinon texte libre d'au moins
/// [customSplitMinLength] caractères).
const heatingSplitOptions = [
  'selon les tantièmes de chauffage du règlement de copropriété',
  'selon les compteurs ou répartiteurs individuels de frais de chauffage',
  'selon la surface habitable du logement',
];
const hotWaterSplitOptions = [
  'selon les tantièmes d’eau chaude du règlement de copropriété',
  'selon le compteur individuel d’eau chaude du logement',
  'selon la surface habitable du logement',
];
const customSplitMinLength = 20;

/// Modalité de répartition acceptable : un choix de la liste, ou un texte
/// libre assez précis (« répartition » seul ne dit rien).
bool splitIsValid(String value, List<String> options) {
  final v = value.trim();
  return options.contains(v) || v.length >= customSplitMinLength;
}

/// Informations du lot propres au contrat de bail (clé JSON `leaseInfo`
/// de [Property]). Complète les champs historiques du lot (étage, porte,
/// chauffage, DPE…).
class DwellingInfo {
  const DwellingInfo({
    this.fiscalId = '',
    this.buildingPart = '',
    this.staircase = '',
    this.heatingSplit = '',
    this.hotWaterSplit = '',
    this.dpeDate,
    this.dpeNumber = '',
    this.energyCostMinEuros,
    this.energyCostMaxEuros,
    this.energyPriceYear,
    this.ceilingHeight,
    this.electricityOver15Years,
    this.electricityInstallationYear,
    this.gas = GasInstallation.unknown,
    this.gasInstallationYear,
    this.equipmentItems = const [],
    this.furniture = const [],
  });

  /// Identifiant fiscal du logement (12 chiffres, impots.gouv ou avis de
  /// taxe foncière).
  final String fiscalId;

  /// Bâtiment et escalier (localisation précise).
  final String buildingPart;
  final String staircase;

  /// Modalités de répartition de la consommation si chauffage / eau chaude
  /// collectifs.
  final String heatingSplit;
  final String hotWaterSplit;

  /// DPE : date d'établissement et numéro ADEME.
  final DateTime? dpeDate;
  final String dpeNumber;

  /// Dépenses annuelles d'énergie estimées par le DPE (€/an) et année de
  /// référence des prix de l'énergie.
  final int? energyCostMinEuros;
  final int? energyCostMaxEuros;
  final int? energyPriceYear;

  /// Hauteur sous plafond (m), pour le contrôle de décence.
  final double? ceilingHeight;

  /// Installation électrique de plus de 15 ans (null = non renseigné),
  /// quand l'année d'installation est inconnue.
  final bool? electricityOver15Years;
  final int? electricityInstallationYear;
  final GasInstallation gas;
  final int? gasInstallationYear;

  /// Éléments d'équipement cochés (le texte libre du lot `equipment`
  /// complète la liste).
  final List<DwellingEquipment> equipmentItems;

  /// Mêmes informations avec un autre inventaire du mobilier.
  DwellingInfo withFurniture(List<FurnitureItem> furniture) =>
      DwellingInfo.fromJson({
        ...toJson(),
        'furniture': [for (final f in furniture) f.toJson()],
      });

  /// Installation de gaz : oui / non / null (non renseigné).
  bool? get hasGas => switch (gas) {
    GasInstallation.unknown => null,
    GasInstallation.none => false,
    _ => true,
  };

  /// Installation de gaz de plus de 15 ans à la date donnée (null =
  /// inconnu).
  bool? gasOver15(DateTime at) {
    final has = hasGas;
    if (has != true) return has;
    return installationOver15(
      at: at,
      year: gasInstallationYear,
      declaredOld: switch (gas) {
        GasInstallation.old => true,
        GasInstallation.recent => false,
        _ => null,
      },
    );
  }

  /// Installation électrique de plus de 15 ans à la date donnée (null =
  /// inconnu).
  bool? electricityOver15(DateTime at) => installationOver15(
    at: at,
    year: electricityInstallationYear,
    declaredOld: electricityOver15Years,
  );

  /// Inventaire du mobilier (logement meublé).
  final List<FurnitureItem> furniture;

  Map<String, Object?> toJson() => {
    'fiscalId': fiscalId,
    'buildingPart': buildingPart,
    'staircase': staircase,
    'heatingSplit': heatingSplit,
    'hotWaterSplit': hotWaterSplit,
    'dpeDate': dpeDate == null ? null : Dates.isoDate(dpeDate!),
    'dpeNumber': dpeNumber,
    'energyCostMinEuros': energyCostMinEuros,
    'energyCostMaxEuros': energyCostMaxEuros,
    'energyPriceYear': energyPriceYear,
    'ceilingHeight': ceilingHeight,
    'electricityOver15Years': electricityOver15Years,
    'electricityInstallationYear': electricityInstallationYear,
    'gas': gas.name,
    'gasInstallationYear': gasInstallationYear,
    'equipmentItems': [for (final e in equipmentItems) e.name],
    'furniture': [for (final f in furniture) f.toJson()],
  };

  factory DwellingInfo.fromJson(Object? raw) {
    if (raw is! Map) return const DwellingInfo();
    final json = raw.cast<String, Object?>();
    return DwellingInfo(
      fiscalId: json['fiscalId'] as String? ?? '',
      buildingPart: json['buildingPart'] as String? ?? '',
      staircase: json['staircase'] as String? ?? '',
      heatingSplit: json['heatingSplit'] as String? ?? '',
      hotWaterSplit: json['hotWaterSplit'] as String? ?? '',
      dpeDate: Dates.tryParseIso(json['dpeDate']),
      dpeNumber: json['dpeNumber'] as String? ?? '',
      energyCostMinEuros: (json['energyCostMinEuros'] as num?)?.toInt(),
      energyCostMaxEuros: (json['energyCostMaxEuros'] as num?)?.toInt(),
      energyPriceYear: (json['energyPriceYear'] as num?)?.toInt(),
      ceilingHeight: (json['ceilingHeight'] as num?)?.toDouble(),
      electricityOver15Years: json['electricityOver15Years'] as bool?,
      electricityInstallationYear: (json['electricityInstallationYear'] as num?)
          ?.toInt(),
      gas: GasInstallation.fromName(json['gas']),
      gasInstallationYear: (json['gasInstallationYear'] as num?)?.toInt(),
      equipmentItems: [
        for (final e in (json['equipmentItems'] as List?) ?? const [])
          ?DwellingEquipment.fromName(e),
      ],
      furniture: [
        for (final f in (json['furniture'] as List?) ?? const [])
          if (f is Map) FurnitureItem.fromJson(f.cast<String, Object?>()),
      ],
    );
  }
}

/// Autorisation de mise en location (« permis de louer ») exigée par la
/// commune.
enum RentalPermit {
  unknown('Non renseigné'),
  none('Aucune formalité'),
  declaration('Déclaration de mise en location'),
  authorization('Autorisation préalable de mise en location');

  const RentalPermit(this.label);
  final String label;

  static RentalPermit fromName(Object? name) => RentalPermit.values.firstWhere(
    (r) => r.name == name,
    orElse: () => RentalPermit.unknown,
  );
}

/// Autre propriétaire (couple, indivision) d'un immeuble détenu en nom
/// propre : il est bailleur aux côtés de la personne des Paramètres.
class CoLandlord {
  const CoLandlord({required this.name, this.address = ''});

  /// Civilité, prénom et nom (« Mme Claire Martin »).
  final String name;

  /// Domicile.
  final String address;

  Map<String, Object?> toJson() => {'name': name, 'address': address};

  factory CoLandlord.fromJson(Map<String, Object?> json) => CoLandlord(
    name: json['name'] as String? ?? '',
    address: json['address'] as String? ?? '',
  );
}

/// Période de construction, telle que listée par le contrat type.
const constructionPeriods = [
  'avant 1949',
  'de 1949 à 1974',
  'de 1975 à 1989',
  'de 1989 à 2005',
  'depuis 2005',
];

/// Informations de l'immeuble propres au contrat de bail (clé JSON
/// `leaseInfo` de Building).
class BuildingLeaseInfo {
  const BuildingLeaseInfo({
    this.collective,
    this.constructionPeriod = '',
    this.tenseZone,
    this.rentControl,
    this.rentalPermit = RentalPermit.unknown,
    this.rentalPermitRef = '',
    this.mainResidenceEasement = false,
    this.noiseZone = false,
    this.erpDate,
    this.coLandlords = const [],
    this.coLandlordsMandate = false,
  });

  /// Immeuble collectif (true) ou habitat individuel (false).
  final bool? collective;

  /// Période de construction, si l'année exacte est inconnue.
  final String constructionPeriod;

  /// Commune en zone tendue (décret « évolution des loyers à la
  /// relocation »).
  final bool? tenseZone;

  /// Commune soumise à l'encadrement des loyers (loyer de référence).
  final bool? rentControl;
  final RentalPermit rentalPermit;

  /// N° du récépissé de déclaration ou de l'autorisation.
  final String rentalPermitRef;

  /// Servitude de résidence principale (art. L. 151-14-1 du code de
  /// l'urbanisme).
  final bool mainResidenceEasement;

  /// Zone d'un plan d'exposition au bruit d'aérodrome.
  final bool noiseZone;

  /// Date de l'état des risques (ERP), valable 6 mois.
  final DateTime? erpDate;

  /// En nom propre : les autres propriétaires (couple, indivision).
  final List<CoLandlord> coLandlords;

  /// Les autres propriétaires ont donné un mandat écrit : seule la
  /// personne des Paramètres signe.
  final bool coLandlordsMandate;

  Map<String, Object?> toJson() => {
    'collective': collective,
    'constructionPeriod': constructionPeriod,
    'tenseZone': tenseZone,
    'rentControl': rentControl,
    'rentalPermit': rentalPermit.name,
    'rentalPermitRef': rentalPermitRef,
    'mainResidenceEasement': mainResidenceEasement,
    'noiseZone': noiseZone,
    'erpDate': erpDate == null ? null : Dates.isoDate(erpDate!),
    'coLandlords': [for (final c in coLandlords) c.toJson()],
    'coLandlordsMandate': coLandlordsMandate,
  };

  factory BuildingLeaseInfo.fromJson(Object? raw) {
    if (raw is! Map) return const BuildingLeaseInfo();
    final json = raw.cast<String, Object?>();
    return BuildingLeaseInfo(
      collective: json['collective'] as bool?,
      constructionPeriod: json['constructionPeriod'] as String? ?? '',
      tenseZone: json['tenseZone'] as bool?,
      rentControl: json['rentControl'] as bool?,
      rentalPermit: RentalPermit.fromName(json['rentalPermit']),
      rentalPermitRef: json['rentalPermitRef'] as String? ?? '',
      mainResidenceEasement: json['mainResidenceEasement'] as bool? ?? false,
      noiseZone: json['noiseZone'] as bool? ?? false,
      erpDate: Dates.tryParseIso(json['erpDate']),
      coLandlords: [
        for (final c in (json['coLandlords'] as List?) ?? const [])
          if (c is Map) CoLandlord.fromJson(c.cast<String, Object?>()),
      ],
      coLandlordsMandate: json['coLandlordsMandate'] as bool? ?? false,
    );
  }
}
