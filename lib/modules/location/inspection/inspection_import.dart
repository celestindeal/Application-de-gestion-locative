import 'dart:convert';

import '../../../core/format.dart';
import '../../depenses/logic/text_match.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/models/lease_info.dart';
import '../../patrimoine/models/property.dart';
import '../models/inspection.dart';
import '../models/lease.dart';
import '../models/tenant.dart';

/// Version du format d'échange (voir docs/IMPORT_ETATS_DES_LIEUX.md).
const inspectionImportFormat = 'etat-des-lieux-v1';

/// État des lieux lu dans le fichier, pas encore rattaché à un bail.
class ImportedInspection {
  const ImportedInspection({
    required this.kind,
    required this.date,
    required this.tenants,
    required this.place,
    required this.observations,
    required this.content,
  });
  final InspectionKind kind;

  /// Null : date absente ou illisible, l'état des lieux n'est pas importable.
  final DateTime? date;
  final List<String> tenants;
  final String place;
  final String observations;

  /// Structure du lot, avec les états constatés.
  final InspectionContent content;
}

/// Un lot lu dans le fichier.
class ImportedLot {
  const ImportedLot({
    required this.name,
    required this.building,
    required this.address,
    required this.furnished,
    required this.content,
    required this.furniture,
    required this.inspections,
    required this.errors,
    required this.warnings,
  });
  final String name;
  final String building;
  final String address;
  final bool? furnished;

  /// Pièces, meubles, clés et compteurs, sans état.
  final InspectionContent content;

  /// Meubles, pour l'inventaire du lot.
  final List<FurnitureItem> furniture;
  final List<ImportedInspection> inspections;

  /// Fichier incohérent : rien n'est importé.
  final List<String> errors;

  /// À relire : doutes signalés à l'extraction, valeurs non reconnues.
  final List<String> warnings;
}

/// Lit un ou plusieurs lots, même entourés de texte ou de balises de code.
List<ImportedLot> parseInspectionImport(String text) {
  final out = <ImportedLot>[];
  for (final chunk in _objects(text)) {
    Object? json;
    try {
      json = jsonDecode(chunk);
    } on FormatException {
      out.add(_broken('Fichier illisible ou incomplet (JSON invalide).'));
      continue;
    }
    final map = _map(json);
    final lots = map['lots'];
    for (final m in lots is List ? lots.map(_map) : [map]) {
      out.add(_lot(m));
    }
  }
  return out;
}

ImportedLot _broken(String error) => ImportedLot(
  name: '',
  building: '',
  address: '',
  furnished: null,
  content: const InspectionContent(),
  furniture: const [],
  inspections: const [],
  errors: [error],
  warnings: const [],
);

/// Objets JSON de premier niveau du texte. Un objet jamais refermé est rendu
/// tel quel : il sera signalé comme incomplet.
Iterable<String> _objects(String text) sync* {
  var depth = 0, start = 0;
  var quoted = false;
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (quoted) {
      if (c == r'\') {
        i++;
      } else if (c == '"') {
        quoted = false;
      }
    } else if (c == '"' && depth > 0) {
      quoted = true;
    } else if (c == '{') {
      if (depth++ == 0) start = i;
    } else if (c == '}' && depth > 0) {
      if (--depth == 0) yield text.substring(start, i + 1);
    }
  }
  if (depth > 0) yield text.substring(start);
}

Map<String, Object?> _map(Object? v) =>
    v is Map ? v.cast<String, Object?>() : const {};
List<Map<String, Object?>> _maps(Object? v) => [
  for (final x in v is List ? v : const [])
    if (x is Map) _map(x),
];
String _str(Object? v) => v == null ? '' : '$v'.trim();
int _qty(Object? v) {
  final n = v is num ? v.toInt() : int.tryParse(_str(v)) ?? 1;
  return n < 1 ? 1 : n;
}

