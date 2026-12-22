import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../data/repository.dart';
import '../../data/sync/sync_remote.dart';
import '../../data/sync/sync_service.dart';
import '../depenses/models/expense.dart';
import 'logic/closing_checks.dart';
import 'logic/fiscal_build.dart';
import 'logic/ledger_build.dart';
import 'models/journal_entry.dart';

/// Validation des écritures : numéros continus, sans trou, une seule fois
/// chacune, même si deux appareils valident en même temps.
///
/// Chaque numéro correspond à un identifiant fixe que le serveur n'accepte
/// qu'une fois. S'il est déjà pris, on relit tout et on recommence avec ce qui
/// reste à valider.
class LedgerService {
  LedgerService({
    required this.sync,
    required this.entries,
    required this.manual,
    required this.expenses,
    required this.load,
  });

  final SyncService sync;
  final Repository<JournalEntry> entries;
  final Repository<JournalEntry> manual;
  final Repository<Expense> expenses;

  /// Relit dans la base tout ce qui sert à calculer le brouillard.
  final Future<LedgerSources?> Function(String companyId) load;

  bool _busy = false;

  Future<T> _exclusive<T>(Future<T> Function() run) async {
    if (_busy) throw const SyncException('Validation déjà en cours.');
    _busy = true;
    try {
      return await run();
    } finally {
      _busy = false;
    }
  }

  static int nextNumber(
    Iterable<JournalEntry> validated,
    String companyId,
    int fiscalYear,
  ) =>
      validated
          .where((e) => e.companyId == companyId && e.fiscalYear == fiscalYear)
          .fold(0, (m, e) => e.number! > m ? e.number! : m) +
      1;

  /// Valide le brouillard jusqu'au [until] inclus, ou seulement [only]
  /// (clés d'origine). Renvoie le nombre d'écritures validées.
  Future<int> validate(
    String companyId, {
    DateTime? until,
    Set<String>? only,
    void Function(int done, int total)? onProgress,
  }) => _exclusive(
    () =>
        _validate(companyId, until: until, only: only, onProgress: onProgress),
  );

  Future<int> _validate(
    String companyId, {
    DateTime? until,
    Set<String>? only,
    void Function(int done, int total)? onProgress,
  }) async {
    var done = 0;
    for (var attempt = 0; attempt < 5; attempt++) {
      await sync.syncOrThrow();
      final sources = await load(companyId);
      if (sources == null) return done;
      final build = buildLedger(sources);
      if (build.issues.any((i) => i.id == 'ouverture' || i.id == 'regime')) {
        throw const SyncException(
          'Terminez les soldes de départ avant de valider.',
        );
      }
      final batch = [
        for (final d in build.drafts)
          if ((until == null || !d.date.isAfter(until)) &&
              (only == null || only.contains(d.originKey)))
            d,
      ];
      final validated = [...sources.validated];
      var conflict = false;
      for (final d in batch) {
        final entry = d.validated(
          nextNumber(validated, companyId, d.fiscalYear),
          DateTime.now(),
        );
        if (!await sync.createOnServer(journalEntryType.sync, entry)) {
          conflict = true;
          break;
        }
        validated.add(entry);
        done++;
        onProgress?.call(done, batch.length);
        if (d.origin == EntryOrigin.manuelle) await manual.delete(d.id);
      }
      if (!conflict) {
        await _lockExpenses(sources, build, validated);
        return done;
      }
    }
    throw const SyncException(
      'Un autre appareil valide en même temps : réessayez.',
    );
  }

