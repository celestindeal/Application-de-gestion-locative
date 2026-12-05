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

  /// État à l'entrée (« neuf », « bon état »…).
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

/// Installation intérieure de gaz.
enum GasInstallation {
  unknown('Non renseigné'),
  none('Pas de gaz'),
  recent('Gaz, installation de moins de 15 ans'),
  old('Gaz, installation de plus de 15 ans');

  const GasInstallation(this.label);
  final String label;

  static GasInstallation fromName(Object? name) => GasInstallation.values
      .firstWhere((g) => g.name == name, orElse: () => GasInstallation.unknown);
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
    this.gas = GasInstallation.unknown,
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

  /// Installation électrique de plus de 15 ans (null = non renseigné).
  final bool? electricityOver15Years;
  final GasInstallation gas;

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
    'gas': gas.name,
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
      gas: GasInstallation.fromName(json['gas']),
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
