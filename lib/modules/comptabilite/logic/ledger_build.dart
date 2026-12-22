import '../../../core/format.dart';
import '../../../domain/compta/accounts.dart';
import '../../../domain/compta/allocation.dart';
import '../../../domain/compta/depreciation.dart';
import '../../../domain/compta/is_tax.dart';
import '../../../domain/compta/lmnp_tax.dart';
import '../../depenses/logic/text_match.dart';
import '../../depenses/models/expense.dart';
import '../../depenses/models/expense_category.dart';
import '../../financement/loan_tracking.dart';
import '../../financement/models/loan.dart';
import '../../financement/models/loan_operation.dart';
import '../../location/models/lease.dart';
import '../../location/models/rent_payment.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/models/property.dart';
import '../../societes/models/company.dart';
import '../models/accounting_book.dart';
import '../models/bank_line.dart';
import '../models/fiscal_closing.dart';
import '../models/fixed_asset.dart';
import '../models/journal_entry.dart';
import 'ledger_reports.dart';

part 'closing_build.dart';
part 'sci_build.dart';

/// Tout ce dont la comptabilité d'une entité a besoin.
class LedgerSources {
  const LedgerSources({
    required this.company,
    required this.book,
    required this.today,
    this.buildings = const [],
    this.lots = const [],
    this.expenses = const [],
    this.leases = const [],
    this.payments = const [],
    this.loans = const [],
    this.operations = const [],
    this.manual = const [],
    this.validated = const [],
    this.assets = const [],
    this.closings = const [],
    this.books = const [],
    this.bankLines = const [],
    this.accepted = const {},
    this.forecastUntil,
  });

  final Company company;
  final AccountingBook book;
  final DateTime today;
  final List<Building> buildings;
  final List<Property> lots;
  final List<Expense> expenses;
  final List<Lease> leases;
  final List<RentPayment> payments;
  final List<Loan> loans;
  final List<LoanOperation> operations;

  /// Écritures saisies à la main, au brouillard.
  final List<JournalEntry> manual;

  /// Écritures validées, toutes entités confondues.
  final List<JournalEntry> validated;

  final List<FixedAsset> assets;
  final List<FiscalClosing> closings;

  /// Réglages de toutes les entités : celles du même foyer partagent des
  /// plafonds.
  final List<AccountingBook> books;

  /// Relevés bancaires importés : un contrôle, jamais une source d'écriture.
  final List<BankLine> bankLines;

  /// Points acceptés par l'utilisateur, avec un motif ([LedgerIssue.id]).
  final Set<String> accepted;

  /// Compte aussi les amortissements des exercices ouverts jusqu'à celui-ci,
  /// même si leur clôture n'est pas commencée : pour une estimation.
  final int? forecastUntil;

  LedgerSources copyWith({
    Set<String>? accepted,
    int? forecastUntil,
    List<Expense>? expenses,
    List<FixedAsset>? assets,
    List<JournalEntry>? manual,
  }) => LedgerSources(
    company: company,
    book: book,
    today: today,
    buildings: buildings,
    lots: lots,
    expenses: expenses ?? this.expenses,
    leases: leases,
    payments: payments,
    loans: loans,
    operations: operations,
    manual: manual ?? this.manual,
    validated: validated,
    assets: assets ?? this.assets,
    bankLines: bankLines,
    closings: closings,
    books: books,
    accepted: accepted ?? this.accepted,
    forecastUntil: forecastUntil ?? this.forecastUntil,
  );
}

enum IssueKind {
  /// À corriger dans la fiche d'origine ou les réglages.
  corriger,

  /// Dépense d'avant la reprise : solder une dette de départ, ou la compter.
  rattacher,

  /// L'utilisateur peut confirmer que c'est voulu.
  confirmer,

  /// La source d'une écriture validée a changé : proposer de l'annuler.
  ecart,

  /// Écriture proposée, à créer d'un clic.
  proposer,

  /// Dette de départ à solder par les paiements de l'année.
  solder,
}

/// Un point qui empêche une écriture, ou mérite un contrôle.
class LedgerIssue {
  const LedgerIssue({
    required this.id,
    required this.title,
    required this.message,
    this.kind = IssueKind.corriger,
    this.route,
    this.sourceId = '',
    this.suggestion,
    this.blocking = true,
    this.date,
  });
  final String id;
  final String title;
  final String message;
  final IssueKind kind;

  /// Page où régler le problème.
  final String? route;
  final String sourceId;
  final JournalEntry? suggestion;
  final bool blocking;

  /// Jour concerné : un point de l'an prochain ne bloque pas la clôture.
  final DateTime? date;
}

class LedgerBuild {
  const LedgerBuild({
    required this.drafts,
    required this.issues,
    this.previews = const [],
    this.items = const [],
    this.capital = const [],
    this.closedYears = const {},
    this.sciYears = const {},
  });

  /// Écritures au brouillard, dans l'ordre où elles seront numérotées.
  final List<JournalEntry> drafts;
  final List<LedgerIssue> issues;

  /// Écritures de clôture datées de plus tard : à voir, pas à valider.
  final List<JournalEntry> previews;
  final List<ClosingItem> items;

