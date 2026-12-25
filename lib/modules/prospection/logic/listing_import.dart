import 'dart:convert';

import '../../../core/format.dart';
import '../models/listing.dart';
import 'listing_catalog.dart';
import 'listing_text.dart';

/// Format d'échange `annonce-v1`, rempli par Claude à partir du texte ou de
/// captures d'une annonce.
const listingFormat = 'annonce-v1';

const listingTemplate = '''
{
  "format": "annonce-v1",
  "url": null, "source": null, "reference": null,
  "type": "maison | immeuble | appartement | grange | local | terrain",
  "commune": null, "code_insee": null, "adresse": null,
  "prix": null, "honoraires_charge": "vendeur | acquereur | inconnu", "honoraires": null,
  "surface_habitable": null, "surface_terrain": null, "pieces": null, "niveaux": null,
  "annee": null, "dpe": null, "ges": null, "chauffage": null, "taxe_fonciere": null,
  "copropriete": null, "nb_logements_existants": null, "loyers_actuels_mensuels": null,
  "etat": "neuf | bon | a_rafraichir | a_renover | gros_travaux | inconnu",
  "espaces": [
    {"type": "dependance", "surface": null, "surface_source": "annonce | estimee | mesuree | inconnue",
     "hauteur": null, "extrait": "mots exacts de l'annonce"}
  ],
  "indices_division": [{"type": "entree_independante", "extrait": ""}],
  "alertes": [{"type": "", "extrait": ""}],
  "a_verifier": []
}''';

String _codes(FindingFamily family) => [
  for (final t in findingCatalog)
    if (t.family == family) t.code,
].join(', ');

/// Consigne à coller dans Claude, avec le texte de l'annonce s'il est connu.
String claudeRequest({String url = '', String text = ''}) => [
  'Lis l’annonce immobilière ci-dessous (texte ou captures) et réponds '
      'uniquement avec un JSON au format annonce-v1, sur ce modèle :',
  listingTemplate,
  'Règles :\n'
      '- N’invente rien. Une information absente vaut null, jamais 0.\n'
      '- Prix, honoraires, taxe et loyers en euros ; surfaces en m² ; hauteur '
      'en mètres ; taxe foncière par an ; loyers par mois.\n'
      '- Dans « espaces », liste ce qui n’est pas compté dans la surface '
      'habitable : dependance, grange, garage, atelier, combles, sous_sol, '
      'veranda, cave, exterieur.\n'
      '- Types d’indices de division : ${_codes(FindingFamily.division)}.\n'
      '- Types d’alertes : ${_codes(FindingFamily.alerte)}.\n'
      '- Chaque « extrait » recopie les mots exacts de l’annonce.\n'
      '- Dans « a_verifier », note ce qui est ambigu ou manquant.\n'
      '- Ne recopie ni nom ni téléphone d’un particulier.',
  if (url.isNotEmpty) 'Lien : $url',
  text.trim().isEmpty
      ? 'Annonce : (colle ici le texte ou joins les captures)'
      : 'Annonce :\n$text',
].join('\n\n');

/// Une valeur apportée par un import.
class ListingChange {
  const ListingChange({
    required this.key,
    required this.label,
    required this.value,
    required this.after,
    this.before,
    this.typedByUser = false,
  });
  final String key;
  final String label;
  final Object value;
  final String after;

  /// Valeur actuelle, différente ; null si elle était inconnue.
  final String? before;

  /// La valeur actuelle a été saisie à la main.
  final bool typedByUser;

  /// Une valeur saisie n'est remplacée que si l'utilisateur le demande.
  bool get acceptedByDefault => before == null || !typedByUser;
}

/// Contenu lu d'un JSON `annonce-v1`.
class ListingDraft {
  const ListingDraft({
    required this.values,
    this.url = '',
    this.reference = '',
    this.warnings = const [],
  });

  /// Valeurs connues seulement, par clé JSON de [Listing].
  final Map<String, Object> values;
  final String url;
  final String reference;

  /// Valeurs ignorées, avec la raison.
  final List<String> warnings;

  /// Différences avec la fiche ; les valeurs identiques n'y sont pas.
  List<ListingChange> changesFor(Listing l) => [
    for (final e in values.entries) ?_change(l, e.key, e.value),
  ];

  static ListingChange? _change(Listing l, String key, Object value) {
    final before = l.valueOf(key);
    final after = l.withValues({key: value}).valueOf(key);
    if (after == null || jsonEncode(before) == jsonEncode(after)) return null;
    return ListingChange(
      key: key,
      label: listingFieldLabels[key] ?? key,
      value: value,
      after: listingValueText(key, after),
      before: before == null ? null : listingValueText(key, before),
      typedByUser: l.origins[key] == ValueOrigin.utilisateur,
    );
  }
}

