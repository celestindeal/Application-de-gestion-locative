import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../models/expense.dart';
import '../models/expense_category.dart';
import 'text_match.dart';

/// Une ligne du journal (Google Sheets) après nettoyage.
class JournalRow {
  JournalRow({
    required this.line,
    this.date,
    this.supplier = '',
    this.amountCents,
    this.allocation = '',
    this.file = '',
    this.loanClaim = '',
    this.comment = '',
  });

  /// Numéro de ligne dans le tableau collé.
  final int line;
  final DateTime? date;
  final String supplier;
  final int? amountCents;
  final String allocation;
  final String file;
  final String loanClaim;
  final String comment;

  String get _text => normalizeText(supplier);

  /// Recette : reprise depuis les loyers, pas ici.
  bool get isRevenue =>
      normalizeText(allocation).startsWith('reven') ||
      _text.startsWith('loyer');

  /// Échéance de prêt : rapprochée de l'échéancier, jamais ajoutée en plus.
  bool get isLoan =>
      _text.startsWith('banque ') &&
      RegExp(r'\b(interets?|remboursement|capitale?)\b').hasMatch(_text);

  bool get isReadable => date != null && amountCents != null;
}

/// Découpe un tableau collé (tabulations) ou un fichier CSV (`,` ou `;`).
List<List<String>> parseTable(String input) {
  final text = input.replaceAll('\uFEFF', '').replaceAll('\r\n', '\n');
  final firstLine = text
      .split('\n')
      .firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
  final sep = firstLine.contains('\t')
      ? '\t'
      : ';'.allMatches(firstLine).length > ','.allMatches(firstLine).length
      ? ';'
      : ',';
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  void endCell() {
    row.add(cell.toString());
    cell.clear();
  }

  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (quoted) {
      if (c == '"' && i + 1 < text.length && text[i + 1] == '"') {
        cell.write('"');
        i++;
      } else if (c == '"') {
        quoted = false;
      } else {
        cell.write(c);
      }
    } else if (c == '"' && cell.isEmpty) {
      quoted = true;
    } else if (c == sep) {
      endCell();
    } else if (c == '\n') {
      endCell();
      rows.add(row);
      row = [];
    } else {
      cell.write(c);
    }
  }
  endCell();
  rows.add(row);
  return rows;
}

String _clean(String s) =>
    s.replaceAll(RegExp(r'[\s\u00A0\u202F\u2009]+'), ' ').trim();

DateTime? _date(String s) {
  final m = RegExp(r'^(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{4})$').firstMatch(s);
  if (m == null) return null;
  final day = int.parse(m[1]!), month = int.parse(m[2]!);
  final d = DateTime(int.parse(m[3]!), month, day);
  return d.month == month && d.day == day ? d : null;
}

/// Lignes du journal : date, fournisseur, montant, affectation, facture,
/// remboursement, commentaire. Les en-têtes sont ignorés ; une ligne
/// illisible est gardée ([JournalRow.isReadable] faux) pour être signalée.
List<JournalRow> parseJournal(String input) {
  final out = <JournalRow>[];
  for (final (i, cells) in parseTable(input).indexed) {
    String at(int n) => n < cells.length ? _clean(cells[n]) : '';
    if (cells.every((c) => _clean(c).isEmpty)) continue;
    final date = _date(at(0));
    // En-têtes : ni date ni montant au-dessus de la première ligne.
    if (out.isEmpty && date == null) continue;
    out.add(
      JournalRow(
        line: i + 1,
        date: date,
        supplier: at(1),
        amountCents: Money.parse(at(2)),
        allocation: at(3),
        file: at(4),
        loanClaim: at(5),
        comment: at(6),
      ),
    );
  }
  return out;
}

/// Immeuble reconnaissable dans un texte : (id, mots de son nom et adresse).
typedef BuildingName = ({String id, String text});

/// Bien cité dans [text], null si aucun ou plusieurs.
String? guessBuilding(String text, List<BuildingName> buildings) {
  final words = {
    for (final b in buildings)
      b.id: normalizeText(b.text)
          .split(' ')
          .where((w) => w.length >= 5)
          .toSet(),
  };
  final hay = normalizeText(text).split(' ').toSet();
  final found = {
    for (final e in words.entries)
      // Un mot commun à plusieurs immeubles (la ville) ne distingue rien.
      if (e.value.any(
        (w) =>
            hay.contains(w) &&
            words.entries.every((o) => o.key == e.key || !o.value.contains(w)),
      ))
        e.key,
  };
  return found.length == 1 ? found.single : null;
}