  /// Dépenses immobilisées qui attendent leur mise en service.
  final List<CapitalLine> capital;
  final Set<int> closedYears;

  /// SCI : impôt de chaque exercice.
  final Map<int, SciYear> sciYears;
}

/// Exercice d'une date : l'année de sa clôture.
int fiscalYearOf(DateTime d, int endMonth) =>
    d.month > endMonth ? d.year + 1 : d.year;

/// Compte qui représente la banque de l'entité.
String treasuryAccount(LedgerSources s) =>
    !s.book.isSci && s.book.treasury == TreasuryMode.exploitant108
    ? Accounts.owner
    : Accounts.bank;

/// Écritures validées toujours en vigueur (ni annulées, ni annulation).
List<JournalEntry> activeEntries(Iterable<JournalEntry> validated) {
  final reversed = {for (final e in validated) e.reversesId};
  return [
    for (final e in validated)
      if (e.reversesId.isEmpty && !reversed.contains(e.id)) e,
  ];
}

/// Motif d'un cas non couvert : jamais d'écriture inventée.
class _Blocked implements Exception {
  const _Blocked(this.message, {this.kind = IssueKind.corriger});
  final String message;
  final IssueKind kind;
}

LedgerBuild buildLedger(LedgerSources s) => _Builder(s).build();

class _Builder {
  _Builder(this.s);
  final LedgerSources s;
  final _all = <JournalEntry>[];
  final _issues = <LedgerIssue>[];
  final items = <ClosingItem>[];
  final capital = <CapitalLine>[];
  final _previews = <JournalEntry>[];
  final sciYears = <int, SciYear>{};

  /// Loyers encaissés hors charges, par exercice et par immeuble.
  final _rentReceived = <(int, String?), int>{};
  late final _closed = closedYears(s.validated, s.company.id);
  late final _closings = [
    for (final c in s.closings)
      if (c.companyId == s.company.id) c,
  ];
  late final _activeByKey = {
    for (final e in activeEntries(
      s.validated.where((e) => e.companyId == s.company.id),
    ))
      e.originKey: e,
  };

  AccountingBook get book => s.book;
  bool get sci => book.isSci;
  DateTime get start => book.startDate;

  late final _buildingIds = {
    for (final b in s.buildings)
      if (b.companyId == s.company.id && !b.isProject) b.id,
  };
  late final _lots = {
    for (final p in s.lots)
      if (_buildingIds.contains(p.buildingId)) p.id: p,
  };
  late final _leases = {
    for (final l in s.leases)
      if (_lots.containsKey(l.propertyId)) l.id: l,
  };

  /// Une opération datée de demain n'est pas encore comptable.
  bool _future(DateTime d) => d.isAfter(s.today);

  void _issue(
    String id,
    String title,
    String message, {
    IssueKind kind = IssueKind.corriger,
    String? route,
    String sourceId = '',
    JournalEntry? suggestion,
    bool blocking = true,
    DateTime? date,
  }) {
    if (s.accepted.contains(id)) return;
    _issues.add(
      LedgerIssue(
        id: id,
        title: title,
        message: message,
        kind: kind,
        route: route,
        sourceId: sourceId,
        suggestion: suggestion,
        blocking: blocking,
        date: date,
      ),
    );
  }

  JournalEntry _entry({
    required EntryOrigin origin,
    required String originId,
    required JournalCode journal,
    required DateTime date,
    required String label,
    required List<EntryLine> lines,
    String piece = '',
  }) => JournalEntry(
    id: '${origin.name}:$originId',
    companyId: s.company.id,
    fiscalYear: fiscalYearOf(date, s.company.fiscalYearEndMonth),
    journal: journal,
    date: date,
    piece: piece,
    label: label,
    lines: lines,
    origin: origin,
    originId: originId,
    createdAt: date,
  );

  void _add(JournalEntry e) {
    // Une ligne et sa contrepartie sur le même compte ne changent rien.
    final lines = [
      for (final l in e.lines)
        if (l.debitCents != 0 || l.creditCents != 0) l,
    ];
    if (lines.isEmpty) return;
    final clean = _entry(
      origin: e.origin,
      originId: e.originId,
      journal: e.journal,
      date: e.date,
      label: e.label,
      piece: e.piece,
      lines: lines,
    );
    final problem = clean.problem;
    if (problem != null) {
      _issue('refus:${clean.originKey}', clean.label, problem);
      return;
    }
    _all.add(clean);
  }

  LedgerBuild build() {
    if (BookRegime.forCompany(s.company.kind) != book.regime) {
      return LedgerBuild(
        drafts: const [],
        issues: [
          LedgerIssue(
            id: 'regime',
            title: 'Régime non géré',
            message:
                '« ${s.company.kind.label} » : seuls le LMNP au réel (nom '
                "propre) et la SCI à l'IS sont pris en charge.",
            route: '/societes/${s.company.id}',
          ),
        ],
      );
    }
    _opening();
    _expenses();
    _rents();
    _deposits();
    _loans();
    _assets();
    _closingEntries();
    for (final m in s.manual) {
      if (m.companyId == s.company.id) _all.add(m);
    }
    if (sci) {
      _allocations();
      _companyTaxes();
    }
    final drafts = _pending();
    if (sci) _partners(drafts);
    return LedgerBuild(
      drafts: drafts,
      issues: _issues,
      previews: _previews,
      items: items,
      capital: capital,
      closedYears: _closed,
      sciYears: sciYears,
    );
  }

