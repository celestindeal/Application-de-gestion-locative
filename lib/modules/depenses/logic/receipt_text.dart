import '../../../core/format.dart';
import 'text_match.dart';

/// Ce qu'on croit lire sur un ticket ou une facture : des propositions, à
/// confirmer par l'utilisateur.
class ReceiptReading {
  const ReceiptReading({
    this.supplier = '',
    this.date,
    this.totalCents,
    this.number = '',
  });
  final String supplier;
  final DateTime? date;
  final int? totalCents;
  final String number;

  bool get isEmpty =>
      supplier.isEmpty && date == null && totalCents == null && number.isEmpty;
}

// Un montant a toujours deux décimales : cela écarte codes et quantités. La
// lecture confond parfois la virgule et l'espace qui suit.
final _amount = RegExp(
  r'(?<![\d,.])(\d{1,3}(?:[ \u00A0\u202F.]\d{3})+|\d{1,6})\s?[,.]\s?(\d{2})(?![\d]|[,.]\d)',
);

List<int> _amounts(String line) => [
  for (final m in _amount.allMatches(line))
    int.parse(m[1]!.replaceAll(RegExp(r'\D'), '')) * 100 + int.parse(m[2]!),
];

/// Lignes de total, de la plus sûre à la moins sûre.
final _totals = [
  RegExp(r'\b(net a payer|total ttc|montant ttc|total a payer|ttc a payer)\b'),
  RegExp(r'\b(a payer|total eur|montant du|total facture)\b'),
  RegExp(r'\btotal\b'),
  RegExp(r'\b(montant|carte|cb|ttc)\b'),
];
final _notTotal = RegExp(
  r'\b(sous total|total ht|hors taxe|tva|remise|rendu|economie|fidelite|'
  r'total articles?|acompte)\b',
);

const _months = [
  'janvier',
  'fevrier',
  'mars',
  'avril',
  'mai',
  'juin',
  'juillet',
  'aout',
  'septembre',
  'octobre',
  'novembre',
  'decembre',
];

/// Cherche fournisseur, date, total et numéro dans le texte lu. [known] :
/// fournisseurs déjà saisis, reconnus en priorité.
ReceiptReading readReceipt(
  String text, {
  Iterable<String> known = const [],
  required DateTime today,
}) {
  final lines = [
    for (final l in text.split('\n'))
      if (l.trim().isNotEmpty) l.trim(),
  ];
  final plain = lines.map(normalizeText).toList();
  return ReceiptReading(
    supplier: _supplier(lines, plain, known),
    date: _date(lines, plain, today),
    totalCents: _total(lines, plain),
    number: _number(lines),
  );
}

int? _total(List<String> lines, List<String> plain) {
  for (final words in _totals) {
    final found = <int>[];
    for (var i = 0; i < lines.length; i++) {
      if (!words.hasMatch(plain[i])) continue;
      // « Total HT 100,00 TVA 20,00 TTC 120,00 » : le TTC est le plus grand.
      if (_notTotal.hasMatch(plain[i]) && !plain[i].contains('ttc')) continue;
      var a = _amounts(lines[i]);
      // Libellé seul : le montant est souvent sur la ligne suivante.
      if (a.isEmpty && i + 1 < lines.length) a = _amounts(lines[i + 1]);
      found.addAll(a);
    }
    if (found.isEmpty) continue;
    final best = found.reduce((a, b) => a > b ? a : b);
    if (best > 0) return best;
  }
  return null;
}

DateTime? _date(List<String> lines, List<String> plain, DateTime today) {
  final found = <(DateTime, bool)>[];
  void add(int y, int m, int d, String line) {
    final year = y < 100 ? 2000 + y : y;
    final date = DateTime(year, m, d);
    // Ni le futur, ni une date trop ancienne (création de l'entreprise…).
    if (date.month != m ||
        date.day != d ||
        date.isAfter(today) ||
        year < today.year - 10) {
      return;
    }
    found.add((date, line.contains('date') && !line.contains('echeance')));
  }

  final numeric = RegExp(
    r'(?<!\d)(\d{1,2})\s?[/.\-]\s?(\d{1,2})\s?[/.\-]\s?(\d{4}|\d{2})(?!\d)',
  );
  final words = RegExp(
    r'\b(\d{1,2})(?:er)? ('
    '${_months.join('|')}'
    r') (\d{4})\b',
  );
  for (var i = 0; i < lines.length; i++) {
    for (final m in numeric.allMatches(lines[i])) {
      add(int.parse(m[3]!), int.parse(m[2]!), int.parse(m[1]!), plain[i]);
    }
    for (final m in words.allMatches(plain[i])) {
      add(
        int.parse(m[3]!),
        _months.indexOf(m[2]!) + 1,
        int.parse(m[1]!),
        plain[i],
      );
    }
  }
  return (found.where((f) => f.$2).firstOrNull ?? found.firstOrNull)?.$1;
}

String _supplier(
  List<String> lines,
  List<String> plain,
  Iterable<String> known,
) {
  final all = ' ${plain.join(' ')} ';
  for (final k in known) {
    final n = normalizeText(k);
    if (n.length >= 4 && all.contains(' $n ')) return k;
  }
  // Sinon l'en-tête : première ligne faite surtout de lettres.
  for (var i = 0; i < lines.length && i < 6; i++) {
    final letters = plain[i].replaceAll(RegExp('[^a-z]'), '').length;
    if (letters < 4 || letters < plain[i].length * 0.6) continue;
    if (RegExp(
      r'^(facture|ticket|bienvenue|date|page|merci|duplicata|recu|client|tel)\b',
    ).hasMatch(plain[i])) {
      continue;
    }
    final name = lines[i].replaceAll(
      RegExp(r'^[^\p{L}\d]+|[^\p{L}\d.)]+$', unicode: true),
      '',
    );
    return name.length > 60 ? name.substring(0, 60).trim() : name;
  }
  return '';
}

String _number(List<String> lines) {
  final m = RegExp(
    r'facture\s*(?:n\s*[°ºo.]*|num[ée]ro|#)\s*:?\s*([A-Z0-9][A-Z0-9\-/_.]{2,24})',
    caseSensitive: false,
  );
  for (final l in lines) {
    final n = m.firstMatch(l)?[1];
    if (n != null && n.contains(RegExp(r'\d'))) return n;
  }
  return '';
}

/// Résumé affiché après la lecture.
String readingSummary(ReceiptReading r) => [
  if (r.supplier.isNotEmpty) r.supplier,
  if (r.totalCents != null) Money.format(r.totalCents!),
  if (r.date != null) Dates.day(r.date!),
].join(', ');
