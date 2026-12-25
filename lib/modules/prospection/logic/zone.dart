import '../models/listing.dart';
import '../models/prospect_settings.dart';
import '../models/travel_table.dart';

/// Place d'une annonce par rapport à la zone de recherche.
enum ZoneState {
  inside('Dans la zone'),
  margin('Juste à côté'),
  outside('Hors zone'),
  excluded('Commune exclue'),
  unknown('Temps inconnu');

  const ZoneState(this.label);
  final String label;
}

/// Temps en voiture, correction comprise. [approximate] : jusqu'à la mairie ou
/// à la rue, pas jusqu'au bien.
typedef TravelTime = ({double minutes, bool approximate});

/// Arrondi à la minute supérieure : un trajet au-delà de la limite ne s'affiche
/// jamais comme égal à elle.
String travelLabel(TravelTime? t) => t == null
    ? 'Temps inconnu'
    : '${t.approximate ? '≈ ' : ''}${t.minutes.ceil()} min';

/// Nom comparable : sans accents, tirets ni « Saint » abrégé.
String normalizeCity(String s) {
  const from = 'àâäáãçéèêëíìîïñóòôöõúùûüÿœæ';
  const to = 'aaaaaceeeeiiiinooooouuuuy';
  final b = StringBuffer();
  for (final c in s.toLowerCase().split('')) {
    final i = from.indexOf(c);
    b.write(
      c == 'œ'
          ? 'oe'
          : c == 'æ'
          ? 'ae'
          : i >= 0
          ? to[i]
          : c,
    );
  }
  return b
      .toString()
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim()
      .split(' ')
      .map(
        (w) => switch (w) {
          'st' => 'saint',
          'ste' => 'sainte',
          _ => w,
        },
      )
      .join(' ');
}

/// Un point est-il dans ce contour ? (Règle du nombre de traversées.)
bool insideOutline((double, double) point, List<(double, double)> ring) {
  var inside = false;
  for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    final (xi, yi) = ring[i];
    final (xj, yj) = ring[j];
    if ((yi > point.$2) != (yj > point.$2) &&
        point.$1 < (xj - xi) * (point.$2 - yi) / (yj - yi) + xi) {
      inside = !inside;
    }
  }
  return inside;
}

/// Filtre des annonces par temps de trajet. Calcul pur sur la table
/// enregistrée : aucun appel réseau.
class Zone {
  Zone(this.settings, this.table)
    : _byCode = {
        for (final c in table?.communes ?? const <CommuneTravel>[]) c.code: c,
      } {
    for (final c in _byCode.values) {
      (_byName[normalizeCity(c.name)] ??= []).add(c);
    }
  }

  final ProspectSettings settings;
  final TravelTable? table;
  final Map<String, CommuneTravel> _byCode;
  final Map<String, List<CommuneTravel>> _byName = {};

  /// Commune d'après son nom, null si elle est inconnue ou ambiguë.
  CommuneTravel? findCommune(String city, {String postalCode = ''}) {
    final same = _byName[normalizeCity(city)] ?? const [];
    if (postalCode.isEmpty) return same.length == 1 ? same.first : null;
    final exact = same.where((c) => c.postalCodes.contains(postalCode));
    return exact.length == 1 ? exact.first : null;
  }

  CommuneTravel? communeOf(Listing l) =>
      _byCode[l.inseeCode] ??
      (l.inseeCode.isEmpty
          ? findCommune(l.city, postalCode: l.postalCode)
          : null);

  double? correctedMinutes(CommuneTravel c) =>
      c.minutes == null ? null : c.minutes! * settings.correction;

  TravelTime? travelOf(Listing l) {
    final p = l.currentPlace;
    if (p?.minutes != null && p!.originKey == table?.originKey) {
      return (
        minutes: p.minutes! * settings.correction,
        approximate: p.precision != PlacePrecision.exacte,
      );
    }
    final c = communeOf(l);
    final m = c == null ? null : correctedMinutes(c);
    return m == null ? null : (minutes: m, approximate: true);
  }

  /// Ordre de priorité : exclue, ajoutée de force, temps de trajet.
  ZoneState _state(String code, double? minutes, int? maxMinutes) {
    final max = maxMinutes ?? settings.maxMinutes;
    if (settings.excluded.contains(code)) return ZoneState.excluded;
    if (settings.included.contains(code)) return ZoneState.inside;
    if (minutes == null) return ZoneState.unknown;
    if (minutes <= max) return ZoneState.inside;
    if (minutes <= max + settings.marginMinutes) return ZoneState.margin;
    return ZoneState.outside;
  }

  /// [maxMinutes] : pour essayer une autre position du curseur.
  ZoneState stateOf(Listing l, {int? maxMinutes}) => _state(
    communeOf(l)?.code ?? l.inseeCode,
    travelOf(l)?.minutes,
    maxMinutes,
  );

  ZoneState stateOfCommune(CommuneTravel c, {int? maxMinutes}) =>
      _state(c.code, correctedMinutes(c), maxMinutes);

  int countInside(Iterable<Listing> listings, int maxMinutes) => listings
      .where((l) => stateOf(l, maxMinutes: maxMinutes) == ZoneState.inside)
      .length;
}

/// Correction à appliquer pour qu'un trajet connu ([realMinutes]) corresponde
/// au temps de l'IGN. Null si le calcul n'a pas de sens.
double? correctionFor({
  required double? ignMinutes,
  required double? realMinutes,
}) {
  if (ignMinutes == null || realMinutes == null) return null;
  if (ignMinutes <= 0 || realMinutes <= 0) return null;
  return (realMinutes / ignMinutes * 100).round() / 100;
}
