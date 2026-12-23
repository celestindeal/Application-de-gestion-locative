import 'package:uuid/uuid.dart';

import '../../patrimoine/models/lease_info.dart';
import '../../patrimoine/models/property.dart';
import '../models/inspection.dart';

const _base = [
  'Sol et plinthes',
  'Murs',
  'Plafond',
  'Porte et serrure',
  'Fenêtres et volets',
  'Radiateur ou chauffage',
  'Prises et interrupteurs',
  'Éclairage',
];

/// Pièces proposées, avec ce qu'on y contrôle d'habitude.
const roomSuggestions = <String, List<String>>{
  'Entrée': [
    'Porte d’entrée et serrure',
    'Sol et plinthes',
    'Murs',
    'Plafond',
    'Prises et interrupteurs',
    'Éclairage',
    'Placards',
  ],
  'Séjour': _base,
  'Cuisine': [
    ..._base,
    'Évier et robinetterie',
    'Plan de travail',
    'Meubles hauts et bas',
    'Hotte ou ventilation',
  ],
  'Chambre': [..._base, 'Placards'],
  'Salle d’eau': [
    ..._base,
    'Lavabo et robinetterie',
    'Douche ou baignoire',
    'Joints et faïence',
    'Miroir et rangements',
    'Ventilation',
  ],
  'WC': [
    'Sol et plinthes',
    'Murs',
    'Plafond',
    'Porte et serrure',
    'Éclairage',
    'Cuvette et abattant',
    'Chasse d’eau',
    'Ventilation',
  ],
  'Équipements généraux': [
    'Détecteur de fumée',
    'Tableau électrique',
    'Chaudière ou ballon d’eau chaude',
    'Interphone ou sonnette',
    'Boîte aux lettres',
  ],
  'Balcon ou terrasse': ['Sol', 'Garde-corps', 'Murs'],
  'Cave': ['Porte et serrure', 'Sol', 'Murs', 'Éclairage'],
  'Garage ou parking': ['Sol', 'Murs', 'Porte ou portail', 'Éclairage'],
};

String _id() => const Uuid().v4();

InspectionItem newItem(String label, {int quantity = 1}) =>
    InspectionItem(key: _id(), label: label, quantity: quantity);

/// Pièce avec ses éléments habituels ([type] : clé de [roomSuggestions]).
InspectionRoom newRoom(String type, {String? name}) => InspectionRoom(
  key: _id(),
  name: name ?? type,
  items: [
    for (final l in roomSuggestions[type] ?? const ['Sol', 'Murs', 'Plafond'])
      newItem(l),
  ],
);

/// Première liste d'un lot, d'après sa fiche. À adapter par l'utilisateur.
InspectionContent suggestedContent(Property lot) {
  if (lot.type == PropertyType.parking) {
    return InspectionContent(
      rooms: [newRoom('Garage ou parking')],
      keys: [newItem('Clé ou télécommande')],
    );
  }
  final rooms = lot.rooms ?? 1;
  final studio = lot.type == PropertyType.studio || rooms <= 1;
  final equipment = lot.leaseInfo.equipmentItems;
  return InspectionContent(
    rooms: [
      if (!studio) newRoom('Entrée'),
      newRoom('Séjour', name: studio ? 'Pièce principale' : null),
      newRoom('Cuisine', name: studio ? 'Coin cuisine' : null),
      for (var i = 1; i < rooms; i++)
        newRoom('Chambre', name: rooms > 2 ? 'Chambre $i' : null),
      newRoom('Salle d’eau'),
      if (!equipment.contains(DwellingEquipment.wcInBathroom)) newRoom('WC'),
      if (lot.privateAnnexes.toLowerCase().contains('cave')) newRoom('Cave'),
      newRoom('Équipements généraux'),
    ],
    keys: [
      newItem('Porte d’entrée du logement', quantity: 2),
      newItem('Porte de l’immeuble ou badge'),
      newItem('Boîte aux lettres'),
    ],
    meters: [
      newItem('Électricité (kWh)'),
      newItem('Eau froide (m³)'),
      if (lot.leaseInfo.hasGas == true) newItem('Gaz (m³)'),
    ],
  );
}

/// Ce qu'un nouvel état des lieux doit contenir. Entrée : la liste du lot et
/// son mobilier. Sortie : l'état des lieux d'entrée s'il existe, pour
/// comparer ligne à ligne ; sinon la liste du lot. Null si rien n'est prêt.
InspectionContent? contentFor({
  required InspectionKind kind,
  required Property lot,
  InspectionList? list,
  Inspection? entry,
}) {
  final leaving = kind == InspectionKind.sortie;
  if (leaving && entry != null) return entry.content.blank;
  if (list == null) return null;
  final content = InspectionContent(
    rooms: list.content.rooms,
    furniture: lot.furnished
        ? furnitureItems(lot.leaseInfo.furniture)
        : const [],
    keys: [
      for (final k in list.content.keys) k.observed(value: '${k.quantity}'),
    ],
    meters: list.content.meters,
  );
  return leaving ? content.blank : content;
}