ImportedLot _lot(Map<String, Object?> json) {
  final errors = <String>[], warnings = <String>[];
  if (json['format'] != null && json['format'] != inspectionImportFormat) {
    errors.add('Format « ${json['format']} » non reconnu.');
  }
  final info = _map(json['lot']);
  // Identifiant du fichier vers la clé de la ligne dans l'application.
  final keys = <String, String>{};

  String register(Map<String, Object?> m, String key, String label) {
    final id = _str(m['id']);
    if (id.isEmpty) {
      errors.add('Ligne sans identifiant : « $label ».');
    } else if (keys.containsKey(id)) {
      errors.add('Identifiant en double : « $id ».');
    } else {
      keys[id] = key;
    }
    return key;
  }

  // Clés tirées du fichier : réimporter le même fichier garde les mêmes.
  InspectionItem item(Map<String, Object?> m) {
    final label = _str(m['libelle']);
    if (label.isEmpty) errors.add('Ligne sans libellé : « ${m['id']} ».');
    return InspectionItem(
      key: register(m, 'import:${_str(m['id'])}', label),
      label: label,
      reference: _str(m['numero']),
      quantity: _qty(m['quantite']),
    );
  }

  final rooms = [
    for (final (i, r) in _maps(json['pieces']).indexed)
      InspectionRoom(
        key: 'import:piece:$i:${normalizeText(_str(r['nom']))}',
        name: _str(r['nom']).isEmpty ? 'Pièce ${i + 1}' : _str(r['nom']),
        items: [for (final e in _maps(r['elements'])) item(e)],
      ),
  ];
  if (rooms.isEmpty) errors.add('Aucune pièce dans ce fichier.');
  for (final r in rooms) {
    if (r.items.isEmpty) warnings.add('Pièce « ${r.name} » sans élément.');
  }

  // Un élément obligatoire n'est porté que par une ligne de l'inventaire :
  // les suivantes sont des meubles ordinaires.
  final seen = <MinimalFurniture>{};
  final rows = _maps(json['meubles']);
  final furniture = <FurnitureItem>[];
  for (final m in rows) {
    final code = _str(m['obligatoire']);
    final minimal = MinimalFurniture.fromName(code);
    if (code.isNotEmpty && minimal == null) {
      warnings.add('Code de meuble obligatoire inconnu : « $code ».');
    }
    furniture.add(
      FurnitureItem(
        minimal: minimal != null && seen.add(minimal) ? minimal : null,
        label: _str(m['libelle']),
        quantity: _qty(m['quantite']),
      ),
    );
  }
  final furnitureLines = furnitureItems(furniture);
  for (final (i, m) in rows.indexed) {
    if (furniture[i].label.isEmpty) errors.add('Meuble sans libellé.');
    register(m, furnitureLines[i].key, furniture[i].label);
  }
  if (_str(info['nom']).isEmpty) warnings.add('Nom du lot absent.');
  final furnished = info['meuble'] is bool ? info['meuble'] as bool : null;
  if (furnished == true) {
    final missing = MinimalFurniture.values.where((m) => !seen.contains(m));
    if (missing.isNotEmpty) {
      warnings.add(
        'Meubles obligatoires absents : '
        '${missing.map((m) => m.label.toLowerCase()).join(' ; ')}.',
      );
    }
  }

  final content = InspectionContent(
    rooms: rooms,
    furniture: furnitureLines,
    keys: [for (final k in _maps(json['cles'])) item(k)],
    meters: [for (final c in _maps(json['compteurs'])) item(c)],
  );

  final inspections = <ImportedInspection>[];
  for (final e in _maps(json['etats_des_lieux'])) {
    final type = _str(e['type']);
    if (type != 'entree' && type != 'sortie') {
      errors.add('Type d’état des lieux inconnu : « $type ».');
    }
    final date = DateTime.tryParse(_str(e['date']));
    if (date == null) warnings.add('État des lieux sans date : non importé.');
    final found = <String, InspectionItem>{};
    for (final c in _maps(e['constats'])) {
      final id = _str(c['id']);
      final key = keys[id];
      if (key == null) {
        errors.add('Constat sur une ligne inconnue : « $id ».');
        continue;
      }
      if (found.containsKey(key)) {
        errors.add('Deux constats pour la ligne « $id ».');
      }
      final state = _str(c['etat']);
      final condition = ItemCondition.fromName(state);
      if (state.isNotEmpty && condition == null) {
        warnings.add('État « $state » non reconnu (« $id »), mis en note.');
      }
      found[key] = InspectionItem(
        key: key,
        label: '',
        condition: condition,
        value: _str(c['valeur']),
        note: [
          if (state.isNotEmpty && condition == null) state,
          // Un tiret seul veut dire « rien à signaler ».
          if (!RegExp(r'^[-–—\s]*$').hasMatch(_str(c['note']))) _str(c['note']),
        ].join(' · '),
      );
    }
    final people = e['locataires'];
    inspections.add(
      ImportedInspection(
        kind: InspectionKind.fromName(type),
        date: date,
        tenants: [for (final t in people is List ? people : const []) _str(t)],
        place: _str(e['fait_a']),
        observations: _str(e['observations']),
        content: content.map((i) {
          final f = found[i.key];
          return f == null
              ? i
              : i.observed(
                  condition: f.condition,
                  value: f.value,
                  note: f.note,
                );
        }),
      ),
    );
  }

  final doubts = json['a_verifier'];
  return ImportedLot(
    name: _str(info['nom']),
    building: _str(info['immeuble']),
    address: _str(info['adresse']),
    furnished: furnished,
    content: content,
    furniture: furniture,
    inspections: inspections,
    errors: errors.toSet().toList(),
    warnings: {
      ...warnings,
      for (final d in doubts is List ? doubts : const []) _str(d),
    }.toList(),
  );
}

