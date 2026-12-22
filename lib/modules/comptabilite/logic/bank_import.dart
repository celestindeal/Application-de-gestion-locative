import 'dart:convert';

import '../../depenses/logic/journal_import.dart' show parseTable;
import '../../depenses/logic/text_match.dart';
import '../models/bank_line.dart';

/// Opération lue dans un relevé, avant enregistrement.
typedef StatementRow = ({
  DateTime date,
  int cents,
  String label,
  int? balanceCents,
});

/// Un compte trouvé dans le fichier.
typedef Statement = ({String account, List<StatementRow> rows});

/// Colonnes d'un relevé CSV (-1 : absente). Le montant est soit dans une
/// colonne, soit partagé entre débit et crédit.
typedef BankColumns = ({
  int header,
  int date,
  int label,
  int amount,
  int debit,
  int credit,
  int balance,
});

/// Les banques françaises exportent souvent en Windows-1252, pas en UTF-8.
String decodeBankFile(List<int> bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    const special = {
      0x80: '€',
      0x8C: 'Œ',
      0x91: '‘',
      0x92: '’',
      0x93: '“',
      0x94: '”',
      0x96: '–',
      0x97: '—',
      0x9C: 'œ',
    };
    return [for (final b in bytes) special[b] ?? String.fromCharCode(b)].join();
  }
}

/// « -1 234,56 », « 1.234,56 », « (12,00) », « +5.20 » en centimes.
int? parseBankAmount(String s) {
  var t = s
      .replaceAll(RegExp(r'[\s\u00A0\u202F€]|EUR', caseSensitive: false), '')
      .replaceAll('\u2212', '-');
  if (t.isEmpty) return null;
  final negative = t.startsWith('-') || t.endsWith('-') || t.startsWith('(');
  t = t.replaceAll(RegExp(r'[-+()]'), '');
  // Le dernier séparateur est celui des centimes, s'il précède 1 ou 2 chiffres.
  final m = RegExp(r'^([\d.,]*?)(?:[.,](\d{1,2}))?$').firstMatch(t);
  if (m == null) return null;
  final whole = m[1]!.replaceAll(RegExp('[.,]'), '');
  if (whole.isEmpty && m[2] == null) return null;
  final cents =
      (int.tryParse(whole.isEmpty ? '0' : whole) ?? 0) * 100 +
      int.parse((m[2] ?? '0').padRight(2, '0'));
  return negative ? -cents : cents;
}

DateTime? parseBankDate(String s) {
  final t = s.trim();
  int? y, m, d;
  if (RegExp(r'^(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{2}|\d{4})(?!\d)')
          .firstMatch(t)
      case final x?) {
    d = int.parse(x[1]!);
    m = int.parse(x[2]!);
    y = int.parse(x[3]!);
    if (y < 100) y += 2000;
  } else if (RegExp(r'^(\d{4})-?(\d{2})-?(\d{2})').firstMatch(t)
      case final x?) {
    y = int.parse(x[1]!);
    m = int.parse(x[2]!);
    d = int.parse(x[3]!);
  }
  if (y == null || m == null || d == null) return null;
  final date = DateTime(y, m, d);
  return date.month == m && date.day == d ? date : null;
}

bool isOfx(String text) => text.toUpperCase().contains('<STMTTRN>');