/// Catégorie évidente d'après le libellé, null dans le doute. Toujours
/// relue par l'utilisateur (la dépense reste « à compléter »).
ExpenseCategory? guessCategory(JournalRow r) {
  final a = normalizeText(r.allocation);
  final t = normalizeText('${r.supplier} ${r.file}');
  bool has(String pattern) => RegExp('\\b($pattern)').hasMatch(t);
  if (a.isEmpty) return null;
  if (a.startsWith('immobilisation')) {
    if (has('notaire|courtier')) return null;
    if (has('mobilier|literie|electromenager|meubles')) {
      return ExpenseCategory.meubles;
    }
    if (has('travaux|peintur|menuiserie|platrerie')) {
      return ExpenseCategory.travauxImmobilises;
    }
    return null;
  }
  if (a != 'charge') return null;
  if (has('assurance empr')) return ExpenseCategory.assuranceEmprunteur;
  if (has('taxes? fonciere')) return ExpenseCategory.taxeFonciere;
  if (has(r'cfe\b')) return ExpenseCategory.cfe;
  if (has('assurance')) return ExpenseCategory.assurancePno;
  if (has('syndic|appel de fonds|appelfonds|avis appel|adf')) {
    return ExpenseCategory.syndicCourant;
  }
  if (has('internet')) return ExpenseCategory.internet;
  if (has('electricite')) return ExpenseCategory.energie;
  if (has('notaire')) return ExpenseCategory.achatNotaire;
  if (has('comptab|cer france|cerfrance|madecla')) {
    return ExpenseCategory.comptable;
  }
  if (has('essence')) return ExpenseCategory.deplacements;
  return null;
}

/// Résultat d'une lecture : ce qui sera importé et ce qui ne le sera pas.
class JournalImport {
  JournalImport({
    required this.expenses,
    required this.loans,
    required this.revenues,
    required this.unreadable,
  });
  final List<Expense> expenses;
  final List<JournalRow> loans;
  final List<JournalRow> revenues;
  final List<JournalRow> unreadable;

  int get totalCents => expenses.fold(0, (s, e) => s + e.totalCents);
}

/// Prépare les dépenses de [year] (null : toutes). Les identifiants sont
/// déterministes : réimporter le même journal ne crée rien deux fois, et une
/// ligne réellement répétée donne bien deux dépenses.
JournalImport buildImport(
  List<JournalRow> rows, {
  required String companyId,
  required List<BuildingName> buildings,
  int? year,
}) {
  final expenses = <Expense>[];
  final loans = <JournalRow>[], revenues = <JournalRow>[];
  final unreadable = <JournalRow>[];
  final seen = <String, int>{};
  for (final r in rows) {
    if (!r.isReadable) {
      unreadable.add(r);
      continue;
    }
    if (year != null && r.date!.year != year) continue;
    if (r.isRevenue) {
      revenues.add(r);
      continue;
    }
    if (r.isLoan) {
      loans.add(r);
      continue;
    }
    final key =
        '$companyId|${Dates.isoDate(r.date!)}|${normalizeText(r.supplier)}|'
        '${r.amountCents}|${normalizeText(r.file)}';
    final n = seen.update(key, (v) => v + 1, ifAbsent: () => 1);
    // « Allianz – Assurance habitation » : fournisseur et objet.
    final parts = r.supplier.split(RegExp(r'\s*[–—]\s*|\s+-\s*'));
    final id = const Uuid().v5(Namespace.url.value, 'journal:$key|$n');
    expenses.add(
      Expense(
        id: id,
        companyId: companyId,
        supplier: parts.first.trim(),
        label: parts.skip(1).join(' – ').trim(),
        invoiceDate: r.date!,
        paymentDate: r.date,
        totalCents: r.amountCents!,
        lines: [
          ExpenseLine(
            category: guessCategory(r),
            buildingId: guessBuilding('${r.supplier} ${r.file}', buildings),
            amountCents: r.amountCents!,
          ),
        ],
        expectedFile: r.file,
        loanClaim: r.loanClaim,
        legacyType: 'journal',
        legacyId: id,
        notes: [
          if (r.allocation.isNotEmpty) 'Journal : ${r.allocation}',
          if (r.comment.isNotEmpty) r.comment,
        ].join('\n'),
      ),
    );
  }
  return JournalImport(
    expenses: expenses,
    loans: loans,
    revenues: revenues,
    unreadable: unreadable,
  );
}
