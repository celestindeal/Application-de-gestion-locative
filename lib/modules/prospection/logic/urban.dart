import '../models/listing.dart';
import '../models/listing_checks.dart';
import 'listing_catalog.dart';
import 'zone.dart';

/// Rappel fixe, affiché avec toute lecture du zonage.
const urbanReminder =
    'Seule une réponse écrite de la mairie (certificat d’urbanisme '
    'opérationnel) fait foi.';

/// Lieu à contrôler : le point de l'adresse, sinon la commune, sinon vide.
String checksKey(Listing l, String cityCode) {
  final p = l.currentPlace;
  return p != null && p.hasPoint
      ? '${p.lon},${p.lat},${p.precision.name}'
      : cityCode.isEmpty
      ? ''
      : 'insee:$cityCode';
}

/// Ce que dit une zone pour ce bien.
class ZoneReading {
  const ZoneReading(this.zone, this.rule, this.level, this.text);
  final PluZone zone;
  final CommuneRule? rule;

  /// [FindingLevel.rouge] seulement pour une règle confirmée par
  /// l'utilisateur ; `orange` : à vérifier avant tout ; `info` sinon.
  final FindingLevel level;
  final String text;
}

/// Règle de [rules] pour cette zone : le nom exact d'abord, puis la zone dont
/// elle est un secteur (« UA » vaut pour « UAa », « A » jamais pour « AU »).
CommuneRule? ruleFor(List<CommuneRule> rules, String city, String zone) {
  final name = normalizeCity(city);
  if (name.isEmpty) return null;
  CommuneRule? wider;
  for (final r in rules) {
    if (normalizeCity(r.city) != name) continue;
    for (final z in r.zones.split(RegExp(r'[,;\s]+'))) {
      if (z.isEmpty) continue;
      if (z.toLowerCase() == zone.toLowerCase()) return r;
      if (zone.startsWith(z) &&
          RegExp(r'^[a-z0-9]').hasMatch(zone.substring(z.length))) {
        wider ??= r;
      }
    }
  }
  return wider;
}

ZoneReading readZone(PluZone z, Listing l, List<CommuneRule> rules) {
  final rule = ruleFor(rules, l.city, z.code);
  final several = (l.existingUnits ?? 1) > 1;
  final kind = z.kind.toUpperCase();
  final natural = kind.startsWith('N') || kind == 'A' || z.kind == 'Ah';
  if (several && (natural || rule?.extraUnit == ExtraUnitRule.refuse)) {
    return ZoneReading(
      z,
      rule,
      FindingLevel.info,
      'Rien à créer si les logements existants sont légaux : à vérifier.',
    );
  }
  if (rule?.extraUnit == ExtraUnitRule.refuse) {
    return rule!.confirmed
        ? ZoneReading(
            z,
            rule,
            FindingLevel.rouge,
            'Logement supplémentaire refusé.',
          )
        : ZoneReading(
            z,
            rule,
            FindingLevel.orange,
            'Logement supplémentaire très probablement refusé.',
          );
  }
  if (natural) {
    return ZoneReading(
      z,
      rule,
      FindingLevel.orange,
      'Logement supplémentaire très probablement refusé.',
    );
  }
  return ZoneReading(
    z,
    rule,
    FindingLevel.info,
    kind.startsWith('AU')
        ? 'À vérifier en mairie.'
        : kind.startsWith('U')
        ? 'Logement en principe admis : vérifier stationnement et règlement.'
        : 'Zone non reconnue : lire le règlement.',
  );
}

/// Urbanisme et risques d'une annonce.
class UrbanView {
  UrbanView(this.listing, this.rules, String cityCode)
    : checks = listing.checks?.key == checksKey(listing, cityCode)
          ? listing.checks
          : null;

  final Listing listing;
  final List<CommuneRule> rules;

  /// Contrôles, s'ils valent encore pour ce lieu.
  final ListingChecks? checks;

  /// Le point est celui du bien, pas celui de la rue.
  bool get exact => listing.currentPlace?.precision == PlacePrecision.exacte;

  /// Zones possibles, ou la seule retenue par l'utilisateur.
  late final List<ZoneReading> zones = [
    for (final z in checks?.zones ?? const <PluZone>[])
      if ((checks?.chosenZone ?? '').isEmpty || z.code == checks!.chosenZone)
        readZone(z, listing, rules),
  ];

  /// Plusieurs zones possibles : on ne choisit pas à la place de
  /// l'utilisateur.
  bool get uncertain => zones.length > 1;

  bool _all(bool Function(ZoneReading) test) =>
      zones.isNotEmpty && zones.every(test);

  /// Règle confirmée qui refuse le projet partout où le bien peut être.
  bool get refused => _all((z) => z.level == FindingLevel.rouge);

  /// Raisons de creuser avant de visiter ; vide si l'utilisateur a vérifié.
  List<String> get doubts {
    if (refused || (checks?.verified ?? false)) return const [];
    return [
      if (_all((z) => z.level != FindingLevel.info))
        'zone ${zones.map((z) => z.zone.code).join(' ou ')} : logement '
            'supplémentaire très probablement refusé'
      else if (zones.any((z) => z.level != FindingLevel.info))
        'zone du PLU à préciser',
      // À l'échelle de la commune, un risque ne dit rien du bien.
      if (listing.currentPlace?.hasPoint ?? false)
        for (final r in checks?.risks ?? const <PlaceRisk>[])
          if (r.isMajor) 'risque à vérifier : ${r.label.toLowerCase()}',
    ];
  }
}
