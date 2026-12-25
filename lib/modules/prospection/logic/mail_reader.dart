import '../models/listing.dart';
import '../models/received_mail.dart';
import 'listing_text.dart';
import 'mail_inbox.dart';

/// À augmenter quand un lecteur change : les mails encore à lire sont relus.
const mailReaderVersion = 1;

/// Une annonce lue dans un mail d'alerte. Une valeur absente reste nulle.
class MailListing {
  const MailListing({
    required this.url,
    this.reference = '',
    this.type = ListingType.inconnu,
    this.priceCents,
    this.livingArea,
    this.landArea,
    this.rooms,
    this.city = '',
    this.postalCode = '',
    this.details = '',
  });

  final String url;

  /// Numéro de l'annonce sur le site, vide si le lien n'en donne pas.
  final String reference;
  final ListingType type;
  final int? priceCents;
  final double? livingArea;
  final double? landArea;
  final int? rooms;
  final String city;
  final String postalCode;

  /// Le reste de l'encart, tel quel (« Cave », quartier).
  final String details;

  /// Valeurs connues, par clé JSON de [Listing].
  Map<String, Object?> get values => {
    if (type != ListingType.inconnu) 'type': type.name,
    'priceCents': ?priceCents,
    'livingArea': ?livingArea,
    'landArea': ?landArea,
    'rooms': ?rooms,
    if (city.isNotEmpty) 'city': city,
    if (postalCode.isNotEmpty) 'postalCode': postalCode,
  };
}

/// Annonces lues dans un mail. [others] : annonces que le mail annonce sans
/// les détailler, ou qu'on n'a pas su lire ; [moreUrl] mène à la liste
/// complète sur le site.
typedef MailReading = ({
  List<MailListing> listings,
  int others,
  String moreUrl,
});

const _nothing = (listings: <MailListing>[], others: 0, moreUrl: '');

/// Lit un mail d'alerte. Chaque lecteur a été écrit d'après de vrais mails : au
/// moindre doute (site inconnu, location, prix qui ne correspond pas au prix au
/// m²), l'annonce n'est pas lue et le mail reste « à lire ».
///
/// [knownCity] : la commune existe-t-elle ? Sert aux titres libres, où rien ne
/// distingue une commune d'un autre mot.
MailReading readMail(ReceivedMail m, {bool Function(String city)? knownCity}) {
  final lines = [
    for (final l in m.text.split('\n'))
      if (l.trim().isNotEmpty)
        l.replaceAll(RegExp(r'[\u00a0\u202f\u2009]'), ' ').trim(),
  ];
  return switch (mailSite(m)) {
    'Leboncoin' => _leboncoin(m.subject, lines, knownCity ?? (_) => false),
    'Jinka' => _jinka(lines),
    _ => _nothing,
  };
}

/// En dessous, c'est un loyer ou une erreur, pas un prix de vente.
const _minSaleCents = 500000;

final _lbcLink = RegExp(r'^→ https://www\.leboncoin\.fr/vi/(\d{6,})\.htm');
final _price = RegExp(r'^(\d[\d ]*) €(?: +(\d[\d ]*) €/m²)?(?: +Pro)?$');

int _int(String s) => int.parse(s.replaceAll(' ', ''));
double _decimal(String s) => double.parse(s.replaceAll(',', '.'));

/// Le prix au m² affiché doit retomber sur prix ÷ surface.
bool _agrees(int priceCents, double? area, int? perSqm) =>
    perSqm == null ||
    area == null ||
    area <= 0 ||
    (priceCents / 100 / area - perSqm).abs() <= 1 + perSqm * 0.02;