  /// Le compte courant d'un associé n'est jamais débiteur.
  void _partners(List<JournalEntry> drafts) {
    final balances = auxiliaryBalances([
      for (final e in s.validated)
        if (e.companyId == s.company.id && e.origin != EntryOrigin.aNouveau) e,
      for (final e in drafts)
        if (e.origin != EntryOrigin.aNouveau) e,
    ], Accounts.partners);
    for (final b in balances.entries) {
      if (b.value.cents <= 0) continue;
      _issue(
        'associe:${b.key}',
        'Compte courant de ${b.value.label} débiteur',
        "Il doit ${Money.format(b.value.cents)} à la société : c'est interdit "
            'pour une personne physique. Enregistrez son remboursement.',
      );
    }
  }

  /// Retire ce qui est déjà validé et signale les écarts avec les sources.
  List<JournalEntry> _pending() {
    final active = _activeByKey;
    final built = {for (final e in _all) e.originKey: e};
    for (final e in active.values) {
      if (e.origin == EntryOrigin.manuelle || e.origin == EntryOrigin.cloture) {
        continue;
      }
      // Figées avec l'exercice.
      if (_closed.contains(e.fiscalYear) && e.origin.isClosing) continue;
      final now = built[e.originKey];
      if (now != null && now.sameAs(e)) continue;
      _issue(
        'ecart:${e.id}',
        e.label,
        now == null
            ? "L'élément à l'origine de l'écriture ${e.reference} n'existe "
                  'plus, ou ne peut plus être comptabilisé.'
            : "Modifié après la validation de l'écriture ${e.reference}. "
                  "Annulez-la pour qu'une nouvelle soit proposée.",
        kind: IssueKind.ecart,
        sourceId: e.id,
      );
    }
    int rank(JournalEntry e) => switch (e.origin) {
      EntryOrigin.ouverture || EntryOrigin.aNouveau => 0,
      EntryOrigin.interetsCourus || EntryOrigin.extourne => 1,
      EntryOrigin.miseEnService => 3,
      EntryOrigin.dotation || EntryOrigin.regularisation => 4,
      EntryOrigin.sortie => 5,
      EntryOrigin.crl || EntryOrigin.interetsAssocies => 6,
      EntryOrigin.impot => 7,
      _ => 2,
    };
    final drafts = <JournalEntry>[];
    for (final e in _all) {
      if (active.containsKey(e.originKey)) continue;
      if (_closed.contains(e.fiscalYear)) {
        _late(e);
      } else if (e.origin.isClosing && _future(e.date)) {
        _previews.add(e);
      } else {
        drafts.add(e);
      }
    }
    return drafts..sort((a, b) {
      final d = a.date.compareTo(b.date);
      if (d != 0) return d;
      final r = rank(a).compareTo(rank(b));
      return r != 0 ? r : a.originKey.compareTo(b.originKey);
    });
  }

