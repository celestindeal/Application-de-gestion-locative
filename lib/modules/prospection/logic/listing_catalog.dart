import 'zone.dart' show normalizeCity;

/// Famille d'un élément relevé dans une annonce.
enum FindingFamily {
  etat('État du bien'),
  travaux('Travaux'),
  espace('Espaces transformables'),
  division('Indices de division'),
  alerte('Alertes');

  const FindingFamily(this.label);
  final String label;
}

/// Force d'un indice de division, ou gravité d'une alerte.
enum FindingLevel { fort, moyen, bonus, rouge, orange, info }

/// Un type d'élément reconnu et les expressions qui le trahissent. Les
/// expressions se comparent sans accents, au singulier comme au pluriel.
class FindingType {
  const FindingType(
    this.family,
    this.code,
    this.label,
    this.expressions, {
    this.level = FindingLevel.info,
    this.usablePct = 0,
  });
  final FindingFamily family;

  /// Clé stable, enregistrée dans les fiches.
  final String code;
  final String label;
  final List<String> expressions;
  final FindingLevel level;

  /// Espace : part utilisable par défaut, hypothèse de tri.
  final int usablePct;

  /// Clé du dictionnaire et des éléments retirés.
  String get key => '${family.name}:$code';
}

const _etat = FindingFamily.etat;
const _travaux = FindingFamily.travaux;
const _espace = FindingFamily.espace;
const _division = FindingFamily.division;
const _alerte = FindingFamily.alerte;

