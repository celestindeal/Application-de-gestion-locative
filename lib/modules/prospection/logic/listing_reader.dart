import '../models/listing.dart';
import '../models/travel_table.dart';
import 'listing_catalog.dart';
import 'zone.dart' show normalizeCity;

/// Lecture d'une annonce par mots-clés, sans aucun service. Chaque élément
/// garde l'extrait qui le justifie ; ce qui n'est pas écrit reste inconnu.
class ListingReading {
  const ListingReading(this.values);

  /// Valeurs trouvées, par clé JSON de [Listing].
  final Map<String, Object> values;
}

/// Texte comparable, de même longueur que l'original : les positions servent
/// à retrouver les extraits.
String _fold(String s) {
  const from = 'àâäáãåçéèêëíìîïñóòôöõúùûüÿ²’‘ʼ`-\u2011\u2013\u00a0\u202f\t';
  const to = 'aaaaaaceeeeiiiinooooouuuuy2          ';
  final b = StringBuffer();
  for (final c in s.toLowerCase().split('')) {
    final i = from.indexOf(c);
    b.write(
      i >= 0
          ? to[i]
          : c == "'"
          ? ' '
          : c,
    );
  }
  return b.toString();
}

const _number = r'(\d{1,3}(?:[ .]\d{3})+(?:,\d+)?|\d+(?:[.,]\d+)?)';

double? _parse(String s) {
  var t = s.replaceAll(' ', '');
  // « 1.200 » : point de milliers ; « 98.30 » : décimales.
  if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(t)) t = t.replaceAll('.', '');
  return double.tryParse(t.replaceAll(',', '.'));
}

/// Une expression trouvée dans le texte.
class _Hit {
  _Hit(this.type, this.start, this.end);
  final FindingType type;
  final int start;
  final int end;
}

class _Reader {
  _Reader(this.source, this.dictionary) : text = _fold(source);

  final String source;
  final String text;

  /// Expressions modifiées par l'utilisateur, par clé de type.
  final Map<String, List<String>> dictionary;

  static final _clauseEnd = RegExp(r'[,;:.()\n!?•/]|\bavec\b|\bet\b|\bplus\b');

  /// Début de la proposition qui contient [at]. Un point ou une virgule entre
  /// deux chiffres ne coupe pas.
  int _clauseStart(int at) {
    var start = 0;
    for (final m in _clauseEnd.allMatches(text)) {
      if (m.start >= at) break;
      if (_inNumber(m)) continue;
      start = m.end;
    }
    return start;
  }

  int _clauseStop(int from) {
    for (final m in _clauseEnd.allMatches(text, from)) {
      if (!_inNumber(m)) return m.start;
    }
    return text.length;
  }

  bool _inNumber(Match m) =>
      m.start > 0 &&
      m.end < text.length &&
      RegExp(r'^\d[,.]\d$').hasMatch(text.substring(m.start - 1, m.end + 1));

  static final _negation = RegExp(
    r"\b(sans|ni|aucune?|pas d[e ]?|absence de|absence d)\s+(?:(?!avec|mais|puis)\w+\s+){0,2}$",
  );
  static final _nearby = RegExp(
    r'\b(proche|proches|proximite|pres|cote|voisin|voisine|face|derriere)\s+(?:(?!avec|mais|dispose)\w+\s+){0,3}$',
  );

  bool _negated(int at) {
    final before = text.substring(_clauseStart(at), at);
    if (_negation.hasMatch(before)) return true;
    // « Sans garage ni cave », « sans garage et cave » : la négation passe.
    return false;
  }

  bool _elsewhere(int at, int end) {
    final before = text.substring(_clauseStart(at), at);
    return _nearby.hasMatch(before) ||
        RegExp(r'^\s+automobile').hasMatch(text.substring(end));
  }

  static RegExp _pattern(String expression) {
    final words = _fold(expression)
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .map((w) => '${RegExp.escape(w)}(?:e?s|e|x)?')
        .join(r'\s+');
    return RegExp('(?<![a-z0-9])$words(?![a-z0-9])');
  }

