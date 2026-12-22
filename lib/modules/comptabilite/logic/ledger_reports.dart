import '../../../core/format.dart';
import '../../../domain/compta/accounts.dart';
import '../models/journal_entry.dart';

/// Totaux d'un compte.
class AccountBalance {
  AccountBalance(this.account);
  final String account;
  int debitCents = 0;
  int creditCents = 0;
  int get balanceCents => debitCents - creditCents;
  String get label => Accounts.label(account);
}

/// Balance d'un exercice, par numéro de compte.
List<AccountBalance> trialBalance(Iterable<JournalEntry> entries) {
  final out = <String, AccountBalance>{};
  for (final e in entries) {
    for (final l in e.lines) {
      (out[l.account] ??= AccountBalance(l.account))
        ..debitCents += l.debitCents
        ..creditCents += l.creditCents;
    }
  }
  return out.values.toList()..sort((a, b) => a.account.compareTo(b.account));
}

/// Mouvements d'un compte avec solde progressif (grand livre).
List<({JournalEntry entry, EntryLine line, int balanceCents})> accountLedger(
  Iterable<JournalEntry> entries,
  String account,
) {
  final sorted = entries.toList()..sort(compareEntries);
  var balance = 0;
  return [
    for (final e in sorted)
      for (final l in e.lines)
        if (l.account == account)
          (entry: e, line: l, balanceCents: balance += l.balanceCents),
  ];
}

int compareEntries(JournalEntry a, JournalEntry b) {
  final d = a.date.compareTo(b.date);
  return d != 0 ? d : (a.number ?? 1 << 30).compareTo(b.number ?? 1 << 30);
}

/// Résultat en langage courant, avant amortissements et régularisations.
class ResultSummary {
  int incomeCents = 0;
  int expenseCents = 0;
  int interestCents = 0;
  int depreciationCents = 0;
  int get resultCents =>
      incomeCents - expenseCents - interestCents - depreciationCents;

  void _add(EntryLine l) {
    if (l.account.startsWith('7')) {
      incomeCents -= l.balanceCents;
    } else if (l.account.startsWith('66')) {
      interestCents += l.balanceCents;
    } else if (l.account.startsWith('68')) {
      depreciationCents += l.balanceCents;
    } else if (l.account.startsWith('6')) {
      expenseCents += l.balanceCents;
    }
  }
}

/// Résultat de l'entité et de chaque bien (clé null : frais généraux). La
/// somme des biens est toujours égale au total.
({ResultSummary total, Map<String?, ResultSummary> places}) summarize(
  Iterable<JournalEntry> entries,
) {
  final total = ResultSummary();
  final places = <String?, ResultSummary>{};
  for (final e in entries) {
    for (final l in e.lines) {
      if (!Accounts.isResult(l.account)) continue;
      total._add(l);
      (places[l.buildingId] ??= ResultSummary())._add(l);
    }
  }
  return (total: total, places: places);
}

/// Solde par auxiliaire d'un compte (associés, prêts, avances…).
Map<String, ({String label, int cents})> auxiliaryBalances(
  Iterable<JournalEntry> entries,
  String account,
) {
  final out = <String, ({String label, int cents})>{};
  for (final e in entries) {
    for (final l in e.lines) {
      if (l.account != account) continue;
      final old = out[l.auxId];
      out[l.auxId] = (
        label: l.auxLabel.isEmpty ? old?.label ?? '' : l.auxLabel,
        cents: (old?.cents ?? 0) + l.balanceCents,
      );
    }
  }
  return out;
}

/// Journal au format tableur, une ligne par ligne d'écriture.
String journalCsv(
  Iterable<JournalEntry> entries,
  String Function(EntryLine) place,
) {
  String cell(String v) => '"${v.replaceAll('"', '""')}"';
  final out = StringBuffer('\uFEFF');
  void row(List<String> c) => out.write('${c.map(cell).join(';')}\r\n');
  row([
    'Numéro',
    'Journal',
    'Date',
    'Pièce',
    'Libellé',
    'Compte',
    'Intitulé',
    'Auxiliaire',
    'Bien',
    'Débit',
    'Crédit',
    'Statut',
  ]);
  String amount(int c) =>
      c == 0 ? '' : '${c ~/ 100},${(c % 100).toString().padLeft(2, '0')}';
  for (final e in entries.toList()..sort(compareEntries)) {
    for (final l in e.lines) {
      row([
        e.isValidated ? '${e.number}' : '',
        e.journal.code,
        Dates.day(e.date),
        e.piece,
        e.label,
        l.account,
        Accounts.label(l.account),
        l.auxLabel,
        place(l),
        amount(l.debitCents),
        amount(l.creditCents),
        e.isValidated ? 'Validée' : 'Brouillard',
      ]);
    }
  }
  return out.toString();
}