  /// Clôture définitive : valide les écritures de l'exercice, recontrôle tout,
  /// puis occupe le dernier numéro. Si un autre appareil a pris ce numéro
  /// entre-temps, on recommence ; après, plus aucune écriture n'est possible.
  Future<void> close(
    String companyId,
    int year, {
    void Function(int done, int total)? onProgress,
  }) => _exclusive(() async {
    for (var attempt = 0; attempt < 5; attempt++) {
      await sync.syncOrThrow();
      var sources = await load(companyId);
      if (sources == null) return;
      void check(LedgerSources s) {
        final build = buildLedger(s);
        final reason = closingUnavailable(s, build, year);
        if (reason != null) throw SyncException(reason);
        final left = closingChecks(s, build, year);
        if (left.isNotEmpty) {
          throw SyncException(
            'Il reste ${left.length} point(s) à traiter : ${left.first.title}.',
          );
        }
      }

      check(sources);
      final end = fiscalYearEnd(year, sources.company.fiscalYearEndMonth);
      await _validate(companyId, until: end, onProgress: onProgress);
      sources = await load(companyId);
      if (sources == null) return;
      check(sources);
      final entries = [
        for (final e in sources.validated)
          if (e.companyId == companyId && e.fiscalYear == year) e,
      ]..sort((a, b) => a.number!.compareTo(b.number!));
      if (buildLedger(sources).drafts.any((d) => !d.date.isAfter(end))) {
        continue;
      }
      final company = buildLedger(sources).sciYears[year];
      final fiscal = fiscalYears(
        sources,
        buildLedger(sources),
        year,
      ).lastOrNull;
      final marker =
          JournalEntry(
            id: 'cloture',
            companyId: companyId,
            fiscalYear: year,
            journal: JournalCode.od,
            date: end,
            label: "Clôture de l'exercice $year",
            lines: const [],
            origin: EntryOrigin.cloture,
            originId: '$year',
            note: 'Empreinte ${fingerprint(entries)}',
            data: company != null
                ? {'is': company.result.toJson()}
                : fiscal == null
                ? null
                : {
                    'lmnp': fiscal.result.toJson(),
                    'generalInLimit': fiscal.input.generalInLimit,
                    'deficitsFirst': fiscal.input.deficitsFirst,
                  },
          ).validated(
            nextNumber(sources.validated, companyId, year),
            DateTime.now(),
          );
      if (await sync.createOnServer(journalEntryType.sync, marker)) {
        return;
      }
    }
    throw const SyncException(
      'Un autre appareil valide en même temps : réessayez.',
    );
  });

  /// Empreinte des écritures d'un exercice : la moindre retouche la change.
  static String fingerprint(Iterable<JournalEntry> entries) => sha256
      .convert(utf8.encode(jsonEncode([for (final e in entries) e.toJson()])))
      .toString();

  /// Une dépense dont toutes les écritures sont validées est verrouillée.
  Future<void> _lockExpenses(
    LedgerSources before,
    LedgerBuild build,
    List<JournalEntry> validated,
  ) async {
    final booked = {for (final e in activeEntries(validated)) e.originKey};
    for (final e in before.expenses) {
      if (e.companyId != before.company.id ||
          e.state != ExpenseState.validee ||
          e.paymentDate == null) {
        continue;
      }
      final keys = [
        '${EntryOrigin.depense.name}:${e.id}',
        if (before.book.isSci && e.openingLineId.isEmpty)
          '${EntryOrigin.depensePaiement.name}:${e.id}',
      ];
      if (!keys.every(booked.contains)) continue;
      await expenses.save(e.copyWith(state: ExpenseState.comptabilisee));
    }
  }

  /// Annule une écriture validée par son inverse. La source redevient
  /// modifiable et une nouvelle écriture est proposée.
  Future<void> reverse(
    JournalEntry entry, {
    required String reason,
    required DateTime date,
  }) => _exclusive(() async {
    for (var attempt = 0; attempt < 5; attempt++) {
      await sync.syncOrThrow();
      final sources = await load(entry.companyId);
      if (sources == null) return;
      if (!activeEntries(sources.validated).any((e) => e.id == entry.id)) {
        throw const SyncException('Cette écriture est déjà annulée.');
      }
      if (entry.origin == EntryOrigin.cloture) {
        throw const SyncException('Un exercice clos ne se rouvre pas.');
      }
      // Jamais avant l'écriture qu'elle annule.
      final endMonth = sources.company.fiscalYearEndMonth;
      final closed = closedYears(sources.validated, entry.companyId);
      var day = date.isBefore(entry.date) ? entry.date : date;
      // Une erreur d'un exercice clos se corrige sur l'exercice ouvert.
      while (closed.contains(fiscalYearOf(day, endMonth))) {
        final end = fiscalYearEnd(fiscalYearOf(day, endMonth), endMonth);
        day = DateTime(end.year, end.month, end.day + 1);
      }
      final year = fiscalYearOf(day, endMonth);
      final reversal = entry
          .reverse(day, year, reason)
          .validated(
            nextNumber(sources.validated, entry.companyId, year),
            DateTime.now(),
          );
      if (!await sync.createOnServer(journalEntryType.sync, reversal)) continue;
      if (entry.origin == EntryOrigin.depense ||
          entry.origin == EntryOrigin.depensePaiement) {
        final e = await expenses.getById(entry.originId);
        if (e != null && e.isLocked) {
          await expenses.save(
            e.copyWith(
              state: e.isComplete
                  ? ExpenseState.validee
                  : ExpenseState.aCompleter,
            ),
          );
        }
      }
      return;
    }
    throw const SyncException(
      'Un autre appareil valide en même temps : réessayez.',
    );
  });

  /// Enregistre une écriture manuelle au brouillard.
  Future<void> saveManual(JournalEntry e) => manual.save(e);
}
