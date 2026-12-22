import '../../core/format.dart';
import '../depenses/logic/journal_import.dart';
import '../depenses/logic/text_match.dart';
import 'models/loan.dart';
import 'models/loan_operation.dart';

/// Tableau collé depuis la banque : une ligne d'en-tête avec « date »,
/// « capital », « intérêts » et, si elle existe, « assurance ». Lève une
/// [FormatException] claire si le tableau n'est pas compris.
List<ExpectedInstallment> parseBankSchedule(String input) {
  final rows = parseTable(input);
  int column(List<String> header, String word, [String not = ' ']) =>
      header.indexWhere((h) => h.contains(word) && !h.contains(not));
  for (final (i, cells) in rows.indexed) {
    final header = cells.map(normalizeText).toList();
    final date = column(header, 'date');
    final interest = column(header, 'interet');
    final insurance = column(header, 'assurance');
    var capital = header.indexWhere(
      (h) =>
          (h.contains('capital') || h.contains('amorti')) &&
          !h.contains('restant') &&
          !h.contains('du'),
    );
    if (capital < 0) capital = column(header, 'principal');
    if (date < 0 || interest < 0 || capital < 0) continue;
    int amount(List<String> r, int c) =>
        c < 0 || c >= r.length ? 0 : Money.parse(r[c]) ?? 0;
    final out = <ExpectedInstallment>[];
    for (final r in rows.skip(i + 1)) {
      if (date >= r.length) continue;
      final m = RegExp(r'^\s*(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{4})')
          .firstMatch(r[date]);
      if (m == null) continue;
      out.add((
        date: DateTime(int.parse(m[3]!), int.parse(m[2]!), int.parse(m[1]!)),
        principalCents: amount(r, capital),
        interestCents: amount(r, interest),
        insuranceCents: amount(r, insurance),
      ));
    }
    if (out.isEmpty) break;
    return out..sort((a, b) => a.date.compareTo(b.date));
  }
  throw const FormatException(
    'Tableau non reconnu : il faut une ligne de titres avec « Date », '
    '« Capital » et « Intérêts ».',
  );
}

/// Échéances théoriques du [from] au [until], pas encore notées comme réelles.
/// [withoutInsurance] : mois (année × 12 + mois) où l'assurance est déjà
/// saisie comme une dépense ; elle n'est pas comptée deux fois.
List<LoanOperation> pendingInstallments(
  Loan loan,
  List<LoanOperation> operations, {
  required DateTime from,
  required DateTime until,
  Set<int> withoutInsurance = const {},
}) {
  final done = {
    for (final o in operations)
      if (o.loanId == loan.id && !o.isDrawdown) o.date.year * 12 + o.date.month,
  };
  final out = <LoanOperation>[];
  for (final r in loan.expected) {
    final date = r.date;
    final month = date.year * 12 + date.month;
    if (date.isBefore(from) || date.isAfter(until) || done.contains(month)) {
      continue;
    }
    out.add(
      LoanOperation(
        id: LoanOperation.monthId(loan.id, date),
        loanId: loan.id,
        date: date,
        principalCents: r.principalCents,
        interestCents: r.interestCents,
        insuranceCents: withoutInsurance.contains(month) ? 0 : r.insuranceCents,
      ),
    );
  }
  return out;
}

/// Capital restant dû réel : [startCents] (solde de départ, ou 0 si les
/// déblocages sont saisis) corrigé des opérations depuis [from].
int realRemaining(
  int startCents,
  Iterable<LoanOperation> operations, {
  required DateTime from,
  required DateTime at,
}) => operations
    .where((o) => !o.date.isBefore(from) && !o.date.isAfter(at))
    .fold(startCents, (s, o) => s + o.balanceChangeCents);

/// Échéances lues dans les lignes de prêt d'un journal : une par prêt et par
/// mois. [unmatched] : lignes dont le prêt n'est pas reconnu.
({List<LoanOperation> operations, List<JournalRow> unmatched}) matchLoanRows(
  List<JournalRow> rows,
  List<({Loan loan, String text})> loans,
) {
  final names = [for (final l in loans) (id: l.loan.id, text: l.text)];
  final byId = <String, LoanOperation>{};
  final unmatched = <JournalRow>[];
  for (final r in rows) {
    final loanId = loans.length == 1
        ? loans.single.loan.id
        : guessBuilding(r.supplier, names);
    if (loanId == null || !r.isReadable) {
      unmatched.add(r);
      continue;
    }
    final interest = normalizeText(r.supplier).contains('interet');
    final id = LoanOperation.monthId(loanId, r.date!);
    final old = byId[id];
    byId[id] = LoanOperation(
      id: id,
      loanId: loanId,
      date: old?.date ?? r.date!,
      interestCents:
          (old?.interestCents ?? 0) + (interest ? r.amountCents! : 0),
      principalCents:
          (old?.principalCents ?? 0) + (interest ? 0 : r.amountCents!),
      notes: 'Repris du journal',
    );
  }
  return (
    operations: byId.values.toList()..sort((a, b) => a.date.compareTo(b.date)),
    unmatched: unmatched,
  );
}
