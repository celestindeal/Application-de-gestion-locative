import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../models/expense.dart';
import '../models/receipt.dart';
import 'text_match.dart';

/// Écart de dates au plus pour soupçonner un doublon.
const duplicateDays = 3;

/// Dépenses de [others] qui ressemblent à [e] : même entité, même montant,
/// fournisseur proche et dates à trois jours près, ou même justificatif
/// (empreinte du fichier, ou nom de fichier du journal pour un même montant).
List<Expense> findDuplicates(
  Expense e,
  Iterable<Expense> others, {
  Map<String, Receipt> receipts = const {},
}) {
  Set<String> hashes(Expense x) => {
    for (final id in x.receiptIds)
      if (receipts[id]?.sha256 case final h? when h.isNotEmpty) h,
  };
  final mine = hashes(e);
  return [
    for (final o in others)
      if (o.id != e.id && !o.isCancelled)
        if (hashes(o).any(mine.contains) || _sameExpense(e, o)) o,
  ];
}

bool _sameExpense(Expense a, Expense b) =>
    // Deux modèles récurrents : voulu (même assureur pour deux biens).
    (a.recurringId == null || b.recurringId == null) &&
    a.companyId == b.companyId &&
    a.totalCents == b.totalCents &&
    a.totalCents != 0 &&
    similarSupplier(a.title, b.title) &&
    _gap(a.effectiveDate, b.effectiveDate) <= duplicateDays;

int _gap(DateTime a, DateTime b) => (Dates.daysInclusive(a, b) - 1).abs();

/// Identifiant d'une paire, le même quel que soit l'ordre.
String duplicateKey(String a, String b) => const Uuid().v5(
  Namespace.url.value,
  'doublon:${([a, b]..sort()).join('|')}',
);

/// Paires suspectes, une seule fois chacune.
List<(Expense, Expense)> duplicatePairs(
  List<Expense> expenses, {
  Map<String, Receipt> receipts = const {},
}) {
  final active = expenses.where((e) => !e.isCancelled).toList();
  // Seules des dépenses de même montant ou avec un fichier peuvent coïncider.
  final byAmount = <int, List<Expense>>{};
  for (final e in active) {
    (byAmount[e.totalCents] ??= []).add(e);
  }
  final withFile = active.where((e) => e.hasReceipt).toList();
  final seen = <String>{};
  return [
    for (final e in active)
      for (final o in findDuplicates(e, {
        ...byAmount[e.totalCents]!,
        if (e.hasReceipt) ...withFile,
      }, receipts: receipts))
        if (seen.add(duplicateKey(e.id, o.id))) (e, o),
  ];
}
