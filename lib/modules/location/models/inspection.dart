import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';
import '../../patrimoine/models/lease_info.dart';

/// État constaté d'un élément, d'un meuble ou d'un équipement.
enum ItemCondition {
  neuf('Neuf', 'N'),
  bon('Bon', 'B'),
  usage('Usagé', 'U'),
  mauvais('Mauvais', 'M'),
  absent('Absent', 'A');

  const ItemCondition(this.label, this.letter);
  final String label;

  /// Lettre à entourer sur un document rempli à la main.
  final String letter;

  static ItemCondition? fromName(Object? name) =>
      ItemCondition.values.where((c) => c.name == name).firstOrNull;

  /// État reconnu dans un texte libre (« bon état »).
  static ItemCondition? fromText(String text) {
    final t = text.toLowerCase();
    if (t.contains('neuf')) return neuf;
    if (t.contains('mauvais')) return mauvais;
    if (t.contains('usag')) return usage;
    if (t.contains('bon')) return bon;
    return null;
  }
}

/// Une ligne à contrôler : élément d'une pièce, meuble, clé ou compteur.
///
/// [key], [label], [reference] et [quantity] viennent de la liste du lot ;
/// [condition], [value] et [note] sont constatés sur place.
class InspectionItem {
  const InspectionItem({
    required this.key,
    required this.label,
    this.reference = '',
    this.quantity = 1,
    this.condition,
    this.value = '',
    this.note = '',
  });

  /// Identifiant stable, repris d'un état des lieux à l'autre.
  final String key;
  final String label;

  /// Numéro du compteur.
  final String reference;
  final int quantity;
  final ItemCondition? condition;

  /// Relevé du compteur, nombre de clés remises ou rendues.
  final String value;
  final String note;

  InspectionItem observed({
    ItemCondition? condition,
    String value = '',
    String note = '',
  }) => InspectionItem(
    key: key,
    label: label,
    reference: reference,
    quantity: quantity,
    condition: condition,
    value: value,
    note: note,
  );

  /// Même ligne, sans rien de constaté.
  InspectionItem get blank => observed();

  bool get isBlank => condition == null && value.isEmpty && note.isEmpty;

  /// « Bon · rayure près de la porte ».
  String get stateText => [
    if (condition != null) condition!.label,
    if (note.isNotEmpty) note,
  ].join(' · ');

  Map<String, Object?> toJson() => {
    'key': key,
    'label': label,
    'reference': reference,
    'quantity': quantity,
    'condition': condition?.name,
    'value': value,
    'note': note,
  };

  factory InspectionItem.fromJson(Map<String, Object?> json) => InspectionItem(
    key: json['key'] as String? ?? '',
    label: json['label'] as String? ?? '',
    reference: json['reference'] as String? ?? '',
    quantity: (json['quantity'] as num?)?.toInt() ?? 1,
    condition: ItemCondition.fromName(json['condition']),
    value: json['value'] as String? ?? '',
    note: json['note'] as String? ?? '',
  );

  static List<InspectionItem> listFromJson(Object? raw) => [
    for (final i in (raw as List?) ?? const [])
      if (i is Map) InspectionItem.fromJson(i.cast<String, Object?>()),
  ];
}

class InspectionRoom {
  const InspectionRoom({
    required this.key,
    required this.name,
    this.items = const [],
  });
  final String key;
  final String name;
  final List<InspectionItem> items;

  Map<String, Object?> toJson() => {
    'key': key,
    'name': name,
    'items': [for (final i in items) i.toJson()],
  };

  factory InspectionRoom.fromJson(Map<String, Object?> json) => InspectionRoom(
    key: json['key'] as String? ?? '',
    name: json['name'] as String? ?? '',
    items: InspectionItem.listFromJson(json['items']),
  );
}

/// Tout ce qu'on contrôle dans un logement.
class InspectionContent {
  const InspectionContent({
    this.rooms = const [],
    this.furniture = const [],
    this.keys = const [],
    this.meters = const [],
  });
  final List<InspectionRoom> rooms;
  final List<InspectionItem> furniture;
  final List<InspectionItem> keys;
  final List<InspectionItem> meters;

  Iterable<InspectionItem> get all => [
    for (final r in rooms) ...r.items,
    ...furniture,
    ...keys,
    ...meters,
  ];

  /// Éléments et meubles dont l'état n'est pas renseigné.
  int get withoutCondition => [
    for (final r in rooms) ...r.items,
    ...furniture,
  ].where((i) => i.condition == null).length;

  InspectionItem? find(String key) =>
      all.where((i) => i.key == key).firstOrNull;

  InspectionContent map(InspectionItem Function(InspectionItem) f) =>
      InspectionContent(
        rooms: [
          for (final r in rooms)
            InspectionRoom(
              key: r.key,
              name: r.name,
              items: [for (final i in r.items) f(i)],
            ),
        ],
        furniture: [for (final i in furniture) f(i)],
        keys: [for (final i in keys) f(i)],
        meters: [for (final i in meters) f(i)],
      );

  InspectionContent get blank => map((i) => i.blank);

  /// Structure de [list], avec ce qui a déjà été constaté ici.
  InspectionContent updatedFrom(InspectionContent list) => list.map((i) {
    final old = find(i.key);
    return old == null
        ? i
        : i.observed(
            condition: old.condition,
            value: old.value,
            note: old.note,
          );
  });

  /// Mêmes pièces et mêmes lignes, quel que soit l'état constaté.
  bool sameStructure(InspectionContent other) =>
      '${blank.toJson()}' == '${other.blank.toJson()}';

