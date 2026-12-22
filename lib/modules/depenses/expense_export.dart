import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../../core/format.dart';
import 'models/expense.dart';
import 'models/receipt.dart';

String _cell(String s) => '"${s.replaceAll('"', '""')}"';

String _amount(int cents) {
  final s = (cents.abs() / 100).toStringAsFixed(2).replaceAll('.', ',');
  return cents < 0 ? '-$s' : s;
}

/// Une ligne par ligne de ventilation, lisible dans un tableur.
String expensesCsv(
  List<Expense> expenses, {
  required String Function(String id) company,
  required String Function(ExpenseLine) place,
  required Map<String, Receipt> receipts,
}) {
  final out = StringBuffer('\uFEFF');
  void row(List<String> cells) =>
      out.write('${cells.map(_cell).join(';')}\r\n');
  row([
    'Entité',
    'Date facture',
    'Date paiement',
    'Fournisseur',
    'Objet',
    'N° facture',
    'Catégorie',
    'Compte',
    'Bien',
    'Montant',
    'Récupérable',
    'Payé avec',
    'Statut',
    'Justificatif',
    'Notes',
  ]);
  for (final e in expenses) {
    for (final l in e.lines) {
      row([
        company(e.companyId),
        Dates.day(e.invoiceDate),
        e.paymentDate == null ? '' : Dates.day(e.paymentDate!),
        e.supplier,
        e.label,
        e.invoiceNumber,
        l.category?.label ?? '',
        l.category?.account ?? '',
        place(l),
        _amount(l.amountCents),
        _amount(l.recoverableCents),
        [e.payer?.label ?? '', e.payerName].join(' ').trim(),
        e.state.label,
        e.receiptIds.isEmpty
            ? e.noReceiptReason
            : e.receiptIds.map((id) => receipts[id]?.fileName ?? id).join(', '),
        e.notes,
      ]);
    }
  }
  return out.toString();
}

/// Archive pour le comptable : le tableau et les justificatifs rangés par
/// entité, année et fournisseur. [missing] : justificatifs introuvables.
Future<({Uint8List zip, List<String> missing})> buildExpensesZip(
  List<Expense> expenses, {
  required String Function(String id) company,
  required String Function(ExpenseLine) place,
  required Map<String, Receipt> receipts,
  required Future<Uint8List> Function(String id) readFile,
}) async {
  final archive = Archive();
  final missing = await addExpenses(
    archive,
    expenses,
    company: company,
    place: place,
    receipts: receipts,
    readFile: readFile,
  );
  return (zip: ZipEncoder().encodeBytes(archive), missing: missing);
}

/// Ajoute à une archive le tableau des dépenses et leurs justificatifs.
/// Renvoie les justificatifs introuvables.
Future<List<String>> addExpenses(
  Archive archive,
  List<Expense> expenses, {
  required String Function(String id) company,
  required String Function(ExpenseLine) place,
  required Map<String, Receipt> receipts,
  required Future<Uint8List> Function(String id) readFile,
}) async {
  void add(String name, List<int> bytes) =>
      archive.addFile(ArchiveFile.bytes(name, bytes));
  add(
    'depenses.csv',
    utf8.encode(
      expensesCsv(expenses, company: company, place: place, receipts: receipts),
    ),
  );
  String folder(String s) {
    final clean = s.replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ').trim();
    return clean.isEmpty || clean.startsWith('.') ? 'À préciser' : clean;
  }

  // Deux tickets du même jour chez le même fournisseur ont le même nom.
  final names = <String>{};
  String freeName(String path) {
    final dot = path.lastIndexOf('.');
    final cut = dot > path.lastIndexOf('/') ? dot : path.length;
    var name = path;
    for (var n = 2; !names.add(name); n++) {
      name = '${path.substring(0, cut)} ($n)${path.substring(cut)}';
    }
    return name;
  }

  final missing = <String>[];
  final done = <String>{};
  for (final e in expenses) {
    for (final id in e.receiptIds) {
      final r = receipts[id];
      if (r == null || !done.add(id)) continue;
      try {
        final bytes = await readFile(id);
        add(
          freeName(
            '${folder(company(e.companyId))}/Factures ${e.invoiceDate.year}/'
            '${folder(e.supplier)}/${r.fileName}',
          ),
          bytes,
        );
      } catch (_) {
        missing.add(r.fileName);
      }
    }
  }
  if (missing.isNotEmpty) {
    add('justificatifs manquants.txt', utf8.encode(missing.join('\r\n')));
  }
  return missing;
}
