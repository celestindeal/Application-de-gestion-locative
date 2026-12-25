/// Un point à vérifier pendant la visite.
class VisitPoint {
  const VisitPoint(this.key, this.label, this.hint, {this.trade, this.work});

  /// Clé stable (enregistrée) : ne jamais la changer.
  final String key;
  final String label;

  /// Ce qu'il faut regarder ou demander.
  final String hint;

  /// Poste du catalogue de travaux proposé si le point est à reprendre.
  final String? trade;
  final String? work;
}

const visitSections = <(String, List<VisitPoint>)>[
  (
    'Emplacement',
    [
      VisitPoint(
        'secteur',
        'Secteur et demande locative',
        'Commerces, transports, écoles, employeurs, annonces concurrentes',
      ),
      VisitPoint(
        'nuisances',
        'Nuisances',
        'Bruit, vis-à-vis, odeurs ; repasser le soir',
      ),
      VisitPoint(
        'stationnement',
        'Stationnement',
        'Places privées, rue, garage à louer',
      ),
    ],
  ),
  (
    'Bâtiment',
    [
      VisitPoint(
        'toiture',
        'Toiture',
        'Tuiles, faîtage, date de la dernière réfection',
        trade: 'Toiture',
        work: 'Réfection de la couverture',
      ),
      VisitPoint(
        'charpente',
        'Charpente et combles',
        'Bois attaqué, traces d’eau, isolation',
        trade: 'Toiture',
        work: 'Reprise de la charpente',
      ),
      VisitPoint(
        'gouttieres',
        'Gouttières et descentes',
        'Fuites, coulures sur la façade',
        trade: 'Toiture',
        work: 'Gouttières et descentes',
      ),
      VisitPoint(
        'facade',
        'Façade',
        'Enduit, balcons, obligation de ravalement',
        trade: 'Façade',
        work: 'Ravalement',
      ),
      VisitPoint(
        'structure',
        'Murs et structure',
        'Fissures, planchers en pente, affaissement',
        trade: 'Maçonnerie',
        work: 'Reprise de fissures',
      ),
      VisitPoint(
        'cave',
        'Cave et humidité',
        'Salpêtre, odeur, remontées d’eau',
        trade: 'Maçonnerie',
        work: 'Traitement de l’humidité des murs',
      ),
      VisitPoint(
        'communs',
        'Entrée et cage d’escalier',
        'État, éclairage, sécurité, boîtes aux lettres',
        trade: 'Parties communes',
        work: 'Cage d’escalier à rafraîchir',
      ),
      VisitPoint(
        'compteurs',
        'Compteurs électriques séparés',
        'Un compteur par logement, place pour en créer',
        trade: 'Électricité',
        work: 'Création d’un compteur individuel',
      ),
      VisitPoint(
        'eau',
        'Compteurs d’eau et évacuations',
        'Compteurs séparés, tout-à-l’égout, colonnes en plomb',
        trade: 'Plomberie',
        work: 'Compteur d’eau divisionnaire',
      ),
    ],
  ),
  (
    'Logements',
    [
      VisitPoint(
        'electricite',
        'Électricité',
        'Tableau, terre, prises, fils apparents',
        trade: 'Électricité',
        work: 'Rénovation complète (surface)',
      ),
      VisitPoint(
        'plomberie',
        'Plomberie',
        'Pression, fuites, plomb, évacuations',
        trade: 'Plomberie',
        work: 'Rénovation complète (surface)',
      ),
      VisitPoint(
        'sdb',
        'Salle de bains et WC',
        'Étanchéité, moisissures, ventilation',
        trade: 'Plomberie',
        work: 'Salle de bains complète',
      ),
      VisitPoint(
        'cuisine',
        'Cuisine',
        'Équipement, arrivées, évacuation',
        trade: 'Cuisine',
        work: 'Kitchenette équipée',
      ),
      VisitPoint(
        'chauffage',
        'Chauffage',
        'Énergie, âge, individuel ou collectif, coût annuel',
        trade: 'Chauffage et eau chaude',
        work: 'Radiateur électrique',
      ),
      VisitPoint(
        'eau_chaude',
        'Eau chaude',
        'Type, âge, capacité',
        trade: 'Chauffage et eau chaude',
        work: 'Chauffe-eau électrique',
      ),
      VisitPoint(
        'ventilation',
        'Ventilation',
        'VMC en marche, entrées d’air, condensation',
        trade: 'Ventilation',
        work: 'VMC simple flux',
      ),
      VisitPoint(
        'fenetres',
        'Fenêtres et volets',
        'Double vitrage, joints, fermeture',
        trade: 'Menuiseries',
        work: 'Fenêtre double vitrage',
      ),
      VisitPoint(
        'isolation',
        'Isolation et DPE',
        'Classe énergie : elle conditionne le droit de louer',
        trade: 'Isolation',
        work: 'Murs par l’intérieur',
      ),
      VisitPoint(
        'sols',
        'Sols',
        'Planéité, usure, revêtement à changer',
        trade: 'Sols',
        work: 'Sol souple (PVC, lino)',
      ),
      VisitPoint(
        'murs',
        'Murs et plafonds',
        'Peintures, plâtres, taches',
        trade: 'Peinture',
        work: 'Murs et plafonds (surface peinte)',
      ),
      VisitPoint(
        'agencement',
        'Agencement et potentiel',
        'Surfaces réelles, hauteur, lumière, division possible',
      ),
    ],
  ),
  (
    'Potentiel',
    [
      VisitPoint(
        'hauteurs',
        'Hauteurs sous plafond',
        'À mesurer partout, combles et dépendances compris : 1,80 m et 2,20 m '
            'sont les seuils',
      ),
      VisitPoint(
        'acces_separes',
        'Accès séparés',
        'Entrée, escalier ou cour utilisables pour un deuxième logement',
      ),
      VisitPoint(
        'murs_porteurs',
        'Murs porteurs',
        'Épaisseur, sens des planchers, ouvertures à créer',
      ),
      VisitPoint(
        'evacuations',
        'WC et évacuations',
        'Position des chutes, pente possible vers les nouvelles pièces d’eau',
      ),
      VisitPoint(
        'photos',
        'Photos prises',
        'Façades, toiture, tableau électrique, compteurs, chaque pièce, '
            'dépendances, rue',
      ),
    ],
  ),
  (
    'Location en place',
    [
      VisitPoint(
        'locataires',
        'Locataires',
        'À jour, ancienneté, ambiance, départs prévus',
      ),
      VisitPoint(
        'loyers',
        'Niveau des loyers',
        'Comparés au marché, encadrement, révision oubliée',
      ),
    ],
  ),
];

/// Documents à demander au vendeur ou à l'agence (clé stable, libellé).
const visitDocuments = <(String, String)>[
  ('dpe', 'DPE et diagnostics techniques'),
  ('audit', 'Audit énergétique, s’il est exigé'),
  ('taxe', 'Dernière taxe foncière'),
  ('baux', 'Baux en cours et états des lieux'),
  ('loyers', 'Justificatifs des loyers encaissés'),
  ('charges', 'Charges : eau, assurance, entretien'),
  ('copro', 'Copropriété : règlement et trois derniers procès-verbaux'),
  ('travaux', 'Factures des travaux et garanties'),
  ('urbanisme', 'Urbanisme : autorisations, permis de louer'),
  ('assainissement', 'Contrôle de l’assainissement'),
  ('plans', 'Plans et surfaces'),
];

final visitPointCount = visitSections.fold<int>(0, (s, x) => s + x.$2.length);
