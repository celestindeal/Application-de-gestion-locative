import 'package:uuid/uuid.dart';

import '../../../domain/compta/accounts.dart';
import '../../depenses/logic/journal_import.dart';
import '../models/accounting_book.dart';

int? _cents(String s) {
  final c = s.replaceAll(RegExp(r'[^0-9,.\-]'), '').replaceAll(',', '.');
  final v = double.tryParse(c);
  return v == null ? null : (v * 100).round();
}

/// Soldes collés depuis un tableur : compte (avec ou sans libellé), libellé,
/// débit, crédit. [unread] : lignes non comprises, à montrer.
({List<OpeningLine> lines, List<String> unread}) parseOpening(String input) {
  final lines = <OpeningLine>[];
  final unread = <String>[];
  for (final cells in parseTable(input)) {
    final c = cells.map((x) => x.trim()).toList();
    if (c.every((x) => x.isEmpty)) continue;
    final m = RegExp(r'^(\d{3,8})\s*(.*)$').firstMatch(c.first);
    if (m == null) {
      // En-tête ou total : rien à reprendre, sauf s'il y a un montant isolé.
      if (!RegExp('total|compte', caseSensitive: false).hasMatch(c.first)) {
        unread.add(c.join(' '));
      }
      continue;
    }
    final account = m[1]!.padRight(6, '0').substring(0, 6);
    final label = [
      m[2]!,
      if (c.length > 3) ...c.sublist(1, c.length - 2),
    ].where((x) => x.isNotEmpty).join(' ');
    final debit = c.length < 3 ? null : _cents(c[c.length - 2]) ?? 0;
    final credit = c.length < 3 ? null : _cents(c.last) ?? 0;
    if (debit == null ||
        credit == null ||
        debit < 0 ||
        credit < 0 ||
        (debit == 0) == (credit == 0) ||
        Accounts.find(account) == null) {
      unread.add(c.join(' '));
      continue;
    }
    lines.add(
      OpeningLine(
        id: const Uuid().v4(),
        account: account,
        label: label,
        debitCents: debit,
        creditCents: credit,
      ),
    );
  }
  return (lines: lines, unread: unread);
}