const listingFieldLabels = {
  'type': 'Type',
  'city': 'Commune',
  'postalCode': 'Code postal',
  'inseeCode': 'Code INSEE',
  'address': 'Adresse',
  'priceCents': 'Prix affiché',
  'feesPaidBy': 'Honoraires à la charge de',
  'feesCents': 'Honoraires',
  'livingArea': 'Surface habitable',
  'landArea': 'Terrain',
  'rooms': 'Pièces',
  'levels': 'Niveaux',
  'year': 'Année de construction',
  'dpe': 'DPE',
  'ges': 'GES',
  'heating': 'Chauffage',
  'propertyTaxCents': 'Taxe foncière par an',
  'coOwnership': 'Copropriété',
  'existingUnits': 'Logements existants',
  'currentRentCents': 'Loyers actuels par mois',
  'condition': 'État',
  'spaces': 'Espaces en plus',
  'divisionClues': 'Indices de division',
  'alerts': 'Alertes',
  'worksClues': 'Travaux cités',
  'toCheck': 'À vérifier',
};

/// Nom d'un élément relevé ; un type hors catalogue s'affiche tel quel.
String findingLabel(FindingFamily family, String code) {
  if (family == FindingFamily.travaux) {
    for (final (end, state) in [
      ('_a_refaire', 'à refaire'),
      ('_refaite', 'refaite'),
    ]) {
      if (code.endsWith(end)) {
        final base = code.substring(0, code.length - end.length);
        return '${findingLabel(family, base)} $state';
      }
    }
  }
  final known = findingType(family, code)?.label;
  if (known != null) return known;
  final s = code.replaceAll('_', ' ').trim();
  return s.isEmpty ? family.label : s[0].toUpperCase() + s.substring(1);
}

String areaText(double v) => '${Pct.toInput(v)} m²';

/// « Dépendance, 50 m² », ou « Grange, surface à demander ».
String spaceText(ListingSpace s) => [
  findingLabel(FindingFamily.espace, s.type),
  s.surface == null
      ? 'surface à demander'
      : '${areaText(s.surface!)}${s.surfaceSource == 'estimee' ? ' (estimée)' : ''}',
  if (s.height != null) 'hauteur ${Pct.toInput(s.height!)} m',
].join(', ');

/// Texte d'une valeur de la fiche, pour l'afficher ou la comparer.
String listingValueText(String key, Object value) => switch (key) {
  'type' => ListingType.fromName(value).label,
  'condition' => ListingCondition.fromCode(value).label,
  'priceCents' ||
  'feesCents' ||
  'propertyTaxCents' ||
  'currentRentCents' => moneyShort((value as num).toInt()),
  'livingArea' || 'landArea' => areaText((value as num).toDouble()),
  'coOwnership' => value == true ? 'Oui' : 'Non',
  'feesPaidBy' => value == 'acquereur' ? 'l’acquéreur' : 'le vendeur',
  'spaces' => [
    for (final s in value as List)
      spaceText(ListingSpace.fromJson((s as Map).cast<String, Object?>())),
  ].join(' ; '),
  'divisionClues' || 'alerts' || 'worksClues' => [
    for (final c in value as List)
      findingLabel(findingKeys[key]!, '${(c as Map)['type']}'),
  ].join(' ; '),
  'toCheck' => (value as List).join(' ; '),
  _ => '$value',
};

