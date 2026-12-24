/// Un poste de travaux courant et sa fourchette de prix.
///
/// Ordres de grandeur TTC, fourniture et pose, relevés fin 2026 sur des guides
/// de prix grand public. Ils servent à dégrossir un budget avant les devis :
/// l'utilisateur les ajuste, et son dernier prix passe devant.
class WorkItem {
  const WorkItem(this.trade, this.label, this.unit, this.low, this.high);
  final String trade;
  final String label;
  final String unit;

  /// Fourchette du prix unitaire, en euros.
  final int low;
  final int high;

  /// Prix proposé : milieu de la fourchette, en centimes.
  int get middleCents => (low + high) * 50;
}

/// Unités proposées pour un poste.
const workUnits = ['m²', 'ml', 'u', 'forfait', 'h'];

const worksCatalog = <WorkItem>[
  WorkItem('Démolition', 'Dépose de cloison', 'm²', 20, 50),
  WorkItem('Démolition', 'Dépose cuisine ou salle de bains', 'u', 300, 900),
  WorkItem('Démolition', 'Évacuation des gravats (benne)', 'u', 300, 700),
  WorkItem('Maçonnerie', 'Ouverture dans un mur porteur', 'u', 2500, 7000),
  WorkItem('Maçonnerie', 'Reprise de fissures', 'ml', 50, 150),
  WorkItem('Maçonnerie', 'Traitement de l’humidité des murs', 'ml', 80, 250),
  WorkItem('Toiture', 'Réfection de la couverture', 'm²', 90, 200),
  WorkItem('Toiture', 'Reprise de la charpente', 'm²', 50, 100),
  WorkItem('Toiture', 'Gouttières et descentes', 'ml', 40, 100),
  WorkItem('Toiture', 'Nettoyage et démoussage', 'm²', 10, 30),
  WorkItem('Façade', 'Ravalement', 'm²', 40, 150),
  WorkItem('Façade', 'Isolation par l’extérieur', 'm²', 120, 270),
  WorkItem('Menuiseries', 'Fenêtre double vitrage', 'u', 500, 1200),
  WorkItem('Menuiseries', 'Porte palière', 'u', 800, 2500),
  WorkItem('Menuiseries', 'Porte intérieure', 'u', 200, 500),
  WorkItem('Menuiseries', 'Volet roulant', 'u', 400, 900),
  WorkItem('Isolation', 'Combles perdus', 'm²', 25, 60),
  WorkItem('Isolation', 'Murs par l’intérieur', 'm²', 50, 110),
  WorkItem('Plâtrerie', 'Cloison en plaques de plâtre', 'm²', 45, 110),
  WorkItem('Plâtrerie', 'Faux plafond', 'm²', 45, 100),
  WorkItem('Électricité', 'Rénovation complète (surface)', 'm²', 80, 200),
  WorkItem('Électricité', 'Tableau électrique', 'u', 600, 2000),
  WorkItem('Électricité', 'Création d’un compteur individuel', 'u', 1200, 2500),
  WorkItem('Plomberie', 'Rénovation complète (surface)', 'm²', 60, 150),
  WorkItem('Plomberie', 'Salle de bains complète', 'u', 5000, 12000),
  WorkItem('Plomberie', 'WC', 'u', 300, 900),
  WorkItem('Plomberie', 'Compteur d’eau divisionnaire', 'u', 150, 500),
  WorkItem('Chauffage et eau chaude', 'Chauffe-eau électrique', 'u', 600, 1500),
  WorkItem('Chauffage et eau chaude', 'Radiateur électrique', 'u', 350, 900),
  WorkItem('Chauffage et eau chaude', 'Chaudière gaz', 'u', 3500, 7500),
  WorkItem(
    'Chauffage et eau chaude',
    'Pompe à chaleur air-eau',
    'u',
    10000,
    18000,
  ),
  WorkItem('Ventilation', 'VMC simple flux', 'u', 600, 2600),
  WorkItem('Sols', 'Carrelage', 'm²', 50, 120),
  WorkItem('Sols', 'Parquet stratifié', 'm²', 30, 65),
  WorkItem('Sols', 'Sol souple (PVC, lino)', 'm²', 25, 60),
  WorkItem('Sols', 'Ragréage', 'm²', 15, 40),
  WorkItem('Peinture', 'Murs et plafonds (surface peinte)', 'm²', 25, 45),
  WorkItem('Cuisine', 'Kitchenette équipée', 'u', 1500, 4000),
  WorkItem('Cuisine', 'Cuisine équipée', 'u', 4000, 12000),
  WorkItem('Parties communes', 'Cage d’escalier à rafraîchir', 'u', 3000, 9000),
  WorkItem('Parties communes', 'Interphone', 'u', 800, 2500),
  WorkItem('Études', 'Étude de structure', 'u', 800, 2500),
];

/// Corps de métier du catalogue, dans l'ordre du chantier.
final worksTrades = <String>{for (final i in worksCatalog) i.trade}.toList();

WorkItem? findWorkItem(String trade, String label) =>
    worksCatalog.where((i) => i.trade == trade && i.label == label).firstOrNull;
