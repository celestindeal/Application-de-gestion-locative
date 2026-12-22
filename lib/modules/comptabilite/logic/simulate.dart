import '../../../domain/compta/accounts.dart';
import '../../../domain/compta/depreciation.dart' show defaultYears;
import '../../../domain/compta/fiscal_rules.dart';
import '../../../domain/compta/lmnp_tax.dart' show stockTotal;
import '../../depenses/models/expense.dart';
import '../../depenses/models/expense_category.dart';
import '../models/fixed_asset.dart';
import '../models/journal_entry.dart';
import 'fiscal_build.dart';
import 'ledger_build.dart';

enum HypothesisKind {
  charge('Dépense déduite tout de suite'),
  travaux('Travaux à amortir'),
  meubles('Meubles à amortir'),
  recette('Recette en plus');

  const HypothesisKind(this.label);
  final String label;

  bool get isPurchase => this == travaux || this == meubles;
  String get account => this == meubles ? '218400' : '213500';
  int get years => isPurchase ? defaultYears(account) : 0;
}

/// Une opération imaginée, jamais enregistrée.
class Hypothesis {
  const Hypothesis({required this.kind, required this.cents, this.years = 0});
  final HypothesisKind kind;
  final int cents;

  /// Durée d'amortissement d'un achat.
  final int years;
}

/// Ce que donne une année, avec ou sans les hypothèses.
class TaxOutcome {
  const TaxOutcome({
    required this.taxableCents,
    required this.taxCents,
    required this.newDeficitCents,
    required this.deficitsCents,
    this.deferredCents = 0,
  });
  final int taxableCents;

  /// Null en LMNP tant que la tranche d'imposition n'est pas donnée.
  final int? taxCents;
  final int newDeficitCents;

  /// Reports disponibles pour les années suivantes.
  final int deficitsCents;
  final int deferredCents;
}

/// Jour des opérations imaginées : aujourd'hui, ou le dernier jour de
/// l'exercice s'il est déjà fini.
DateTime simulationDay(LedgerSources s, int year) {
  final end = fiscalYearEnd(year, s.company.fiscalYearEndMonth);
  return s.today.isAfter(end) ? end : s.today;
}

/// Sources auxquelles s'ajoutent les hypothèses. Tout le calcul reste celui de
/// la comptabilité : mêmes règles, mêmes plafonds.
LedgerSources withHypotheses(
  LedgerSources s,
  int year,
  List<Hypothesis> hypotheses,
) {
  final day = simulationDay(s, year);
  final building = s.buildings
      .where((b) => b.companyId == s.company.id && !b.isProject)
      .firstOrNull
      ?.id;
  final expenses = <Expense>[];
  final assets = <FixedAsset>[];
  final manual = <JournalEntry>[];
  for (final (n, h) in hypotheses.indexed) {
    final id = 'simulation-$n';
    if (h.kind == HypothesisKind.recette) {
      manual.add(
        JournalEntry(
          id: id,
          companyId: s.company.id,
          fiscalYear: year,
          journal: JournalCode.od,
          date: day,
          label: h.kind.label,
          origin: EntryOrigin.manuelle,
          originId: id,
          lines: [
            EntryLine.signed(treasuryAccount(s), h.cents),
            EntryLine.signed(Accounts.rent, -h.cents, buildingId: building),
          ],
        ),
      );
      continue;
    }
    expenses.add(
      Expense(
        id: id,
        companyId: s.company.id,
        supplier: h.kind.label,
        invoiceDate: day,
        paymentDate: day,
        totalCents: h.cents,
        payer: PayerKind.entite,
        noReceiptReason: 'Simulation',
        state: ExpenseState.validee,
        lines: [
          ExpenseLine(
            category: switch (h.kind) {
              HypothesisKind.meubles => ExpenseCategory.meubles,
              HypothesisKind.travaux => ExpenseCategory.travauxImmobilises,
              _ => ExpenseCategory.entretien,
            },
            buildingId: building,
            general: building == null,
            amountCents: h.cents,
          ),
        ],
      ),
    );
    if (h.kind.isPurchase) {
      assets.add(
        FixedAsset(
          id: id,
          companyId: s.company.id,
          buildingId: building ?? '',
          account: h.kind.account,
          label: h.kind.label,
          valueCents: h.cents,
          acquiredOn: day,
          inServiceOn: day,
          years: h.years,
          sources: [AssetSource(expenseId: id, line: 0, amountCents: h.cents)],
        ),
      );
    }
  }
  return s.copyWith(
    forecastUntil: year,
    expenses: [...s.expenses, ...expenses],
    assets: [...s.assets, ...assets],
    manual: [...s.manual, ...manual],
  );
}

/// Résultat fiscal de l'année. [incomeTaxRate] : tranche d'imposition du
/// foyer en centièmes de pour cent (LMNP).
TaxOutcome? simulateYear(LedgerSources s, int year, {int? incomeTaxRate}) {
  final forecast = s.copyWith(forecastUntil: year);
  final build = buildLedger(forecast);
  if (build.sciYears[year] case final sci?) {
    final r = sci.result;
    return TaxOutcome(
      taxableCents: r.baseCents,
      taxCents: r.taxCents,
      newDeficitCents: r.newDeficitCents,
      deficitsCents: stockTotal(r.deficits),
    );
  }
  final r = fiscalYears(forecast, build, year).lastOrNull?.result;
  if (r == null) return null;
  final social = FiscalRules.at(
    FiscalRules.socialRate,
    fiscalYearEnd(year, s.company.fiscalYearEndMonth),
  ).value;
  return TaxOutcome(
    taxableCents: r.taxableCents,
    taxCents: incomeTaxRate == null
        ? null
        : (r.taxableCents * (incomeTaxRate + social) / 10000).round(),
    newDeficitCents: r.newDeficitCents,
    deficitsCents: stockTotal(r.deficits),
    deferredCents: stockTotal(r.deferred),
  );
}