  Map<String, Object?> toJson() => {
    'rooms': [for (final r in rooms) r.toJson()],
    'furniture': [for (final i in furniture) i.toJson()],
    'keys': [for (final i in keys) i.toJson()],
    'meters': [for (final i in meters) i.toJson()],
  };

  factory InspectionContent.fromJson(Object? raw) {
    if (raw is! Map) return const InspectionContent();
    return InspectionContent(
      rooms: [
        for (final r in (raw['rooms'] as List?) ?? const [])
          if (r is Map) InspectionRoom.fromJson(r.cast<String, Object?>()),
      ],
      furniture: InspectionItem.listFromJson(raw['furniture']),
      keys: InspectionItem.listFromJson(raw['keys']),
      meters: InspectionItem.listFromJson(raw['meters']),
    );
  }
}

/// Meubles de l'inventaire du lot, en lignes d'état des lieux. L'état saisi
/// autrefois sur le lot est proposé.
List<InspectionItem> furnitureItems(List<FurnitureItem> furniture) {
  final seen = <String, int>{};
  const plain = {
    'neuf',
    'bon',
    'bon état',
    'usagé',
    'état d’usage',
    "état d'usage",
    'mauvais',
    'mauvais état',
  };
  return [
    for (final f in furniture)
      () {
        final base = f.minimal != null
            ? 'min:${f.minimal!.name}'
            : 'meuble:${f.label.trim().toLowerCase()}';
        final n = seen[base] = (seen[base] ?? 0) + 1;
        final text = f.condition.trim();
        return InspectionItem(
          key: n == 1 ? base : '$base#$n',
          label: f.label.trim(),
          quantity: f.quantity,
          condition: ItemCondition.fromText(text),
          note: plain.contains(text.toLowerCase()) ? '' : text,
        );
      }(),
  ];
}

/// Liste de contrôle d'un lot, gardée d'un locataire à l'autre (id = lot).
/// Les meubles restent dans l'inventaire du lot ([DwellingInfo.furniture]).
class InspectionList implements Entity {
  InspectionList({
    required this.id,
    this.content = const InspectionContent(),
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  @override
  final String id;
  final InspectionContent content;
  final DateTime createdAt;

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'content': content.toJson(),
    'createdAt': createdAt.toIso8601String(),
  };

  factory InspectionList.fromJson(Map<String, Object?> json) => InspectionList(
    id: json['id'] as String,
    content: InspectionContent.fromJson(json['content']),
    createdAt: Dates.tryParseIso(json['createdAt']),
  );
}

enum InspectionKind {
  entree('Entrée'),
  sortie('Sortie');

  const InspectionKind(this.label);
  final String label;

  static InspectionKind fromName(Object? name) =>
      name == sortie.name ? sortie : entree;
}

/// État des lieux d'un bail : copie datée de la liste du lot, avec les états
/// constatés. Modifier la liste ne change pas un état des lieux déjà fait.
class Inspection implements Entity {
  Inspection({
    required this.id,
    required this.leaseId,
    required this.propertyId,
    this.kind = InspectionKind.entree,
    required this.date,
    this.place = '',
    this.content = const InspectionContent(),
    this.observations = '',
    this.representative = '',
    this.newAddress = '',
    this.entryDate,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  @override
  final String id;
  final String leaseId;
  final String propertyId;
  final InspectionKind kind;
  final DateTime date;
  final String place;
  final InspectionContent content;
  final String observations;

  /// Personne mandatée pour l'établir (nom et domicile), s'il y en a une.
  final String representative;

  /// Sortie : nouveau domicile du locataire.
  final String newAddress;

  /// Sortie : date de l'état des lieux d'entrée s'il n'est pas dans l'app.
  final DateTime? entryDate;
  final DateTime createdAt;

  /// Une seule entrée et une seule sortie par bail, sur tous les appareils.
  static String idFor(String leaseId, InspectionKind kind) => const Uuid().v5(
    Namespace.url.value,
    'etat-des-lieux:$leaseId:${kind.name}',
  );

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'leaseId': leaseId,
    'propertyId': propertyId,
    'kind': kind.name,
    'date': Dates.isoDate(date),
    'place': place,
    'content': content.toJson(),
    'observations': observations,
    'representative': representative,
    'newAddress': newAddress,
    'entryDate': entryDate == null ? null : Dates.isoDate(entryDate!),
    'createdAt': createdAt.toIso8601String(),
  };

  factory Inspection.fromJson(Map<String, Object?> json) => Inspection(
    id: json['id'] as String,
    leaseId: json['leaseId'] as String? ?? '',
    propertyId: json['propertyId'] as String? ?? '',
    kind: InspectionKind.fromName(json['kind']),
    date: Dates.tryParseIso(json['date']) ?? DateTime.now(),
    place: json['place'] as String? ?? '',
    content: InspectionContent.fromJson(json['content']),
    observations: json['observations'] as String? ?? '',
    representative: json['representative'] as String? ?? '',
    newAddress: json['newAddress'] as String? ?? '',
    entryDate: Dates.tryParseIso(json['entryDate']),
    createdAt: Dates.tryParseIso(json['createdAt']),
  );
}

const inspectionListType = EntityType<InspectionList>(
  store: 'inspection_lists',
  sync: SyncType('liste_controle', '0x'),
  fromJson: InspectionList.fromJson,
  label: 'Listes de contrôle',
);

const inspectionType = EntityType<Inspection>(
  store: 'inspections',
  sync: SyncType('etat_des_lieux', '0y'),
  fromJson: Inspection.fromJson,
  label: 'États des lieux',
);