MailReading _leboncoin(
  String subject,
  List<String> lines,
  bool Function(String) knownCity,
) {
  // Lignes de chaque encart : entre deux liens vers la même annonce.
  final blocks = <String, List<String>>{};
  String? current;
  for (final l in lines) {
    final id = _lbcLink.firstMatch(l)?.group(1);
    if (id != null) {
      current = id;
      blocks[id] ??= [];
    } else if (l.startsWith('→')) {
      current = null;
    } else if (current != null) {
      blocks[current]!.add(l);
    }
  }
  final alert = RegExp(r'^(\d+) nouveaux? biens? à vendre\b')
      .firstMatch(subject.trim());
  if (alert != null) {
    final read = [
      for (final b in blocks.entries) ?_leboncoinCard(b.key, b.value),
    ];
    final announced = _int(alert.group(1)!);
    final seen = announced > blocks.length ? announced : blocks.length;
    return (
      listings: read,
      others: seen - read.length,
      moreUrl: _linkAfter(lines, 'Voir toutes les nouvelles annonces'),
    );
  }
  // Vendeur suivi : un titre libre et un prix.
  if (subject.startsWith('Nouvelle annonce de ') && blocks.length == 1) {
    final b = blocks.entries.single;
    final one = _followedSeller(b.key, b.value, knownCity);
    if (one != null) return (listings: [one], others: 0, moreUrl: '');
  }
  return _nothing;
}

String _lbcUrl(String id) => 'https://www.leboncoin.fr/vi/$id.htm';

const _lbcTypes = {
  'Maison': ListingType.maison,
  'Appartement': ListingType.appartement,
  'Terrain': ListingType.terrain,
  // Immeuble, grange, local : le mail ne le dit pas.
  'Autre': ListingType.inconnu,
};

/// Encart d'une alerte : prix, « Maison · 5 pièces · 163 m² », terrain,
/// quartier, « Commune 99100 », bouton.
MailListing? _leboncoinCard(String id, List<String> lines) {
  final end = lines.indexOf("Voir l'annonce");
  if (end < 3) return null;
  final price = _price.firstMatch(lines[0]);
  final kind = lines[1].split(' · ');
  final place = RegExp(r'^(.+) (\d{5})$').firstMatch(lines[end - 1]);
  if (price == null || !_lbcTypes.containsKey(kind.first) || place == null) {
    return null;
  }
  double? living, land;
  int? rooms;
  for (final part in kind.skip(1)) {
    final r = RegExp(r'^(\d+) pièces?$').firstMatch(part);
    final a = RegExp(r'^(\d+(?:[.,]\d+)?) ?m²$').firstMatch(part);
    if (r != null) rooms = int.parse(r.group(1)!);
    if (a != null) living = _decimal(a.group(1)!);
  }
  final details = <String>[];
  for (final part in lines.sublist(2, end - 1).expand((l) => l.split(' · '))) {
    final t = RegExp(r'^Terrain : (\d+(?:[.,]\d+)?) ?m²$').firstMatch(part);
    if (t != null) {
      land = _decimal(t.group(1)!);
    } else {
      details.add(part);
    }
  }
  final type = _lbcTypes[kind.first]!;
  final cents = _int(price.group(1)!) * 100;
  final perSqm = price.group(2) == null ? null : _int(price.group(2)!);
  if (cents < _minSaleCents ||
      !_agrees(cents, type == ListingType.terrain ? land : living, perSqm)) {
    return null;
  }
  return MailListing(
    url: _lbcUrl(id),
    reference: id,
    type: type,
    priceCents: cents,
    livingArea: living,
    landArea: land,
    rooms: rooms,
    city: place.group(1)!,
    postalCode: place.group(2)!,
    details: details.join(', '),
  );
}

/// « Vente | Maison de village | 4p | 3ch | 82.80 m² | Fontbelle | Balcon ».
/// Un vendeur suivi vend aussi des motos : sans type de bien ni surface, on ne
/// lit rien.
MailListing? _followedSeller(
  String id,
  List<String> lines,
  bool Function(String) knownCity,
) {
  if (lines.length < 2) return null;
  final title = lines[0];
  final price = _price.firstMatch(lines[1]);
  final area = RegExp(r'(\d+(?:[.,]\d+)?) ?m²').firstMatch(title);
  if (price == null ||
      area == null ||
      RegExp(
        r'\b(location|à louer|loue)\b',
        caseSensitive: false,
      ).hasMatch(title)) {
    return null;
  }
  final type = [
    (r'\b(maison|villa|propriété)\b', ListingType.maison),
    (r'\bappartement\b', ListingType.appartement),
    (r'\bimmeuble\b', ListingType.immeuble),
    (r'\bterrain\b', ListingType.terrain),
  ].where((t) => RegExp(t.$1, caseSensitive: false).hasMatch(title)).toList();
  final cents = _int(price.group(1)!) * 100;
  if (type.length != 1 || cents < _minSaleCents) return null;
  final isLand = type.single.$2 == ListingType.terrain;
  final rooms = RegExp(r'\b(\d+) ?(?:p\b|pièces?)').firstMatch(title);
  final size = _decimal(area.group(1)!);
  return MailListing(
    url: _lbcUrl(id),
    reference: id,
    type: type.single.$2,
    priceCents: cents,
    livingArea: isLand ? null : size,
    landArea: isLand ? size : null,
    rooms: rooms == null ? null : int.parse(rooms.group(1)!),
    city:
        title
            .split('|')
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty && knownCity(s))
            .firstOrNull ??
        '',
    details: title,
  );
}