/// Relevés d'un fichier OFX (version 1 sans balises fermantes, ou XML).
List<Statement> parseOfx(String text) {
  String tag(String block, String name) {
    final m = RegExp(
      '<$name>([^<\\r\\n]*)',
      caseSensitive: false,
    ).firstMatch(block);
    return (m?[1] ?? '')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&apos;', "'")
        .replaceAll('&quot;', '"')
        .trim();
  }

  final out = <Statement>[];
  // Un bloc par compte, qu'il soit courant ou de carte.
  final blocks = text.split(RegExp('<(?:CC)?STMTRS>', caseSensitive: false));
  for (final block in blocks.skip(1)) {
    final rows = <StatementRow>[];
    final parts = block.split(RegExp('<STMTTRN>', caseSensitive: false));
    for (final part in parts.skip(1)) {
      final t = part
          .split(RegExp('</STMTTRN>|</?BANKTRANLIST>', caseSensitive: false))
          .first;
      final date = parseBankDate(tag(t, 'DTPOSTED'));
      final cents = parseBankAmount(tag(t, 'TRNAMT'));
      if (date == null || cents == null) continue;
      final name = tag(t, 'NAME'), memo = tag(t, 'MEMO');
      rows.add((
        date: date,
        cents: cents,
        label: memo.isEmpty || name.contains(memo)
            ? name
            : memo.contains(name)
            ? memo
            : '$name $memo',
        balanceCents: null,
      ));
    }
    final account = tag(block, 'ACCTID');
    // Le solde est donné une fois : on remonte jour par jour.
    final ledger = RegExp(
      '<LEDGERBAL>([\\s\\S]*?)(?:<AVAILBAL>|</LEDGERBAL>|\$)',
      caseSensitive: false,
    ).firstMatch(block)?[1];
    final balance = ledger == null
        ? null
        : parseBankAmount(tag(ledger, 'BALAMT'));
    final asOf = ledger == null ? null : parseBankDate(tag(ledger, 'DTASOF'));
    out.add((
      account: account.length > 4
          ? 'Compte …${account.substring(account.length - 4)}'
          : '',
      rows:
          balance == null ||
              asOf == null ||
              rows.any((r) => r.date.isAfter(asOf))
          ? rows
          : [
              for (final r in rows)
                (
                  date: r.date,
                  cents: r.cents,
                  label: r.label,
                  balanceCents:
                      balance -
                      rows
                          .where((x) => x.date.isAfter(r.date))
                          .fold(0, (t, x) => t + x.cents),
                ),
            ],
    ));
  }
  return [
    for (final s in out)
      if (s.rows.isNotEmpty) s,
  ];
}

/// Repère les colonnes d'un relevé CSV d'après ses titres. Null si la ligne de
/// titres n'est pas reconnue.
BankColumns? detectColumns(List<List<String>> table) {
  for (final (i, cells) in table.take(30).indexed) {
    final h = cells.map(normalizeText).toList();
    int find(List<String> words, [List<String> not = const []]) {
      for (final w in words) {
        final at = h.indexWhere((c) => c.contains(w) && !not.any(c.contains));
        if (at >= 0) return at;
      }
      return -1;
    }

    final date = find(const [
      'date operation',
      'date de l operation',
      'date comptabilisation',
      'date de comptabilisation',
      'date',
    ]);
    final debit = find(const ['debit']);
    final credit = find(const ['credit'], const ['carte']);
    final amount = find(const ['montant', 'amount', 'valeur en eur']);
    if (date < 0 || (amount < 0 && (debit < 0 || credit < 0))) continue;
    final label = find(
      const [
        'libelle operation',
        'libelle complet',
        'libelle',
        'description',
        'intitule',
        'nature',
        'operation',
      ],
      const ['date', 'reference', 'montant', 'type'],
    );
    if (label < 0) continue;
    final split = debit >= 0 && credit >= 0;
    return (
      header: i,
      date: date,
      label: label,
      amount: split ? -1 : amount,
      debit: split ? debit : -1,
      credit: split ? credit : -1,
      balance: find(const ['solde', 'balance']),
    );
  }
  return null;
}

/// Lit les lignes d'un CSV. [skipped] : lignes ni vides ni comprises.
({List<StatementRow> rows, int skipped}) readBankCsv(
  List<List<String>> table,
  BankColumns c,
) {
  final rows = <StatementRow>[];
  final running = <int?>[];
  var skipped = 0;
  for (final r in table.skip(c.header + 1)) {
    String at(int i) => i < 0 || i >= r.length ? '' : r[i].trim();
    if (r.every((x) => x.trim().isEmpty)) continue;
    final date = parseBankDate(at(c.date));
    int? cents;
    if (c.amount >= 0) {
      cents = parseBankAmount(at(c.amount));
    } else {
      final debit = parseBankAmount(at(c.debit));
      final credit = parseBankAmount(at(c.credit));
      if (debit != null || credit != null) {
        // Le débit est écrit avec ou sans signe selon les banques.
        cents = (credit ?? 0).abs() - (debit ?? 0).abs();
      }
    }
    if (date == null || cents == null || cents == 0) {
      skipped++;
      continue;
    }
    rows.add((
      date: date,
      cents: cents,
      label: at(c.label).replaceAll(RegExp(r'\s+'), ' '),
      balanceCents: null,
    ));
    running.add(parseBankAmount(at(c.balance)));
  }
  final ends = _endOfDay(rows, running);
  return (
    rows: [
      for (final r in rows)
        (
          date: r.date,
          cents: r.cents,
          label: r.label,
          balanceCents: ends[r.date],
        ),
    ],
    skipped: skipped,
  );
}