  List<_Hit> hits(FindingFamily family) {
    final found = <_Hit>[];
    for (final t in findingCatalog) {
      if (t.family != family) continue;
      for (final e in dictionary[t.key] ?? t.expressions) {
        if (e.trim().isEmpty) continue;
        for (final m in _pattern(e).allMatches(text)) {
          // L'expression porte parfois sa propre négation : « aucun travaux ».
          if (_negated(m.start)) continue;
          found.add(_Hit(t, m.start, m.end));
        }
      }
    }
    found.sort((a, b) => a.start.compareTo(b.start));
    // « Grenier » dans « grenier aménageable » : l'expression la plus longue.
    return [
      for (final h in found)
        if (!found.any(
          (o) =>
              !identical(o, h) &&
              o.start <= h.start &&
              o.end >= h.end &&
              (o.end - o.start) > (h.end - h.start),
        ))
          h,
    ];
  }

  /// Mots exacts de l'annonce autour d'une expression.
  String excerpt(int start, int end) {
    var a = start, b = end;
    while (a > 0 && !RegExp(r'[.\n;!?]').hasMatch(source[a - 1])) {
      a--;
      if (start - a > 60) break;
    }
    while (b < source.length &&
        !(RegExp(r'[.\n;!?]').hasMatch(source[b]) &&
            !(source[b] == '.' &&
                b + 1 < source.length &&
                RegExp(r'\d').hasMatch(source[b + 1])))) {
      b++;
      if (b - end > 60) break;
    }
    // Pas de mot coupé aux extrémités.
    while (a > 0 && a < start && !RegExp(r'\s').hasMatch(source[a - 1])) {
      a++;
    }
    while (b < source.length && b > end && !RegExp(r'\s').hasMatch(source[b])) {
      if (RegExp(r'[.\n;!?]').hasMatch(source[b])) break;
      b--;
    }
    return source.substring(a, b).replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static final _area = RegExp('$_number\\s*(?:m2|m\\b|metres? carres?)');
  static final _rooms = RegExp(
    r'\b(sejour|salon|cuisine|chambre|piece de vie|piece|bureau|entree|mezzanine|suite|bains?|salle|hall|buanderie|cellier|cheminee|couloir|palier)s?\b',
  );
  static final _land = RegExp(
    r'\b(terrain|parcelle|jardin|cour|exterieur|clos|arbore|foncier)s?\b',
  );
  static final _living = RegExp(
    r'\b(habitables?|carrez|maison|appartement|logement|immeuble|villa|surface|superficie|bien)\b',
  );

  /// Range chaque surface : habitable, terrain, espace, ou pièce (ignorée).
  ({double? living, double? land, Map<_Hit, double> spaces}) areas(
    List<_Hit> spaceHits,
  ) {
    double? explicit, first, land;
    final spaces = <_Hit, double>{};
    for (final m in _area.allMatches(text)) {
      final value = _parse(m.group(1)!);
      if (value == null || value <= 0) continue;
      // « 1,60 m » est une hauteur, pas une surface.
      if (!m.group(0)!.contains('m2') && !m.group(0)!.contains('carre')) {
        continue;
      }
      final from = _clauseStart(m.start), to = _clauseStop(m.end);
      final before = text.substring(from, m.start);
      final after = text.substring(m.end, to);
      if (RegExp(r'(€|euros?)\s*(par|/)?\s*$').hasMatch(before)) continue;
      // Juste après la mesure (« 70 m² habitables », « 270 m² de terrain »).
      final near = RegExp(r'^\s*(?:(?:de|d|du|en)\s+)?(\w+(?:\s+\w+)?)')
          .firstMatch(after);
      final afterStart = m.end + (near == null ? 0 : near.start);
      if (RegExp(r'^\s*(habitables?|carrez|loi)').hasMatch(after) ||
          RegExp(r'\bhabitables?\b').hasMatch(before)) {
        explicit ??= value;
        continue;
      }
      _Hit? space;
      for (final h in spaceHits) {
        if (h.start >= from && h.end <= m.start) space = h;
      }
      final landBefore = _last(_land, before),
          roomBefore = _last(_rooms, before);
      final spaceBefore = space == null ? -1 : space.start - from;
      if (space != null &&
          spaceBefore > landBefore &&
          spaceBefore > roomBefore) {
        spaces.putIfAbsent(space, () => value);
        continue;
      }
      if (landBefore >= 0 && landBefore > roomBefore) {
        land ??= value;
        continue;
      }
      if (roomBefore >= 0) continue;
      // Rien avant : le mot qui suit (« 50 m² de dépendance »).
      final next = near == null
          ? null
          : spaceHits
                .where(
                  (h) =>
                      h.start >= afterStart &&
                      h.start <= m.end + 14 &&
                      h.end <= to,
                )
                .firstOrNull;
      if (next != null && !_living.hasMatch(before)) {
        spaces.putIfAbsent(next, () => value);
        continue;
      }
      if (near != null && _land.hasMatch(near.group(1)!)) {
        land ??= value;
        continue;
      }
      if (near != null &&
          _rooms.hasMatch(near.group(1)!) &&
          !_living.hasMatch(before)) {
        continue;
      }
      if (value >= 9) first ??= value;
    }
    return (living: explicit ?? first, land: land, spaces: spaces);
  }

  static int _last(RegExp r, String s) {
    var at = -1;
    for (final m in r.allMatches(s)) {
      at = m.start;
    }
    return at;
  }

  /// Hauteur indiquée après un espace et avant le suivant, dans la phrase.
  double? height(_Hit h, List<_Hit> spaceHits) {
    var end = (h.end + 90).clamp(0, text.length);
    for (final o in spaceHits) {
      if (o.start >= h.end && o.start < end) end = o.start;
    }
    final stop = RegExp(r'\.\s|\n').firstMatch(text.substring(h.end, end));
    if (stop != null) end = h.end + stop.start;
    final around = text.substring(h.end, end);
    final m =
        RegExp(
          r'(?:hauteur|sous plafond)[^\d]{0,25}(\d(?:[.,]\d{1,2})?)\s*m(?!2)',
        ).firstMatch(around) ??
        RegExp(
          r'(\d[.,]\d{1,2})\s*m(?!2)\s*(?:de hauteur|de haut|sous plafond)',
        ).firstMatch(around);
    return m == null ? null : _parse(m.group(1)!);
  }

  static final _done = RegExp(
    r'\b(refaite?|neuve?|recente?|revisee?|renovee?|bon etat|aux normes|remise a neuf|changee?)\b',
  );
  static final _toDo = RegExp(
    r'\b(a refaire|a prevoir|a revoir|a reviser|a reprendre|vetuste|usagee?|usee?|fuites?|non conforme|a mettre aux normes|a remettre)\b',
  );

  /// Postes de travaux ; toiture et électricité seulement si leur état est dit.
  List<ListingClue> works(List<_Hit> found) {
    final out = <String, ListingClue>{};
    for (final h in found) {
      var code = h.type.code;
      if (code == 'toiture' || code == 'electricite') {
        final around = text.substring(
          _clauseStart(h.start),
          _clauseStop(h.end),
        );
        if (_toDo.hasMatch(around)) {
          code = '${code}_a_refaire';
        } else if (_done.hasMatch(around)) {
          code = '${code}_refaite';
        } else {
          continue;
        }
      }
      out.putIfAbsent(
        code,
        () => ListingClue(type: code, excerpt: excerpt(h.start, h.end)),
      );
    }
    return out.values.toList();
  }

  int? _int(String pattern) {
    final m = RegExp(pattern).firstMatch(text);
    return m == null ? null : int.tryParse(m.group(1)!);
  }

  int? _euros(String pattern, {num min = 1}) {
    for (final m in RegExp(pattern).allMatches(text)) {
      final v = _parse(m.group(1)!);
      if (v != null && v >= min) return (v * 100).round();
    }
    return null;
  }

  ListingReading read() {
    final values = <String, Object>{};
    void put(String key, Object? value) {
      if (value != null) values[key] = value;
    }

    // Le plus lourd l'emporte ; « toiture à refaire » ne dit rien du reste.
    final states = hits(FindingFamily.etat);
    for (final t in findingCatalog.where(
      (t) => t.family == FindingFamily.etat,
    )) {
      if (states.any((h) => h.type == t)) {
        values['condition'] = t.code;
        break;
      }
    }

    final spaceHits = [
      for (final h in hits(FindingFamily.espace))
        if (!_elsewhere(h.start, h.end)) h,
    ];
    final measured = areas(spaceHits);
    put('livingArea', measured.living);
    put('landArea', measured.land);

    final spaces = <ListingSpace>[];
    for (final h in spaceHits) {
      final surface = measured.spaces[h];
      final same = spaces.indexWhere(
        (s) => s.type == h.type.code && (surface == null || s.surface == null),
      );
      final tail = text.substring(h.end, (h.end + 30).clamp(0, text.length));
      final space = ListingSpace(
        type: h.type.code,
        surface: surface,
        surfaceSource: surface == null ? 'inconnue' : 'annonce',
        height: height(h, spaceHits),
        excerpt: excerpt(h.start, h.end),
        // « Combles aménagés » : peut-être déjà dans la surface habitable.
        inLiving: RegExp(r'^\s+(\w+\s+)?amenagee?s?\b').hasMatch(tail)
            ? null
            : false,
      );
      if (same < 0) {
        spaces.add(space);
      } else if (surface != null || spaces[same].height == null) {
        // Deuxième mention du même espace : on garde la plus précise.
        if (surface != null || space.height != null) {
          spaces[same] = spaces[same].copyWith(
            surface: surface ?? spaces[same].surface,
            surfaceSource: surface == null ? null : 'annonce',
            height: space.height ?? spaces[same].height,
            excerpt: surface == null ? null : space.excerpt,
          );
        }
      }
    }
    if (spaces.isNotEmpty) {
      values['spaces'] = [for (final s in spaces) s.toJson()];
    }

    List<ListingClue> clues(FindingFamily family) {
      final out = <String, ListingClue>{};
      for (final h in hits(family)) {
        if (_elsewhere(h.start, h.end)) continue;
        out.putIfAbsent(
          h.type.code,
          () =>
              ListingClue(type: h.type.code, excerpt: excerpt(h.start, h.end)),
        );
      }
      return out.values.toList();
    }

    for (final (key, list) in [
      ('worksClues', works(hits(FindingFamily.travaux))),
      ('divisionClues', clues(FindingFamily.division)),
      ('alerts', clues(FindingFamily.alerte)),
    ]) {
      if (list.isNotEmpty) values[key] = [for (final c in list) c.toJson()];
    }
    if (values['alerts'] case final List a
        when a.any((c) => (c as Map)['type'] == 'copropriete')) {
      values['coOwnership'] = true;
    }

    put('rooms', _int(r'\b(\d{1,2})\s+pieces?\b') ?? _int(r'\b[tf]\s?(\d)\b'));
    put(
      'levels',
      _int(r'\bsur\s+(\d)\s+niveaux\b') ?? _int(r'\b(\d)\s+niveaux\b'),
    );
    final year = _int(
      r'\b(?:construite?|construction|batie?|annee|datant)\b[^\d.]{0,20}(1[6-9]\d\d|20[0-4]\d)\b',
    );
    put('year', year);
    final dpe = RegExp(
      r'\b(?:dpe|classe energie|classe energetique|energie)\s*:?\s*(?:classe\s*)?([a-g])\b(?! ?\w)',
    ).firstMatch(text);
    put('dpe', dpe?.group(1)?.toUpperCase());
    final ges = RegExp(
      r'\b(?:ges|classe climat|climat)\s*:?\s*(?:classe\s*)?([a-g])\b(?! ?\w)',
    ).firstMatch(text);
    put('ges', ges?.group(1)?.toUpperCase());

    const euro = r'\s*(?:€|euros?|eur\b)';
    put(
      'propertyTaxCents',
      _euros('taxes? foncieres?[^\\d]{0,25}$_number$euro', min: 50),
    );
    final rent = _euros(
      '(?:loyers?|louee?s?)[^\\d]{0,30}$_number$euro(?!\\s*(?:/|par)\\s*an)',
      min: 100,
    );
    put('currentRentCents', rent != null && rent < 2000000 ? rent : null);
    // Prix : premier montant d'au moins 10 000 € hors honoraires et loyers.
    for (final m in RegExp('$_number$euro').allMatches(text)) {
      final v = _parse(m.group(1)!);
      final before = text.substring((m.start - 30).clamp(0, m.start), m.start);
      if (v == null || v < 10000) continue;
      if (RegExp(r'honoraire|loyer|travaux|hors|revenu').hasMatch(before)) {
        continue;
      }
      values['priceCents'] = (v * 100).round();
      break;
    }

    final title = text.substring(0, text.length.clamp(0, 160));
    final kinds = [
      for (final (word, type) in const [
        (r'\bimmeuble\b', ListingType.immeuble),
        (r'\b(maison|villa|pavillon|longere)\b', ListingType.maison),
        (r'\b(appartement|studio|duplex|[tf]\d)\b', ListingType.appartement),
        (r'\b(grange|corps de ferme)\b', ListingType.grange),
        (r'\blocal\b', ListingType.local),
        (r'\bterrain\b', ListingType.terrain),
      ])
        if (RegExp(word).firstMatch(title) case final m?) (m.start, type),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    if (kinds.isNotEmpty) values['type'] = kinds.first.$2.name;
    // « Appartement dans un immeuble » : l'immeuble n'est pas à vendre.
    if (kinds.firstOrNull?.$2 != ListingType.immeuble) {
      final rest = [
        for (final c in (values['divisionClues'] as List?) ?? const [])
          if ((c as Map)['type'] != 'immeuble') c,
      ];
      rest.isEmpty
          ? values.remove('divisionClues')
          : values['divisionClues'] = rest;
    }
    return ListingReading(values);
  }
}

/// Lit [source]. [dictionary] : expressions modifiées, par clé de type.
ListingReading readListing(
  String source, {
  Map<String, List<String>> dictionary = const {},
}) => source.trim().isEmpty
    ? const ListingReading({})
    : _Reader(source, dictionary).read();

/// Commune du bien : seulement si son nom touche son code postal (« Aigremont
/// 99102 »). Un nom seul peut n'être qu'une ville voisine.
({CommuneTravel commune, String postalCode})? communeInText(
  String source,
  List<CommuneTravel> communes,
) {
  final text = normalizeCity(source);
  for (final m in RegExp(r'\b\d{5}\b').allMatches(text)) {
    final before = text.substring(0, m.start).trimRight();
    final after = text.substring(m.end).trimLeft();
    CommuneTravel? best;
    for (final c in communes) {
      if (!c.postalCodes.contains(m.group(0))) continue;
      final name = normalizeCity(c.name);
      final touches =
          before == name ||
          before.endsWith(' $name') ||
          after == name ||
          after.startsWith('$name ');
      if (touches && name.length > (best?.name.length ?? 0)) best = c;
    }
    if (best != null) return (commune: best, postalCode: m.group(0)!);
  }
  return null;
}

/// Ajoute à la fiche ce que son texte dit. Une valeur déjà connue n'est jamais
/// remplacée, et un élément retiré par l'utilisateur ne revient pas.
Listing withReading(
  Listing l, {
  Map<String, List<String>> dictionary = const {},
  List<CommuneTravel> communes = const [],
  DateTime? now,
}) {
  final text = l.sources.map((s) => s.text).join('\n\n');
  final read = readListing(text, dictionary: dictionary).values;
  final changes = <String, Object?>{};
  if (l.city.isEmpty && l.origins['city'] != ValueOrigin.utilisateur) {
    final c = communeInText(text, communes);
    if (c != null) {
      changes['city'] = c.commune.name;
      if (l.postalCode.isEmpty) changes['postalCode'] = c.postalCode;
    }
  }
  for (final e in read.entries) {
    final family = findingKeys[e.key];
    if (family == null) {
      if (l.valueOf(e.key) == null &&
          l.origins[e.key] != ValueOrigin.utilisateur) {
        changes[e.key] = e.value;
      }
      continue;
    }
    final current = (l.toJson()[e.key] as List).cast<Map>();
    final known = {for (final c in current) c['type']};
    final added = [
      for (final x in (e.value as List).cast<Map>())
        if (!known.contains(x['type']) &&
            !l.removedFindings.contains('${family.name}:${x['type']}'))
          x,
    ];
    if (added.isNotEmpty) changes[e.key] = [...current, ...added];
  }
  return changes.isEmpty
      ? l
      : l.withValues(changes, origin: ValueOrigin.annonce, now: now);
}
