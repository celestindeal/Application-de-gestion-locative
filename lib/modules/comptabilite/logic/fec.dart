import '../../../domain/compta/accounts.dart';
import '../models/journal_entry.dart';

String _day(DateTime d) =>
    '${d.year}${d.month.toString().padLeft(2, '0')}'
    '${d.day.toString().padLeft(2, '0')}';

String _amount(int cents) =>
    '${cents ~/ 100},${(cents % 100).toString().padLeft(2, '0')}';

const _columns = [
  'JournalCode',
  'JournalLib',
  'EcritureNum',
  'EcritureDate',
  'CompteNum',
  'CompteLib',
  'CompAuxNum',
  'CompAuxLib',
  'PieceRef',
  'PieceDate',
  'EcritureLib',
  'Debit',
  'Credit',
  'EcritureLet',
  'DateLet',
  'ValidDate',
  'Montantdevise',
  'Idevise',
];

/// Colonnes ajoutées pour une comptabilité de trésorerie (LMNP).
const _cashColumns = ['DateRglt', 'ModeRglt', 'NatOp', 'IdClient'];

/// Nom réglementaire : `<SIREN>FEC<AAAAMMJJ>.txt`.
String fecName(String siren, DateTime end) =>
    '${siren.replaceAll(RegExp(r'\D'), '')}FEC${_day(end)}.txt';

/// Fichier des écritures comptables d'un exercice (LPF, art. A47 A-1) :
/// écritures validées seulement, dans l'ordre de leur numéro.
String buildFec(Iterable<JournalEntry> entries, {required bool cash}) {
  final list = [
    for (final e in entries)
      if (e.isValidated && e.lines.isNotEmpty) e,
  ]..sort((a, b) => a.number!.compareTo(b.number!));
  // Une dette lettrée est soldée à la date de la dernière écriture du groupe.
  final settled = <String, DateTime>{};
  for (final e in list) {
    for (final l in e.lines) {
      if (l.letter.isEmpty) continue;
      final old = settled[l.letter];
      if (old == null || e.date.isAfter(old)) settled[l.letter] = e.date;
    }
  }
  final out = StringBuffer();
  void row(List<String> cells) => out.write(
    '${cells.map((c) => c.replaceAll(RegExp(r'[\t\r\n]+'), ' ')).join('\t')}'
    '\r\n',
  );
  row([..._columns, if (cash) ..._cashColumns]);
  for (final e in list) {
    final paid = e.lines.any(
      (l) => l.account == Accounts.bank || l.account == Accounts.owner,
    );
    for (final l in e.lines) {
      row([
        e.journal.code,
        e.journal.label,
        '${e.number}',
        _day(e.date),
        l.account,
        Accounts.label(l.account),
        l.auxId,
        l.auxLabel,
        e.piece.isEmpty ? e.reference : e.piece,
        _day(e.date),
        e.label.isEmpty ? e.origin.label : e.label,
        _amount(l.debitCents),
        _amount(l.creditCents),
        l.letter,
        if (l.letter.isEmpty) '' else _day(settled[l.letter]!),
        _day(e.validatedAt ?? e.date),
        '',
        '',
        if (cash) ...[
          paid ? _day(e.date) : '',
          // Le moyen de paiement n'est pas connu : laissé vide.
          '',
          e.origin.label,
          l.account == Accounts.tenants ? l.auxId : '',
        ],
      ]);
    }
  }
  return out.toString();
}
