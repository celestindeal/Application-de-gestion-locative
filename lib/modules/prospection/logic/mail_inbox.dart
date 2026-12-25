import '../models/received_mail.dart';
import 'listing_text.dart';

/// Site d'annonces d'un mail, d'après l'adresse de l'expéditeur ; vide si
/// elle n'est pas connue.
String mailSite(ReceivedMail m) {
  final host = RegExp(r'@([\w.\-]+)').allMatches(m.from).lastOrNull?.group(1);
  return host == null ? '' : knownSite(host);
}

/// Texte d'un mail sans ses liens de suivi, illisibles.
String readableMail(ReceivedMail m) => m.text
    .split('\n')
    .where((l) => !l.trimLeft().startsWith('→'))
    .join('\n')
    .replaceAll(RegExp(r'\n{3,}'), '\n\n')
    .trim();

/// Sites qui ont déjà écrit mais se taisent depuis [days] jours : l'alerte a
/// peut-être été coupée.
List<({String site, int days})> silentSites(
  List<ReceivedMail> mails,
  DateTime now, {
  int days = 10,
}) {
  final last = <String, DateTime>{};
  for (final m in mails) {
    final site = mailSite(m);
    if (site.isEmpty) continue;
    if (last[site]?.isBefore(m.receivedAt) ?? true) last[site] = m.receivedAt;
  }
  return [
    for (final e in last.entries)
      if (now.difference(e.value).inDays >= days)
        (site: e.key, days: now.difference(e.value).inDays),
  ]..sort((a, b) => a.site.compareTo(b.site));
}
