import 'package:flutter/material.dart' show DateUtils;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../depenses/depenses_providers.dart';
import '../financement/financement_providers.dart';
import '../location/location_providers.dart';
import '../patrimoine/patrimoine_providers.dart';
import '../societes/models/company.dart';
import '../societes/societes_providers.dart';
import 'ledger_service.dart';
import 'logic/ledger_build.dart';
import 'models/accounting_book.dart';
import 'models/bank_line.dart';
import 'models/fiscal_closing.dart';
import 'models/fixed_asset.dart';
import 'models/journal_entry.dart';

final bookRepositoryProvider = typedRepository(accountingBookType);
final entryRepositoryProvider = typedRepository(journalEntryType);
final manualEntryRepositoryProvider = typedRepository(manualEntryType);
final assetRepositoryProvider = typedRepository(fixedAssetType);
final closingRepositoryProvider = typedRepository(fiscalClosingType);
final bankLineRepositoryProvider = typedRepository(bankLineType);

final booksProvider = StreamProvider<List<AccountingBook>>(
  (ref) => ref.watch(bookRepositoryProvider).watchAll(),
);
final validatedEntriesProvider = StreamProvider<List<JournalEntry>>(
  (ref) => ref.watch(entryRepositoryProvider).watchAll(),
);
final manualEntriesProvider = StreamProvider<List<JournalEntry>>(
  (ref) => ref.watch(manualEntryRepositoryProvider).watchAll(),
);

final assetsProvider = StreamProvider<List<FixedAsset>>(
  (ref) => ref.watch(assetRepositoryProvider).watchAll(),
);
final closingsProvider = StreamProvider<List<FiscalClosing>>(
  (ref) => ref.watch(closingRepositoryProvider).watchAll(),
);

final bankLinesProvider = StreamProvider<List<BankLine>>(
  (ref) => ref.watch(bankLineRepositoryProvider).watchAll(),
);

final bookProvider = Provider.family<AccountingBook?, String>(
  (ref, id) =>
      ref.watch(booksProvider).value?.where((b) => b.id == id).firstOrNull,
);

/// Entité affichée : celle de la navigation, sinon la seule tenue ici.
final accountingCompanyProvider = Provider.family<Company?, String>(
  (ref, id) => (ref.watch(companiesProvider).value ?? const <Company>[])
      .where((c) => c.id == id)
      .firstOrNull,
);

/// Comptabilité d'une entité : brouillard, points à traiter et écritures
/// validées. Null : pas encore chargée, ou pas commencée.
typedef Ledger = ({
  LedgerSources sources,
  List<JournalEntry> drafts,
  List<LedgerIssue> issues,
  List<JournalEntry> validated,
  LedgerBuild build,
});

final ledgerProvider = Provider.family<Ledger?, String>((ref, companyId) {
  final company = ref.watch(accountingCompanyProvider(companyId));
  final book = ref.watch(bookProvider(companyId));
  final buildings = ref.watch(buildingsProvider).value;
  final lots = ref.watch(propertiesProvider).value;
  final expenses = ref.watch(expensesProvider).value;
  final leases = ref.watch(leasesProvider).value;
  final payments = ref.watch(paymentsProvider).value;
  final loans = ref.watch(loansProvider).value;
  final operations = ref.watch(loanOperationsProvider).value;
  final manual = ref.watch(manualEntriesProvider).value;
  final validated = ref.watch(validatedEntriesProvider).value;
  final assets = ref.watch(assetsProvider).value;
  final closings = ref.watch(closingsProvider).value;
  final books = ref.watch(booksProvider).value;
  final accepted = ref.watch(dismissalsProvider).value;
  final bankLines = ref.watch(bankLinesProvider).value;
  if (company == null ||
      book == null ||
      buildings == null ||
      lots == null ||
      expenses == null ||
      leases == null ||
      payments == null ||
      loans == null ||
      operations == null ||
      manual == null ||
      validated == null ||
      assets == null ||
      closings == null ||
      books == null ||
      bankLines == null ||
      accepted == null) {
    return null;
  }
  final sources = LedgerSources(
    company: company,
    book: book,
    today: DateUtils.dateOnly(DateTime.now()),
    buildings: buildings,
    lots: lots,
    expenses: expenses,
    leases: leases,
    payments: payments,
    loans: loans,
    operations: operations,
    manual: manual,
    validated: validated,
    assets: assets,
    closings: closings,
    books: books,
    bankLines: bankLines,
    accepted: {for (final a in accepted) a.id},
  );
  final build = buildLedger(sources);
  return (
    sources: sources,
    build: build,
    drafts: build.drafts,
    issues: build.issues,
    validated: [
      for (final e in validated)
        if (e.companyId == companyId) e,
    ],
  );
});

final ledgerServiceProvider = Provider<LedgerService>((ref) {
  Future<LedgerSources?> load(String id) async {
    final company = await ref.read(companyRepositoryProvider).getById(id);
    final book = await ref.read(bookRepositoryProvider).getById(id);
    if (company == null || book == null) return null;
    return LedgerSources(
      company: company,
      book: book,
      today: DateUtils.dateOnly(DateTime.now()),
      buildings: await ref.read(buildingRepositoryProvider).getAll(),
      lots: await ref.read(propertyRepositoryProvider).getAll(),
      expenses: await ref.read(expenseRepositoryProvider).getAll(),
      leases: await ref.read(leaseRepositoryProvider).getAll(),
      payments: await ref.read(paymentRepositoryProvider).getAll(),
      loans: await ref.read(loanRepositoryProvider).getAll(),
      operations: await ref.read(loanOperationRepositoryProvider).getAll(),
      manual: await ref.read(manualEntryRepositoryProvider).getAll(),
      validated: await ref.read(entryRepositoryProvider).getAll(),
      assets: await ref.read(assetRepositoryProvider).getAll(),
      closings: await ref.read(closingRepositoryProvider).getAll(),
      books: await ref.read(bookRepositoryProvider).getAll(),
      bankLines: await ref.read(bankLineRepositoryProvider).getAll(),
      accepted: {
        for (final a in await ref.read(dismissalRepositoryProvider).getAll())
          a.id,
      },
    );
  }

  return LedgerService(
    sync: ref.watch(syncServiceProvider),
    entries: ref.watch(entryRepositoryProvider),
    manual: ref.watch(manualEntryRepositoryProvider),
    expenses: ref.watch(expenseRepositoryProvider),
    load: load,
  );
});