/// « Fontbelle - 90m² - 4p. », « 2 667 € / m² - Fontbelle - Agence »,
/// « 240 000 € », puis le lien. Ni type de bien ni numéro d'annonce.
MailReading _jinka(List<String> lines) {
  final announced = lines
      .map((l) => RegExp(r'a reçu (\d+) nouvelles? annonces?').firstMatch(l))
      .nonNulls
      .firstOrNull;
  if (announced == null) return _nothing;
  final read = <MailListing>[];
  for (var i = 0; i + 3 < lines.length; i++) {
    final head = RegExp(r'^(.+?) - (\d+(?:[.,]\d+)?) ?m²(?: - (\d+) ?p\.?)?$')
        .firstMatch(lines[i]);
    final per = RegExp(r'^(\d[\d ]*) € ?/ ?m²').firstMatch(lines[i + 1]);
    final price = _price.firstMatch(lines[i + 2]);
    if (head == null || per == null || price == null) continue;
    final link = lines[i + 3].startsWith('→')
        ? lines[i + 3].substring(1).trim()
        : '';
    final cents = _int(price.group(1)!) * 100;
    final area = _decimal(head.group(2)!);
    // Une ville suivie d'un numéro (arrondissement, code postal) n'a pas
    // encore été vue : on n'en suppose rien.
    if (webLink(link) == null ||
        cents < _minSaleCents ||
        RegExp(r'\d').hasMatch(head.group(1)!) ||
        !_agrees(cents, area, _int(per.group(1)!))) {
      continue;
    }
    read.add(
      MailListing(
        url: link,
        priceCents: cents,
        livingArea: area,
        rooms: head.group(3) == null ? null : int.parse(head.group(3)!),
        city: head.group(1)!,
      ),
    );
  }
  final total = _int(announced.group(1)!);
  return (
    listings: read,
    others: total > read.length ? total - read.length : 0,
    moreUrl: _linkAfter(lines, 'autres annonces à découvrir'),
  );
}

/// Lien placé sous la ligne qui contient [label], vide s'il manque.
String _linkAfter(List<String> lines, String label) {
  final i = lines.indexWhere((l) => l.contains(label));
  return i < 0 || i + 1 >= lines.length || !lines[i + 1].startsWith('→')
      ? ''
      : lines[i + 1].substring(1).trim();
}

/// Sites dont les trois derniers mails d'annonces n'ont rien donné : ils ont
/// peut-être changé leur présentation.
List<String> unreadableSites(List<ReceivedMail> mails) {
  final bySite = <String, List<ReceivedMail>>{};
  for (final m in mails) {
    if (m.readerVersion == 0 ||
        !const {'Leboncoin', 'Jinka'}.contains(mailSite(m)) ||
        !RegExp(r'\b(nouvelles? annonces?|biens? à vendre)\b')
            .hasMatch(m.subject.toLowerCase())) {
      continue;
    }
    (bySite[mailSite(m)] ??= []).add(m);
  }
  return [
    for (final e in bySite.entries)
      if (e.value.length >= 3 &&
          (e.value..sort((a, b) => b.receivedAt.compareTo(a.receivedAt)))
              .take(3)
              .every((m) => m.listingIds.isEmpty))
        e.key,
  ]..sort();
}