/// Solde en fin de journée, seulement si la colonne se vérifie ligne à ligne
/// (dans l'ordre du fichier ou en sens inverse).
Map<DateTime, int> _endOfDay(List<StatementRow> rows, List<int?> running) {
  if (rows.length < 2 || running.contains(null)) return const {};
  final last = rows.length - 1;
  final ascending = [
    for (var i = 1; i <= last; i++)
      running[i] == running[i - 1]! + rows[i].cents,
  ].every((ok) => ok);
  final descending = [
    for (var i = 0; i < last; i++)
      running[i] == running[i + 1]! + rows[i].cents,
  ].every((ok) => ok);
  if (!ascending && !descending) return const {};
  final out = <DateTime, int>{};
  for (var i = 0; i < rows.length; i++) {
    if (ascending) {
      out[rows[i].date] = running[i]!;
    } else {
      out.putIfAbsent(rows[i].date, () => running[i]!);
    }
  }
  return out;
}

/// Lignes nouvelles d'un relevé : celles déjà importées ne reviennent pas,
/// même si le fichier chevauche le précédent ou vient d'un autre format.
List<BankLine> newBankLines(
  List<StatementRow> rows, {
  required String companyId,
  required String account,
  required Iterable<BankLine> known,
  DateTime? from,
}) {
  final before = <(DateTime, int), List<BankLine>>{};
  for (final k in known) {
    if (k.companyId != companyId || k.account != account) continue;
    (before[(k.date, k.amountCents)] ??= []).add(k);
  }
  final groups = <(DateTime, int), List<StatementRow>>{};
  for (final r in rows) {
    if (from != null && r.date.isBefore(from)) continue;
    (groups[(r.date, r.cents)] ??= []).add(r);
  }
  final out = <BankLine>[];
  for (final g in groups.entries) {
    final old = [...?before[g.key]];
    final left = <StatementRow>[];
    // Même libellé d'abord, puis à nombre égal pour ce jour et ce montant.
    for (final r in g.value) {
      final i = old.indexWhere(
        (k) => normalizeText(k.label) == normalizeText(r.label),
      );
      i < 0 ? left.add(r) : old.removeAt(i);
    }
    final taken = {...?before[g.key]?.map((k) => k.id)};
    var rank = 0;
    for (final r in left.skip(old.length)) {
      String id;
      do {
        id = BankLine.idFor(companyId, account, r.date, r.cents, rank++);
      } while (taken.contains(id));
      out.add(
        BankLine(
          id: id,
          companyId: companyId,
          account: account,
          date: r.date,
          amountCents: r.cents,
          label: r.label,
          balanceCents: r.balanceCents,
        ),
      );
    }
  }
  return out..sort((a, b) => a.date.compareTo(b.date));
}

/// Relevé CSV découpé en cellules. Un titre de compte peut précéder le
/// tableau : le séparateur se lit alors sur la ligne la plus fournie.
List<List<String>> bankTable(String text) {
  final lines = const LineSplitter()
      .convert(text)
      .where((l) => l.trim().isNotEmpty)
      .toList();
  var best = 0;
  for (final (i, l) in lines.take(30).indexed) {
    // Un séparateur entre guillemets fait partie du libellé.
    int seps(String s) =>
        RegExp('[;\t]').allMatches(s.replaceAll(RegExp('"[^"]*"'), '')).length;
    if (seps(l) > seps(lines[best])) best = i;
  }
  return parseTable(lines.skip(best).join('\n'));
}
