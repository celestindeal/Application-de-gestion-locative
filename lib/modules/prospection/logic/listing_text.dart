/// Outils sur le texte et le lien d'une annonce. Rien n'est téléchargé : on ne
/// travaille que sur ce que l'utilisateur a collé.
library;

final _phone = RegExp(
  r'(?<!\d)(?:(?:\+|00)33[\s.\-]?(?:\(0\)[\s.\-]?)?|0)[1-9](?:[\s.\-]?\d{2}){4}(?!\d)',
);
final _email = RegExp(r'[\w.+\-]+@[\w\-]+\.[\w.\-]*\w');
final _url = RegExp(r'https?://[^\s<>"]+', caseSensitive: false);

/// Retire les téléphones et adresses e-mail : on ne garde pas les coordonnées
/// d'un particulier.
String withoutContacts(String text) => text
    .replaceAll(_email, '[e-mail retiré]')
    .replaceAll(_phone, '[téléphone retiré]');

/// Sépare le premier lien du reste d'un texte collé.
({String url, String text}) splitPasted(String pasted) {
  final m = _url.firstMatch(pasted);
  if (m == null) return (url: '', text: pasted.trim());
  final url = m.group(0)!.replaceFirst(RegExp(r'[).,;]+$'), '');
  return (
    url: url,
    text: pasted.replaceRange(m.start, m.start + url.length, '').trim(),
  );
}

/// Lien web utilisable, ou null (`javascript:`, texte quelconque…).
Uri? webLink(String url) {
  final u = Uri.tryParse(url.trim());
  return u != null &&
          (u.isScheme('https') || u.isScheme('http')) &&
          u.host.contains('.')
      ? u
      : null;
}

const _sites = {
  'leboncoin.fr': 'Leboncoin',
  'seloger.com': 'SeLoger',
  'bienici.com': 'Bien’ici',
  'jinka.fr': 'Jinka',
  'moteurimmo.fr': 'MoteurImmo',
  'immobilier.notaires.fr': 'Notaires',
};

/// Nom du site d'un lien, pour l'affichage.
String siteOf(String url) {
  final host = webLink(url)?.host.toLowerCase() ?? '';
  final known = knownSite(host);
  return known.isNotEmpty ? known : host.replaceFirst('www.', '');
}

/// Nom du site d'annonces de ce domaine, vide s'il n'est pas connu.
String knownSite(String host) {
  final h = host.toLowerCase();
  for (final e in _sites.entries) {
    if (h == e.key || h.endsWith('.${e.key}')) return e.value;
  }
  return '';
}

/// Les deux liens mènent-ils à la même annonce ? Les paramètres de suivi sont
/// ignorés quand le chemin contient déjà un numéro. Leboncoin a deux adresses
/// pour une annonce (`/vi/123.htm` dans ses mails, `/ad/…/123` sur le site).
bool sameLink(String a, String b) {
  String? key(String url) {
    final u = webLink(url);
    if (u == null) return null;
    final path = u.path.replaceFirst(RegExp(r'/+$'), '');
    final host = u.host.toLowerCase().replaceFirst(RegExp(r'^(www|m)\.'), '');
    final ad = host == 'leboncoin.fr'
        ? RegExp(r'/(\d{8,})(?:\.htm)?$').firstMatch(path)?.group(1)
        : null;
    if (ad != null) return '$host/$ad';
    return RegExp(r'\d{4,}').hasMatch(path)
        ? '$host$path'
        : '$host$path?${u.query}';
  }

  final ka = key(a);
  return ka != null && ka == key(b);
}