bool _overlap(String a, String b) {
  final x = normalizeText(a), y = normalizeText(b);
  if (x.length < 4 || y.length < 4) return x.isNotEmpty && x == y;
  return ' $x '.contains(' $y ') || ' $y '.contains(' $x ');
}

/// Lot de l'application correspondant sans ambiguïté : même nom, dans le même
/// immeuble. Dans le doute, null : l'utilisateur choisit.
Property? matchLot(
  ImportedLot lot,
  List<Property> lots,
  List<Building> buildings,
) {
  final name = normalizeText(lot.name);
  if (name.isEmpty) return null;
  final places = [lot.building, lot.address].where((s) => s.isNotEmpty);
  bool samePlace(Property p) {
    final b = buildings.where((b) => b.id == p.buildingId).firstOrNull;
    final known = [
      p.address,
      if (b != null) ...[b.name, b.address],
    ];
    return places.any((x) => known.any((y) => _overlap(x, y)));
  }

  final found = lots
      .where((p) => normalizeText(p.name) == name && samePlace(p))
      .toList();
  return found.length == 1 ? found.single : null;
}

/// Bail du lot dont un locataire porte un des noms du document. Null si
/// aucun, ou plusieurs.
Lease? matchLease(
  ImportedInspection inspection,
  List<Lease> leases,
  List<Tenant> tenants,
) {
  final names = ' ${normalizeText(inspection.tenants.join(' '))} ';
  final found = leases.where(
    (l) => tenants.any((t) {
      final last = normalizeText(t.lastName);
      return l.tenantIds.contains(t.id) &&
          last.isNotEmpty &&
          names.contains(' $last ');
    }),
  );
  return found.length == 1 ? found.single : null;
}

/// État des lieux prêt à enregistrer sur [lease] (date connue exigée).
Inspection importedInspection(ImportedInspection i, Lease lease) => Inspection(
  id: Inspection.idFor(lease.id, i.kind),
  leaseId: lease.id,
  propertyId: lease.propertyId,
  kind: i.kind,
  date: DateTime(i.date!.year, i.date!.month, i.date!.day),
  place: i.place,
  observations: i.observations,
  content: i.content,
);

/// « Entrée du 01/03/2024 · Sofia Lopes ».
String importedInspectionLabel(ImportedInspection i) => [
  '${i.kind.label} ${i.date == null ? 'sans date' : 'du ${Dates.day(i.date!)}'}',
  if (i.tenants.isNotEmpty) i.tenants.join(', '),
].join(' · ');
