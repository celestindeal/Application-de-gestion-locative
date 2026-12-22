import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

/// Ce qu'une facture électronique permet de préremplir.
class FacturX {
  const FacturX({
    this.number = '',
    this.seller = '',
    this.date,
    this.totalCents,
  });
  final String number;
  final String seller;
  final DateTime? date;
  final int? totalCents;
}

/// Lit le XML d'une facture Factur-X (PDF contenant un fichier XML), null si
/// ce n'en est pas une.
FacturX? readFacturX(Uint8List pdf) {
  for (final data in _streams(pdf)) {
    final text = utf8.decode(data, allowMalformed: true);
    if (!text.contains('CrossIndustryInvoice')) continue;
    try {
      return parseFacturXml(text.substring(text.indexOf('<')));
    } on XmlException {
      continue;
    }
  }
  return null;
}

FacturX? parseFacturXml(String xml) {
  final root = XmlDocument.parse(xml).rootElement;
  if (root.localName != 'CrossIndustryInvoice') return null;
  XmlElement? find(XmlElement? from, String name) => from?.descendants
      .whereType<XmlElement>()
      .where((e) => e.localName == name)
      .firstOrNull;
  String text(XmlElement? from, String name) =>
      find(from, name)?.innerText.trim() ?? '';

  final doc = find(root, 'ExchangedDocument');
  final day = text(find(doc, 'IssueDateTime'), 'DateTimeString');
  final total = double.tryParse(text(root, 'GrandTotalAmount'));
  return FacturX(
    number: text(doc, 'ID'),
    seller: text(find(root, 'SellerTradeParty'), 'Name'),
    date: RegExp(r'^\d{8}$').hasMatch(day)
        ? DateTime(
            int.parse(day.substring(0, 4)),
            int.parse(day.substring(4, 6)),
            int.parse(day.substring(6)),
          )
        : null,
    totalCents: total == null ? null : (total * 100).round(),
  );
}

/// Flux d'un PDF, décompressés si besoin.
Iterable<List<int>> _streams(Uint8List pdf) sync* {
  final start = ascii.encode('stream'), end = ascii.encode('endstream');
  var at = 0;
  while (true) {
    var s = _indexOf(pdf, start, at);
    if (s < 0) return;
    s += start.length;
    if (s < pdf.length && pdf[s] == 13) s++;
    if (s < pdf.length && pdf[s] == 10) s++;
    final e = _indexOf(pdf, end, s);
    if (e < 0) return;
    at = e + end.length;
    final raw = Uint8List.sublistView(pdf, s, e);
    // Pages et images : inutile de tout décompresser au-delà d'1 Mo.
    if (raw.length > 1000000) continue;
    if (raw.length > 2 && raw[0] == 0x78) {
      try {
        yield const ZLibDecoder().decodeBytes(raw);
        continue;
      } catch (_) {
        // Pas du zlib : on tente le contenu brut.
      }
    }
    yield raw;
  }
}

int _indexOf(Uint8List data, List<int> what, int from) {
  final last = data.length - what.length;
  outer:
  for (var i = from; i <= last; i++) {
    for (var j = 0; j < what.length; j++) {
      if (data[i + j] != what[j]) continue outer;
    }
    return i;
  }
  return -1;
}