/// Lit un JSON `annonce-v1`, même entouré de texte. Lève [FormatException]
/// avec un message en français s'il est inutilisable.
ListingDraft parseListingJson(String pasted) {
  final start = pasted.indexOf('{'), end = pasted.lastIndexOf('}');
  if (start < 0 || end < start) {
    throw const FormatException('Aucun JSON trouvé dans le texte collé.');
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(pasted.substring(start, end + 1));
  } on FormatException {
    throw const FormatException(
      'Le JSON est incomplet ou mal formé : recopiez toute la réponse.',
    );
  }
  if (decoded is! Map || decoded['format'] != listingFormat) {
    throw const FormatException('Ce JSON n’est pas au format annonce-v1.');
  }
  final Map<Object?, Object?> data = decoded;

  final values = <String, Object>{};
  final warnings = <String>[];

  String? text(Object? v) {
    final s = v is String ? withoutContacts(v).trim() : '';
    return s.isEmpty || s == 'null' ? null : s;
  }

  double? number(String field, Object? v, {bool zero = false}) {
    if (v == null || v == '') return null;
    final n = v is num
        ? v.toDouble()
        : v is String
        ? double.tryParse(
            v
                .replaceAll(RegExp(r'[\s\u00a0\u202f€]|m²'), '')
                .replaceAll(',', '.'),
          )
        : null;
    if (n == null || !n.isFinite) {
      warnings.add('« $field » : valeur illisible, laissée inconnue.');
      return null;
    }
    if (n < 0 || (n == 0 && !zero)) {
      warnings.add('« $field » : $v ignoré, laissé inconnu.');
      return null;
    }
    return n;
  }

  void put(String key, Object? value) {
    if (value != null) values[key] = value;
  }

  void cents(String key, String field) {
    final n = number(field, data[field]);
    if (n != null) values[key] = (n * 100).round();
  }

  void integer(String key, String field, {bool zero = false}) {
    final n = number(field, data[field], zero: zero);
    if (n != null) values[key] = n.round();
  }

  void choice(String key, String field, Iterable<String> allowed) {
    final v = text(data[field]);
    if (v == null || v == 'inconnu') return;
    if (allowed.contains(v)) {
      values[key] = v;
    } else {
      warnings.add('« $field » : « $v » non reconnu, laissé inconnu.');
    }
  }

  choice('type', 'type', ListingType.values.map((t) => t.name));
  put('city', text(data['commune']));
  final insee = data['code_insee'] == null ? null : '${data['code_insee']}';
  if (insee != null && RegExp(r'^\d[\dAB]\d{3}$').hasMatch(insee)) {
    values['inseeCode'] = insee;
  }
  put('address', text(data['adresse']));
  cents('priceCents', 'prix');
  choice('feesPaidBy', 'honoraires_charge', const ['vendeur', 'acquereur']);
  cents('feesCents', 'honoraires');
  put('livingArea', number('surface_habitable', data['surface_habitable']));
  put('landArea', number('surface_terrain', data['surface_terrain']));
  integer('rooms', 'pieces');
  integer('levels', 'niveaux');
  integer('year', 'annee');
  for (final (key, field) in [('dpe', 'dpe'), ('ges', 'ges')]) {
    final v = text(data[field])?.toUpperCase();
    if (v == null) continue;
    if (RegExp(r'^[A-G]$').hasMatch(v)) {
      values[key] = v;
    } else {
      warnings.add('« $field » : « $v » non reconnu, laissé inconnu.');
    }
  }
  put('heating', text(data['chauffage']));
  cents('propertyTaxCents', 'taxe_fonciere');
  if (data['copropriete'] case final bool b) values['coOwnership'] = b;
  integer('existingUnits', 'nb_logements_existants', zero: true);
  cents('currentRentCents', 'loyers_actuels_mensuels');
  choice('condition', 'etat', ListingCondition.values.map((c) => c.code));

  Iterable<Map> maps(String field) =>
      (data[field] is List ? data[field] as List : const []).whereType<Map>();
  final spaces = [
    for (final s in maps('espaces'))
      if (text(s['type']) case final type?)
        () {
          final surface = number('espaces.surface', s['surface']);
          final source = text(s['surface_source']) ?? '';
          return ListingSpace(
            type: type,
            surface: surface,
            surfaceSource: surface == null
                ? 'inconnue'
                : const ['annonce', 'estimee', 'mesuree'].contains(source)
                ? source
                : 'annonce',
            height: number('espaces.hauteur', s['hauteur']),
            excerpt: text(s['extrait']) ?? '',
          ).toJson();
        }(),
  ];
  if (spaces.isNotEmpty) values['spaces'] = spaces;
  for (final (key, field, family) in [
    ('divisionClues', 'indices_division', FindingFamily.division),
    ('alerts', 'alertes', FindingFamily.alerte),
  ]) {
    final clues = [
      for (final c in maps(field))
        if (text(c['type']) case final type?)
          ListingClue(
            type: findingType(family, type)?.code ?? type,
            excerpt: text(c['extrait']) ?? '',
          ).toJson(),
    ];
    if (clues.isNotEmpty) values[key] = clues;
  }
  final checks = [
    if (data['a_verifier'] case final List l)
      for (final x in l) ?text(x),
  ];
  if (checks.isNotEmpty) values['toCheck'] = checks;

  final url = data['url'] is String ? (data['url'] as String).trim() : '';
  return ListingDraft(
    values: values,
    url: webLink(url) == null ? '' : url,
    reference: text(data['reference']) ?? '',
    warnings: warnings,
  );
}

/// Applique les valeurs acceptées d'un import, et complète le lien s'il manque.
Listing applyDraft(
  Listing l,
  ListingDraft draft,
  Set<String> accepted, {
  DateTime? now,
}) {
  final date = now ?? DateTime.now();
  final sources = List.of(l.sources);
  if (sources.isEmpty && (draft.url.isNotEmpty || draft.reference.isNotEmpty)) {
    sources.add(ListingSource(firstSeen: date, lastSeen: date));
  }
  if (sources.isNotEmpty) {
    final s = sources.first;
    final url = s.url.isEmpty ? draft.url : s.url;
    sources[0] = s.copyWith(
      url: url,
      site: siteOf(url),
      reference: s.reference.isEmpty ? draft.reference : s.reference,
    );
  }
  return l
      .withValues(
        {
          for (final e in draft.values.entries)
            if (accepted.contains(e.key)) e.key: e.value,
        },
        origin: ValueOrigin.annonce,
        now: date,
      )
      .withValues({
        'sources': [for (final s in sources) s.toJson()],
      }, now: date);
}