  /// Une opération arrivée après la clôture se corrige sur l'exercice ouvert.
  void _late(JournalEntry e) {
    final day = _yearStart(_openYear);
    final manual = e.origin == EntryOrigin.manuelle;
    _issue(
      'clos:${e.originKey}:${e.debitCents}',
      '${e.label} · ${Dates.day(e.date)}',
      "L'exercice ${e.fiscalYear} est clos. "
          "${manual ? 'Changez la date de cette écriture.' : 'Elle peut être '
                    'comptée au ${Dates.day(day)}, avec une note.'}",
      kind: manual ? IssueKind.corriger : IssueKind.proposer,
      route: manual
          ? '/comptabilite/${s.company.id}/ecriture?modifier=${e.id}'
          : null,
      suggestion: manual
          ? null
          : JournalEntry(
              id: e.id,
              companyId: e.companyId,
              fiscalYear: _openYear,
              journal: e.journal,
              date: day,
              piece: e.piece,
              label: e.label,
              lines: e.lines,
              origin: e.origin,
              note: "Concerne l'exercice clos ${e.fiscalYear}",
            ),
      date: day,
    );
  }

  // ---- Soldes de départ ----------------------------------------------------

  void _opening() {
    if (!book.openingDone) {
      _issue(
        'ouverture',
        'Soldes de départ à saisir',
        'Reprenez le bilan de clôture précédent, ou indiquez que '
            "l'activité commence.",
        route: '/comptabilite/${s.company.id}/ouverture',
      );
      return;
    }
    if (book.opening.isEmpty) return;
    if (book.openingGap != 0) {
      _issue(
        'ouverture',
        'Soldes de départ déséquilibrés',
        'Écart de ${Money.format(book.openingGap.abs())} entre débit et '
            'crédit.',
        route: '/comptabilite/${s.company.id}/ouverture',
      );
      return;
    }
    final label = {for (final l in s.loans) l.id: l.label};
    _add(
      _entry(
        origin: EntryOrigin.ouverture,
        originId: s.company.id,
        journal: JournalCode.an,
        date: start,
        label: 'Soldes de départ',
        lines: [
          for (final l in book.opening)
            EntryLine(
              account: l.account,
              debitCents: l.debitCents,
              creditCents: l.creditCents,
              auxId: l.loanId ?? (l.isDebt ? l.id : ''),
              auxLabel: label[l.loanId] ?? l.label,
              buildingId: l.buildingId,
              letter: l.isDebt ? l.id : '',
            ),
        ],
      ),
    );
    // Les intérêts courus à la clôture précédente sont contre-passés.
    final accrued = book.opening
        .where((l) => l.account == Accounts.accruedInterest)
        .toList();
    if (accrued.isNotEmpty) {
      _add(
        _entry(
          origin: EntryOrigin.interetsCourus,
          originId: s.company.id,
          journal: JournalCode.od,
          date: start,
          label: 'Reprise des intérêts courus',
          lines: [
            for (final l in accrued) ...[
              EntryLine.signed(
                l.account,
                l.creditCents - l.debitCents,
                auxId: l.loanId ?? '',
                auxLabel: label[l.loanId] ?? l.label,
                buildingId: l.buildingId,
              ),
              EntryLine.signed(
                Accounts.interest,
                l.debitCents - l.creditCents,
                auxId: l.loanId ?? '',
                auxLabel: label[l.loanId] ?? l.label,
                buildingId: l.buildingId,
              ),
            ],
          ],
        ),
      );
    }
    for (final l in book.opening) {
      if (const ['418100', '486000', '487000'].contains(l.account) ||
          (!sci && l.account == Accounts.tenants)) {
        _issue(
          'regul:${l.id}',
          '${Accounts.label(l.account)} : ${l.label}',
          'À reprendre par une écriture manuelle sur le compte de charge ou '
              'de loyer concerné.',
          kind: IssueKind.confirmer,
          blocking: false,
        );
      }
    }
  }

  // ---- Dépenses ------------------------------------------------------------

  /// Reste à solder de chaque dette de départ.
  late final _debts = {
    for (final l in book.opening)
      if (l.isDebt) l.id: (line: l, left: l.creditCents),
  };

  void _expenses() {
    var toComplete = 0;
    DateTime? firstIncomplete;
    final mine =
        s.expenses
            .where((e) => e.companyId == s.company.id && !e.isCancelled)
            .toList()
          ..sort((a, b) {
            final d = a.effectiveDate.compareTo(b.effectiveDate);
            return d != 0 ? d : a.id.compareTo(b.id);
          });
    for (final e in mine) {
      // Tout s'est passé avant la reprise : c'est dans les soldes.
      if (e.effectiveDate.isBefore(start)) continue;
      if (e.state == ExpenseState.aCompleter) {
        toComplete++;
        firstIncomplete ??= e.effectiveDate;
        continue;
      }
      try {
        _expense(e);
      } on _Blocked catch (b) {
        final attach = b.kind == IssueKind.rattacher;
        _issue(
          attach && e.openingLineId.isEmpty
              ? 'anterieure:${e.id}'
              : 'depense:${e.id}',
          '${e.title} · ${Money.format(e.totalCents)} · '
          '${Dates.day(e.effectiveDate)}',
          b.message,
          kind: b.kind,
          route: '/depenses/${e.id}',
          sourceId: e.id,
          date: e.effectiveDate,
        );
      }
    }
    if (toComplete > 0) {
      _issue(
        'a-completer',
        '$toComplete dépense${toComplete > 1 ? 's' : ''} à compléter',
        "Une dépense incomplète n'entre pas en comptabilité.",
        route: '/depenses?onglet=completer',
        date: firstIncomplete,
      );
    }
    if (!book.openingDone) return;
    for (final d in _debts.values) {
      if (d.left <= 0) continue;
      _issue(
        'dette:${d.line.id}',
        '${d.line.label.isEmpty ? Accounts.label(d.line.account) : d.line.label}'
            ' · reste ${Money.format(d.left)}',
        "Dette de l'an passé. Rattachez-y les paiements de cette année : ils "
            'ne seront pas déduits une seconde fois.',
        kind: IssueKind.solder,
        sourceId: d.line.id,
        blocking: false,
      );
    }
  }

  void _expense(Expense e) {
    final paid = e.paymentDate;
    final payment = paid == null || _future(paid) ? null : paid;
    // LMNP : une seule écriture, au paiement.
    if (!sci && payment == null) return;
    final settles = e.openingLineId.isNotEmpty;
    if (e.invoiceDate.isBefore(start) &&
        !settles &&
        !s.accepted.contains('anterieure:${e.id}')) {
      throw const _Blocked(
        "Facture d'avant la reprise. A-t-elle déjà été déduite l'an passé "
        '(dette dans les soldes de départ), ou compte-t-elle cette année ?',
        kind: IssueKind.rattacher,
      );
    }
    final label = [
      e.title,
      if (e.label.isNotEmpty && e.label != e.title) e.label,
    ].join(' · ');
    if (settles) {
      if (payment != null) _settle(e, payment, label);
      return;
    }
    final lines = _expenseLines(e);
    if (!sci) {
      final counter = _payer(e);
      // Payé et supporté par le même compte (dépense personnelle).
      if (lines.every((l) => l.account == counter.account)) return;
      _add(
        _entry(
          origin: EntryOrigin.depense,
          originId: e.id,
          journal: JournalCode.ha,
          date: payment!,
          piece: e.invoiceNumber,
          label: label,
          lines: [...lines, ..._credit(counter, e.totalCents, lines)],
        ),
      );
      return;
    }
    final booked = e.invoiceDate.isBefore(start) ? start : e.invoiceDate;
    if (_future(booked)) return;
    // SCI : la facture, puis son paiement.
    final due = <String, int>{};
    for (final l in lines) {
      final account = l.account.startsWith('2')
          ? Accounts.assetSuppliers
          : Accounts.suppliers;
      due[account] = (due[account] ?? 0) + l.balanceCents;
    }
    List<EntryLine> supplier(int sign) => [
      for (final d in due.entries)
        EntryLine.signed(
          d.key,
          sign * d.value,
          auxId: normalizeText(e.supplier),
          auxLabel: e.supplier,
          letter: e.id,
        ),
    ];
    _add(
      _entry(
        origin: EntryOrigin.depense,
        originId: e.id,
        journal: JournalCode.ha,
        date: booked,
        piece: e.invoiceNumber,
        label: label,
        lines: [...lines, ...supplier(-1)],
      ),
    );
    if (payment == null) return;
    _add(
      _entry(
        origin: EntryOrigin.depensePaiement,
        originId: e.id,
        journal: JournalCode.bq,
        date: payment.isBefore(booked) ? booked : payment,
        piece: e.invoiceNumber,
        label: 'Paiement $label',
        lines: [...supplier(1), ..._credit(_payer(e), e.totalCents, const [])],
      ),
    );
  }

  /// Paiement d'une dette de départ : solde le compte, sans nouvelle charge.
  /// Ce qui dépasse la dette reste une dépense de l'année.
  void _settle(Expense e, DateTime payment, String label) {
    final debt = _debts[e.openingLineId];
    if (debt == null) {
      throw const _Blocked(
        "La dette de départ qu'elle soldait n'existe plus : rattachez-la de "
        'nouveau.',
        kind: IssueKind.rattacher,
      );
    }
    final part = e.totalCents < debt.left ? e.totalCents : debt.left;
    final rest = e.totalCents - part;
    if (part < 0 || (rest > 0 && e.lines.length != 1)) {
      throw const _Blocked(
        'Le paiement dépasse la dette de départ : saisissez le surplus dans '
        'une dépense à part.',
      );
    }
    _debts[e.openingLineId] = (line: debt.line, left: debt.left - part);
    final lines = [
      EntryLine.signed(
        debt.line.account,
        part,
        auxId: debt.line.id,
        auxLabel: debt.line.label,
        buildingId: debt.line.buildingId,
        letter: debt.line.id,
      ),
      if (rest > 0) ..._expenseLines(e, onlyCents: rest),
    ];
    _add(
      _entry(
        origin: EntryOrigin.depense,
        originId: e.id,
        journal: JournalCode.bq,
        date: payment,
        piece: e.invoiceNumber,
        label: '$label (dette de départ)',
        lines: [...lines, ..._credit(_payer(e), e.totalCents, lines)],
      ),
    );
  }

  List<EntryLine> _expenseLines(Expense e, {int? onlyCents}) => [
    for (final l in e.lines)
      () {
        final c = l.category!;
        if (c == ExpenseCategory.amende) {
          throw const _Blocked(
            'Compte des amendes et pénalités à faire valider par un '
            'comptable.',
          );
        }
        if (!sci && c == ExpenseCategory.crl) {
          throw const _Blocked(
            'La contribution sur les revenus locatifs ne concerne que les '
            'sociétés.',
          );
        }
        if (sci && c == ExpenseCategory.personnelle && e.payerName.isEmpty) {
          throw const _Blocked(
            "Dépense personnelle : indiquez l'associé concerné (« Compte "
            'de »).',
          );
        }
        if (c.acquisition && c.nature == ExpenseNature.charge) {
          if (book.acquisitionFees == null) {
            throw const _Blocked(
              "Choisissez d'abord, dans les réglages, si les frais d'achat "
              'passent en charges ou dans le coût du bien.',
            );
          }
        }
        if (l.buildingId != null && !_buildingIds.contains(l.buildingId)) {
          throw const _Blocked(
            'Une ligne concerne un bien qui appartient à une autre entité, ou '
            'un projet pas encore acheté.',
          );
        }
        final account =
            _capitalAccount(l) ?? (sci ? c.accountSci ?? c.account : c.account);
        final personal = account == Accounts.partners;
        return EntryLine.signed(
          account,
          onlyCents ?? l.amountCents,
          auxId: personal ? normalizeText(e.payerName) : '',
          auxLabel: personal ? e.payerName : '',
          buildingId: l.buildingId,
          propertyId: l.propertyId,
        );
      }(),
  ];

  ({String account, String auxId, String auxLabel}) get _treasury =>
      (account: treasuryAccount(s), auxId: '', auxLabel: '');

  /// Compte de celui qui a payé.
  ({String account, String auxId, String auxLabel}) _payer(Expense e) {
    switch (e.payer) {
      case PayerKind.entite:
        return _treasury;
      case PayerKind.especes:
        if (sci) {
          throw const _Blocked(
            "Paiement en espèces : la SCI n'a pas de compte de caisse prévu. "
            "Indiquez l'associé qui a payé.",
          );
        }
        return (account: Accounts.owner, auxId: '', auxLabel: '');
      case PayerKind.personne:
        final person = (
          account: sci ? Accounts.partners : Accounts.otherDebts,
          auxId: normalizeText(e.payerName),
          auxLabel: e.payerName,
        );
        if (sci) return person;
        if (book.ownerName.trim().isEmpty) {
          throw const _Blocked(
            "Indiquez le nom de l'exploitant dans les réglages, pour savoir "
            'si c’est lui qui a payé.',
          );
        }
        return similarSupplier(e.payerName, book.ownerName)
            ? (account: Accounts.owner, auxId: '', auxLabel: '')
            : person;
      case null:
        throw const _Blocked('Moyen de paiement manquant.');
    }
  }

  /// Contrepartie répartie par bien, pour suivre la trésorerie de chacun.
  List<EntryLine> _credit(
    ({String account, String auxId, String auxLabel}) to,
    int cents,
    List<EntryLine> lines,
  ) {
    final places = <(String?, String?), int>{};
    for (final l in lines) {
      final k = (l.buildingId, l.propertyId);
      places[k] = (places[k] ?? 0) + l.balanceCents;
    }
    if (places.isEmpty) places[(null, null)] = cents;
    return [
      for (final p in places.entries)
        EntryLine.signed(
          to.account,
          -p.value,
          auxId: to.auxId,
          auxLabel: to.auxLabel,
          buildingId: p.key.$1,
          propertyId: p.key.$2,
        ),
    ];
  }

  // ---- Loyers et dépôts ----------------------------------------------------

  final _depositsInRent = <String>{};

  void _rents() {
    final unfurnished = <String>{};
    var receivable = book.opening
        .where((l) => l.account == Accounts.tenants)
        .fold(0, (t, l) => t + l.debitCents - l.creditCents);
    final mine =
        s.payments.where((p) => _leases.containsKey(p.leaseId)).toList()
          ..sort((a, b) => a.paymentDate.compareTo(b.paymentDate));
    for (final p in mine) {
      if (p.paymentDate.isBefore(start) || _future(p.paymentDate)) continue;
      final lease = _leases[p.leaseId]!;
      final lot = _lots[lease.propertyId]!;
      final title = '${lot.name} · ${p.periodLabel}';
      if (!sci && !lot.furnished) {
        if (unfurnished.add(lot.id)) {
          _issue(
            'nu:${lot.id}',
            '${lot.name} : location vide',
            "Le LMNP ne concerne que les logements meublés. S'il l'est, "
                'cochez « meublé » sur la fiche du lot.',
            route: '/lots/${lot.id}',
          );
        }
        continue;
      }
      final late_ = DateTime(p.year, p.month + 1, 0).isBefore(start);
      if (late_ && sci) {
        // Le produit est de l'an passé : l'encaissement solde la créance.
        if (p.paidCents > receivable) {
          _issue(
            'loyer:${p.id}',
            title,
            'Loyer d’avant la reprise. Corrigez sa date si elle est fausse, ou '
                'ajoutez-le aux créances des soldes de départ (411000).',
            route: '/comptabilite/${s.company.id}/ouverture',
          );
          continue;
        }
        receivable -= p.paidCents;
      } else if (late_ && !s.accepted.contains('loyer-anterieur:${p.id}')) {
        _issue(
          'loyer-anterieur:${p.id}',
          title,
          'Loyer d’avant la reprise, noté payé le '
              '${Dates.day(p.paymentDate)}. Corrigez la date si elle est '
              "fausse, ou confirmez qu'il compte cette année (il n'était pas "
              'dans la comptabilité précédente).',
          kind: IssueKind.confirmer,
          route: '/location?onglet=loyers',
          sourceId: p.id,
          date: p.paymentDate,
        );
        continue;
      }
      var paid = p.paidCents;
      var deposit = 0;
      if (paid > p.dueCents) {
        // Le premier virement comprend souvent le dépôt de garantie.
        if (paid - p.dueCents == lease.depositCents &&
            lease.depositReceivedOn == null) {
          deposit = lease.depositCents;
          paid = p.dueCents;
          _depositsInRent.add(lease.id);
        } else {
          _issue(
            'loyer:${p.id}',
            title,
            '${Money.format(p.paidCents)} reçus pour '
                '${Money.format(p.dueCents)} dus. Corrigez le montant du mois, '
                "et notez la date d'encaissement du dépôt sur le bail s'il est "
                'compris.',
            route: '/location?onglet=loyers',
            date: p.paymentDate,
          );
          continue;
        }
      }
      if (paid <= 0 && deposit == 0) continue;
      final split = p.dueCents == 0
          ? [paid, 0]
          : allocate(paid, [p.rentCents, p.chargesCents]);
      if (sci) {
        final k = (
          fiscalYearOf(p.paymentDate, s.company.fiscalYearEndMonth),
          lot.buildingId,
        );
        _rentReceived[k] = (_rentReceived[k] ?? 0) + split.first;
      }
      EntryLine line(String account, int cents, {String letter = ''}) =>
          EntryLine.signed(
            account,
            cents,
            buildingId: lot.buildingId,
            propertyId: lot.id,
            auxId: account == Accounts.tenants || account == Accounts.deposits
                ? lease.id
                : '',
            auxLabel:
                account == Accounts.tenants || account == Accounts.deposits
                ? lot.name
                : '',
            letter: letter,
          );
      final month = '${lease.id}:${p.year}-${p.month}';
      _add(
        _entry(
          origin: EntryOrigin.loyer,
          originId: p.id,
          journal: sci ? JournalCode.bq : JournalCode.lo,
          date: p.paymentDate,
          piece: p.receiptNumber,
          label: 'Loyer $title',
          lines: [
            line(_treasury.account, paid + deposit),
            if (sci)
              line(Accounts.tenants, -paid, letter: month)
            else ...[
              line(Accounts.rent, -split[0]),
              line(Accounts.rentCharges, -split[1]),
            ],
            line(Accounts.deposits, -deposit),
          ],
        ),
      );
    }
    if (sci) _calls();
  }

  /// SCI : le loyer est dû dès l'échéance, payé ou non.
  void _calls() {
    final paid = {
      for (final p in s.payments) '${p.leaseId}:${p.year}-${p.month}': p,
    };
    for (final l in _leases.values) {
      final lot = _lots[l.propertyId]!;
      var month = DateTime(start.year, start.month);
      if (l.startDate.isAfter(month)) {
        month = DateTime(l.startDate.year, l.startDate.month);
      }
      for (
        ;
        !month.isAfter(s.today) && l.coversMonth(month.year, month.month);
        month = DateTime(month.year, month.month + 1)
      ) {
        final last = Dates.lastDayOfMonth(month.year, month.month).day;
        var due = DateTime(month.year, month.month, l.dueDay.clamp(1, last));
        final from = l.periodStart(month.year, month.month);
        if (due.isBefore(from)) due = from;
        if (due.isBefore(start)) due = start;
        if (_future(due)) break;
        final id = '${l.id}:${month.year}-${month.month}';
        final p = paid[id];
        final rent = p?.rentCents ?? l.rentForMonth(month.year, month.month);
        final charges =
            p?.chargesCents ?? l.chargesForMonth(month.year, month.month);
        EntryLine line(String account, int cents) => EntryLine.signed(
          account,
          cents,
          buildingId: lot.buildingId,
          propertyId: lot.id,
          auxId: account == Accounts.tenants ? l.id : '',
          auxLabel: account == Accounts.tenants ? lot.name : '',
          letter: account == Accounts.tenants ? id : '',
        );
        _add(
          _entry(
            origin: EntryOrigin.appelLoyer,
            originId: id,
            journal: JournalCode.lo,
            date: due,
            label:
                'Loyer dû ${lot.name} · '
                '${Dates.monthYear(month.year, month.month)}',
            lines: [
              line(Accounts.tenants, rent + charges),
              line(Accounts.rent, -rent),
              line(Accounts.rentCharges, -charges),
            ],
          ),
        );
      }
    }
  }

  void _deposits() {
    var before = 0;
    final names = <String>[];
    Lease? only;
    for (final l in _leases.values) {
      if (l.depositCents <= 0 || _depositsInRent.contains(l.id)) continue;
      final lot = _lots[l.propertyId]!;
      final on = l.depositReceivedOn;
      if (on == null) {
        if (l.endDate != null && l.endDate!.isBefore(start)) continue;
        if (_future(l.startDate)) continue;
        _issue(
          'depot:${l.id}',
          'Dépôt de garantie · ${lot.name}',
          "${Money.format(l.depositCents)} : indiquez sur le bail la date "
              "d'encaissement.",
          route: '/lots/${lot.id}',
          blocking: false,
        );
        continue;
      }
      if (_future(on)) continue;
      if (on.isBefore(start)) {
        if (l.endDate != null && l.endDate!.isBefore(start)) continue;
        before += l.depositCents;
        names.add(lot.name);
        only = l;
        continue;
      }
      _add(_depositEntry(l, on, EntryOrigin.depot));
    }
    // Reçus avant la reprise : ils doivent être dans les soldes de départ.
    if (!book.openingDone) return;
    final opened = book.opening
        .where((l) => l.account == Accounts.deposits)
        .fold(0, (t, l) => t + l.creditCents - l.debitCents);
    final booked = [...s.manual, ...activeEntries(s.validated)]
        .where(
          (e) =>
              e.companyId == s.company.id &&
              e.origin == EntryOrigin.manuelle &&
              e.lines.any((l) => l.account == Accounts.deposits),
        )
        .expand((e) => e.lines)
        .where((l) => l.account == Accounts.deposits)
        .fold(0, (t, l) => t + l.creditCents);
    final gap = before - opened - booked;
    if (gap == 0) return;
    _issue(
      'depots-reprise:$gap',
      'Dépôts de garantie : écart de ${Money.format(gap.abs())}',
      'Baux reçus avant la reprise (${names.join(', ')}) : '
          '${Money.format(before)} ; soldes de départ : '
          '${Money.format(opened)}.',
      kind: names.length == 1 && gap == before
          ? IssueKind.proposer
          : IssueKind.confirmer,
      suggestion: names.length == 1 && gap == before
          ? _depositEntry(only!, start, EntryOrigin.manuelle)
          : null,
      route: '/comptabilite/${s.company.id}/ouverture',
      blocking: false,
    );
  }

  JournalEntry _depositEntry(Lease l, DateTime date, EntryOrigin origin) {
    final lot = _lots[l.propertyId]!;
    return _entry(
      origin: origin,
      originId: l.id,
      journal: sci ? JournalCode.bq : JournalCode.lo,
      date: date,
      label: 'Dépôt de garantie ${lot.name}',
      lines: [
        EntryLine.signed(
          _treasury.account,
          l.depositCents,
          buildingId: lot.buildingId,
          propertyId: lot.id,
        ),
        EntryLine.signed(
          Accounts.deposits,
          -l.depositCents,
          auxId: l.id,
          auxLabel: lot.name,
          buildingId: lot.buildingId,
          propertyId: lot.id,
        ),
      ],
    );
  }

  // ---- Emprunts ------------------------------------------------------------

  void _loans() {
    final insured = {
      for (final e in s.expenses)
        if (e.companyId == s.company.id && !e.isCancelled)
          for (final l in e.lines)
            if (l.category == ExpenseCategory.assuranceEmprunteur)
              (e.effectiveDate.year, e.effectiveDate.month, l.buildingId),
    };
    for (final loan in s.loans.where((l) => belongs(l, s))) {
      final ops =
          s.operations
              .where(
                (o) =>
                    o.loanId == loan.id &&
                    !o.date.isBefore(start) &&
                    !_future(o.date),
              )
              .toList()
            ..sort((a, b) => a.date.compareTo(b.date));
      final waiting = loan.expected
          .map((r) => r.date)
          .where((d) => !d.isBefore(start) && !_future(d))
          .where(
            (d) => !ops.any(
              (o) =>
                  !o.isDrawdown &&
                  o.date.year == d.year &&
                  o.date.month == d.month,
            ),
          )
          .toList();
      if (waiting.isNotEmpty) {
        _issue(
          'echeances:${loan.id}',
          '${loan.label} : ${waiting.length} '
              'échéance${waiting.length > 1 ? 's' : ''} à '
              'confirmer',
          'Seules les échéances réellement prélevées sont comptabilisées.',
          route: '/emprunts/${loan.id}',
          date: waiting.first,
        );
      }
      final opened = book.opening.any(
        (l) => l.account == Accounts.loan && l.loanId == loan.id,
      );
      if (book.openingDone && !opened && !ops.any((o) => o.isDrawdown)) {
        _issue(
          'capital:${loan.id}',
          '${loan.label} : capital de départ inconnu',
          'Reliez ce prêt à son solde de départ (compte 164000), ou '
              'enregistrez le déblocage des fonds.',
          route: loan.startDate.isBefore(start)
              ? '/comptabilite/${s.company.id}/ouverture'
              : '/emprunts/${loan.id}',
        );
      }
      for (final o in ops) {
        EntryLine line(String account, int cents) => EntryLine.signed(
          account,
          cents,
          auxId: account == _treasury.account ? '' : loan.id,
          auxLabel: account == _treasury.account ? '' : loan.label,
          buildingId: loan.buildingId,
        );
        if (!o.isDrawdown &&
            o.insuranceCents > 0 &&
            (insured.contains((o.date.year, o.date.month, loan.buildingId)) ||
                insured.contains((o.date.year, o.date.month, null)))) {
          _issue(
            'assurance:${o.id}',
            '${loan.label} · ${Dates.monthYear(o.date.year, o.date.month)}',
            "Assurance emprunteur peut-être comptée deux fois : dans "
                "l'échéance et dans une dépense du même mois.",
            kind: IssueKind.confirmer,
            route: '/emprunts/${loan.id}',
            blocking: false,
          );
        }
        _add(
          _entry(
            origin: EntryOrigin.emprunt,
            originId: o.id,
            journal: JournalCode.em,
            date: o.date,
            label: '${o.kind.label} ${loan.label}',
            lines: o.isDrawdown
                ? [
                    line(_treasury.account, o.principalCents),
                    line(Accounts.loan, -o.principalCents),
                  ]
                : [
                    line(Accounts.loan, o.principalCents - o.capitalizedCents),
                    line(
                      Accounts.interest,
                      o.interestCents + o.capitalizedCents,
                    ),
                    line(Accounts.insuranceLoan, o.insuranceCents),
                    line(Accounts.bankFees, o.feesCents),
                    line(_treasury.account, -o.paidCents),
                  ],
          ),
        );
      }
    }
  }
}

/// Le prêt est-il à cette entité ? Sans société : celle de l'immeuble, sinon
/// le nom propre.
bool belongs(Loan l, LedgerSources s) {
  final owner =
      l.companyId ??
      s.buildings.where((b) => b.id == l.buildingId).firstOrNull?.companyId ??
      Company.personalId;
  final project = s.buildings.any((b) => b.id == l.buildingId && b.isProject);
  return owner == s.company.id && !project;
}