const findingCatalog = <FindingType>[
  // Du plus lourd au plus léger : le premier trouvé l'emporte.
  FindingType(_etat, 'gros_travaux', 'Gros travaux', [
    'à réhabiliter',
    'à restaurer',
    'tout à refaire',
    'entièrement à refaire',
    'hors d’eau',
    'inhabitable',
    'plateau à aménager',
    'ruine',
    'à reconstruire',
  ]),
  FindingType(_etat, 'a_renover', 'À rénover', [
    'à rénover',
    'travaux à prévoir',
    'prévoir travaux',
    'prévoir des travaux',
    'travaux de rénovation à prévoir',
    'gros potentiel',
    'dans son jus',
    'à remettre au goût du jour',
    'rénovation complète à prévoir',
  ]),
  FindingType(_etat, 'a_rafraichir', 'À rafraîchir', [
    'rafraîchissement',
    'à rafraîchir',
    'quelques travaux',
    'à moderniser',
    'petits travaux',
  ]),
  FindingType(_etat, 'bon', 'Bon état', [
    'aucun travaux',
    'sans travaux',
    'pas de travaux',
    'rénové',
    'refait à neuf',
    'entièrement refait',
    'clé en main',
    'clés en main',
    'excellent état',
    'très bon état',
  ]),
  FindingType(_travaux, 'toiture', 'Toiture', ['toiture', 'couverture']),
  FindingType(_travaux, 'electricite', 'Électricité', ['électricité']),
  FindingType(_travaux, 'fioul', 'Chauffage au fioul', ['fioul', 'fuel']),
  FindingType(_travaux, 'simple_vitrage', 'Simple vitrage', ['simple vitrage']),
  FindingType(
    _travaux,
    'assainissement_individuel',
    'Assainissement individuel',
    [
      'assainissement individuel',
      'assainissement autonome',
      'assainissement non collectif',
      'fosse septique',
      'fosse toutes eaux',
    ],
  ),
  FindingType(_travaux, 'amiante', 'Amiante', ['amiante', 'fibrociment']),
  FindingType(_travaux, 'plomb', 'Plomb', ['plomb']),
  FindingType(_travaux, 'humidite', 'Humidité', [
    'humidité',
    'humide',
    'salpêtre',
    'infiltration',
  ]),
  FindingType(_travaux, 'fissures', 'Fissures', ['fissure', 'fissuré']),
  FindingType(_espace, 'dependance', 'Dépendance', [
    'dépendance',
    'annexe',
    'petite maison attenante',
    'petite maison indépendante',
    'seconde maison',
    'deuxième maison',
    'maison d’amis',
    'maisonnette',
    'bâtiment annexe',
    'bâtiment attenant',
    'bâtiment indépendant',
    'bâtiment agricole',
    'cuisine d’été',
  ], usablePct: 80),
  FindingType(_espace, 'grange', 'Grange', [
    'grange',
    'fenil',
    'étable',
    'écurie',
    'corps de ferme',
  ], usablePct: 80),
  FindingType(_espace, 'garage', 'Garage', ['garage', 'box'], usablePct: 80),
  FindingType(_espace, 'atelier', 'Atelier', [
    'atelier',
    'dépôt',
    'hangar',
    'local commercial',
    'local professionnel',
    'ancien commerce',
  ], usablePct: 80),
  FindingType(_espace, 'combles', 'Combles', [
    'combles',
    'grenier aménageable',
    'grenier',
  ], usablePct: 50),
  FindingType(_espace, 'sous_sol', 'Sous-sol', [
    'sous-sol',
    'rez-de-jardin',
  ], usablePct: 50),
  FindingType(_espace, 'veranda', 'Véranda', ['véranda']),
  FindingType(_espace, 'cave', 'Cave', ['cave']),
  FindingType(_espace, 'exterieur', 'Extérieur couvert ou terrasse', [
    'abri ouvert',
    'carport',
    'terrasse',
  ]),
  FindingType(_division, 'immeuble', 'Immeuble', [
    'immeuble de rapport',
    'immeuble',
  ], level: FindingLevel.fort),
  FindingType(_division, 'plusieurs_logements', 'Plusieurs logements', [
    'plusieurs logements',
    'plusieurs appartements',
    'deux appartements',
    '2 appartements',
    'trois appartements',
    '3 appartements',
    'deux logements',
    '2 logements',
    'trois logements',
    '3 logements',
  ], level: FindingLevel.fort),
  FindingType(_division, 'entrees_independantes', 'Entrées indépendantes', [
    'entrées indépendantes',
    'entrée indépendante',
    'accès indépendant',
    'deux entrées',
    '2 entrées',
  ], level: FindingLevel.fort),
  FindingType(_division, 'compteurs', 'Plusieurs compteurs', [
    'plusieurs compteurs',
    'deux compteurs',
    '2 compteurs',
    'compteurs individuels',
    'compteurs séparés',
  ], level: FindingLevel.fort),
  FindingType(_division, 'cuisines', 'Plusieurs cuisines', [
    'plusieurs cuisines',
    'deux cuisines',
    '2 cuisines',
  ], level: FindingLevel.fort),
  FindingType(_division, 'ideal_division', 'Division évoquée', [
    'idéal division',
    'possibilité de division',
    'possibilité de diviser',
    'divisible',
    'idéal investisseur',
    'à diviser',
  ], level: FindingLevel.fort),
  FindingType(_division, 'niveaux', 'Plusieurs niveaux', [
    'plusieurs niveaux',
    'deux niveaux',
    '2 niveaux',
    'trois niveaux',
    '3 niveaux',
    'deux étages',
    '2 étages',
  ], level: FindingLevel.moyen),
  FindingType(_division, 'escalier_exterieur', 'Escalier extérieur', [
    'escalier extérieur',
  ], level: FindingLevel.moyen),
  FindingType(_division, 'plain_pied_etage', 'Plain-pied avec étage', [
    'rez-de-chaussée de plain-pied',
  ], level: FindingLevel.moyen),
  FindingType(_division, 'dependance_separee', 'Dépendance séparée', [
    'dépendance séparée',
    'dépendance indépendante',
  ], level: FindingLevel.moyen),
  FindingType(_division, 'salles_eau', 'Plusieurs salles d’eau', [
    'plusieurs salles d’eau',
    'deux salles d’eau',
    '2 salles d’eau',
    'deux salles de bains',
    '2 salles de bains',
  ], level: FindingLevel.moyen),
  FindingType(_division, 'deux_facades', 'Deux façades accessibles', [
    'deux façades',
    '2 façades',
    'maison traversante',
  ], level: FindingLevel.moyen),
  FindingType(_division, 'stationnement', 'Terrain ou cour pour se garer', [
    'stationnement',
    'parking',
    'places de parking',
    'cour privée',
    'cour fermée',
    'grande cour',
  ], level: FindingLevel.bonus),
  FindingType(_division, 'deux_rues', 'Accès par deux rues', [
    'accès par deux rues',
    'deux accès',
    '2 accès',
  ], level: FindingLevel.bonus),
  FindingType(_alerte, 'viager', 'Viager', [
    'viager',
  ], level: FindingLevel.rouge),
  FindingType(_alerte, 'vente_de_parts', 'Vente de parts', [
    'vente de parts',
    'cession de parts',
    'parts de sci',
    'parts sociales',
  ], level: FindingLevel.rouge),
  FindingType(_alerte, 'nue_propriete', 'Nue-propriété', [
    'nue-propriété',
    'usufruit',
  ], level: FindingLevel.rouge),
  FindingType(_alerte, 'sous_offre', 'Déjà sous offre', [
    'sous offre',
    'sous compromis',
    'offre en cours',
  ], level: FindingLevel.rouge),
  FindingType(_alerte, 'division_interdite', 'Division interdite', [
    'division interdite',
  ], level: FindingLevel.rouge),
  FindingType(_alerte, 'zone_a_n', 'Zone agricole ou naturelle', [
    'zone agricole',
    'zone naturelle',
  ], level: FindingLevel.orange),
  FindingType(_alerte, 'zone_risque', 'Zone à risque', [
    'zone inondable',
    'inondable',
    'zone minière',
    'aléa minier',
  ], level: FindingLevel.orange),
  FindingType(_alerte, 'copropriete', 'Copropriété', [
    'copropriété',
  ], level: FindingLevel.orange),
  FindingType(_alerte, 'locataire_en_place', 'Locataire en place', [
    'locataire en place',
    'vendu loué',
    'vendue louée',
    'vendu occupé',
    'actuellement loué',
    'bail en cours',
  ], level: FindingLevel.orange),
  FindingType(_alerte, 'encheres', 'Vente aux enchères', [
    'enchère',
    'mise à prix',
    'vente interactive',
    'adjudication',
  ], level: FindingLevel.orange),
  FindingType(_alerte, 'servitude', 'Servitude ou droit de passage', [
    'servitude',
    'droit de passage',
  ], level: FindingLevel.orange),
  FindingType(_alerte, 'aucun_stationnement', 'Aucun stationnement', [
    'aucun stationnement',
    'sans stationnement',
    'pas de stationnement',
  ], level: FindingLevel.orange),
  FindingType(
    _alerte,
    'assainissement_non_conforme',
    'Assainissement non conforme',
    ['assainissement non conforme', 'fosse non conforme'],
    level: FindingLevel.orange,
  ),
  FindingType(_alerte, 'mitoyennete', 'Mitoyenneté complexe', [
    'mitoyenneté',
  ], level: FindingLevel.orange),
];

final _byKey = {for (final t in findingCatalog) t.key: t};

/// Type d'un élément, d'après sa clé ou un nom proche écrit ailleurs (réponse
/// de Claude). Null s'il n'est pas au catalogue.
FindingType? findingType(FindingFamily family, String code) {
  final known = _byKey['${family.name}:$code'];
  if (known != null) return known;
  final wanted = normalizeCity(code);
  if (wanted.isEmpty) return null;
  for (final t in findingCatalog) {
    if (t.family != family) continue;
    if (normalizeCity(t.label) == wanted ||
        normalizeCity(t.code) == wanted ||
        t.expressions.any((e) => normalizeCity(e) == wanted)) {
      return t;
    }
  }
  return null;
}

/// Listes d'éléments de la fiche, par clé JSON : la lecture du texte les
/// complète au lieu de les remplacer.
const findingKeys = {
  'spaces': FindingFamily.espace,
  'worksClues': FindingFamily.travaux,
  'divisionClues': FindingFamily.division,
  'alerts': FindingFamily.alerte,
};
