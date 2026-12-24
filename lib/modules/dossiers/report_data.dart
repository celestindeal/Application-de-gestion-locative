import '../../domain/finance/cost_basis.dart';
import '../acquisition/models/acquisition.dart';
import '../charges/annual_analysis.dart';
import '../charges/models/charge.dart';
import '../financement/models/loan.dart';
import '../location/models/lease.dart';
import '../location/models/rent_payment.dart';
import '../patrimoine/cost_basis_providers.dart' show purchaseCost, worksCost;
import '../patrimoine/models/building.dart';
import '../patrimoine/models/property.dart';
import '../prospection/models/opportunity.dart';
import '../prospection/models/simulation.dart';
import '../societes/models/company.dart';
import '../travaux/models/work_expense.dart';
import '../travaux/models/work_project.dart';
import '../travaux/models/work_task.dart';

/// Tout ce qui concerne un immeuble (au patrimoine ou en projet), pour son
/// dossier de présentation.
class BuildingReportData {
  const BuildingReportData({
    required this.building,
    required this.today,
    this.company,
    this.lots = const [],
    this.leases = const [],
    this.payments = const [],
    this.loans = const [],
    this.works = const [],
    this.tasks = const [],
    this.expenses = const [],
    this.charges = const [],
    this.acquisition,
    this.opportunity,
    this.simulations = const [],
    this.contactNames = const {},
  });

  /// Extrait d'ensembles complets ce qui concerne [building].
  factory BuildingReportData.select({
    required Building building,
    required DateTime today,
    List<Company> companies = const [],
    List<Property> properties = const [],
    List<Lease> leases = const [],
    List<RentPayment> payments = const [],
    List<Loan> loans = const [],
    List<WorkProject> works = const [],
    List<WorkTask> tasks = const [],
    List<WorkExpense> expenses = const [],
    List<Charge> charges = const [],
    List<Acquisition> acquisitions = const [],
    List<Opportunity> opportunities = const [],
    List<Simulation> simulations = const [],
    Map<String, String> contactNames = const {},
  }) {
    final id = building.id;
    final lots = properties.where((p) => p.buildingId == id).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final lotIds = lots.map((l) => l.id).toSet();
    final projects = works.where((w) => w.buildingId == id).toList()
      ..sort(
        (a, b) =>
            (a.startDate ?? a.createdAt).compareTo(b.startDate ?? b.createdAt),
      );
    final projectIds = projects.map((p) => p.id).toSet();
    final opportunity = opportunities
        .where((o) => o.buildingId == id)
        .firstOrNull;
    return BuildingReportData(
      building: building,
      today: today,
      company: companies.where((c) => c.id == building.companyId).firstOrNull,
      lots: lots,
      leases: leases.where((l) => lotIds.contains(l.propertyId)).toList(),
      payments: payments.where((p) => lotIds.contains(p.propertyId)).toList(),
      loans: loans.where((l) => l.buildingId == id).toList()
        ..sort((a, b) => a.startDate.compareTo(b.startDate)),
      works: projects,
      tasks: tasks.where((t) => projectIds.contains(t.projectId)).toList(),
      expenses: expenses
          .where((e) => projectIds.contains(e.projectId))
          .toList(),
      charges: charges.where((c) => c.buildingId == id).toList(),
      acquisition: acquisitions.where((a) => a.buildingId == id).firstOrNull,
      opportunity: opportunity,
      // Le premier est le scénario principal : celui retenu, sinon l'ordre
      // reçu.
      simulations: mainFirst(
        simulations.where((s) => s.buildingId == id).toList(),
        opportunity?.mainSimulationId,
      ),
      contactNames: contactNames,
    );
  }

  final Building building;

  /// Date d'édition : sert aux baux en cours, au capital restant dû…
  final DateTime today;
  final Company? company;
  final List<Property> lots;
  final List<Lease> leases;
  final List<RentPayment> payments;
  final List<Loan> loans;
  final List<WorkProject> works;
  final List<WorkTask> tasks;
  final List<WorkExpense> expenses;
  final List<Charge> charges;
  final Acquisition? acquisition;
  final Opportunity? opportunity;

  /// Simulations rattachées ; la première est le scénario principal.
  final List<Simulation> simulations;

  /// Noms des artisans et intervenants (annuaire), par identifiant.
  final Map<String, String> contactNames;

  Simulation? get mainSimulation => simulations.firstOrNull;

  List<WorkTask> tasksOf(WorkProject p) =>
      tasks.where((t) => t.projectId == p.id).toList();

  List<WorkExpense> expensesOf(WorkProject p) =>
      expenses.where((e) => e.projectId == p.id).toList()
        ..sort((a, b) => a.date.compareTo(b.date));

  /// Budget d'un chantier : prévu (budget du chantier, sinon chiffrage des
  /// tâches, imprévus compris), engagé, payé.
  WorkBudget budgetOf(WorkProject p) => WorkBudget(
    plannedCents: p.plannedCents(tasksOf(p)),
    expenses: expensesOf(p),
  );

  String lotName(String? id) => id == null
      ? 'Tout l’immeuble'
      : lots.where((l) => l.id == id).firstOrNull?.name ?? '—';
}

/// Société et ses immeubles, pour son dossier de présentation.
class CompanyReportData {
  const CompanyReportData({
    required this.company,
    required this.today,
    this.buildings = const [],
    this.projects = const [],
    this.otherLoans = const [],
  });

  final Company company;
  final DateTime today;

  /// Immeubles au patrimoine.
  final List<BuildingReportData> buildings;

  /// Projets d'achat en cours pour la société.
  final List<BuildingReportData> projects;

  /// Emprunts de la société rattachés à aucun immeuble.
  final List<Loan> otherLoans;
}

/// Chiffres d'un immeuble à la date d'édition : état locatif, coût de
/// revient, dette, exploitation réelle et rendements.
class BuildingFigures {
  BuildingFigures(BuildingReportData d) : today = d.today {
    final active = d.leases.where((l) => l.isActiveOn(today)).toList();
    activeLeases = {for (final l in active) l.propertyId: l};
    lotCount = d.lots.length;
    occupied = activeLeases.length;
    monthlyRentCents = active.fold(0, (s, l) => s + l.rentCents);
    monthlyTotalCents = active.fold(0, (s, l) => s + l.totalCents);
    final surfaces = d.lots.map((l) => l.surface).whereType<double>();
    surface = surfaces.isEmpty
        ? null
        : surfaces.fold<double>(0, (a, s) => a + s);

    purchase = purchaseCost(
      building: d.building,
      lots: d.lots,
      acquisition: d.acquisition,
      loans: d.loans,
    );
    cost = purchase + worksCost(d.works, d.expenses);

    principalCents = d.loans.fold(0, (s, l) => s + l.principalCents);
    remainingCents = d.loans.fold(0, (s, l) => s + l.remainingAt(today));
    var service = 0;
    for (final l in d.loans) {
      final made = l.paymentsMadeAt(today);
      for (final r in l.math.schedule().skip(made).take(12)) {
        service += r.totalCents;
      }
    }
    debtService12mCents = service;

    AnnualAnalysis analysis(int year) => AnnualAnalysis.compute(
      year: year,
      payments: d.payments,
      leases: d.leases,
      charges: d.charges,
      loans: d.loans,
      cost: cost,
    );
    lastYear = analysis(today.year - 1);
    currentYear = analysis(today.year);
  }

  final DateTime today;

  /// Bail en cours aujourd'hui, par lot.
  late final Map<String, Lease> activeLeases;
  late final int lotCount;
  late final int occupied;

  /// Loyers hors charges des baux en cours, par mois.
  late final int monthlyRentCents;

  /// Loyers charges comprises (provisions incluses), par mois.
  late final int monthlyTotalCents;

  /// Surface totale des lots dont la surface est connue.
  late final double? surface;

  /// Achat, frais et frais bancaires.
  late final CostBasis purchase;

  /// Coût de revient : achat, frais, travaux facturés, frais bancaires.
  late final CostBasis cost;
  late final int principalCents;

  /// Capital restant dû à la date d'édition.
  late final int remainingCents;

  /// Échéances (assurance comprise) des douze prochains mois.
  late final int debtService12mCents;

  /// Dernière année complète et année en cours (réel).
  late final AnnualAnalysis lastYear;
  late final AnnualAnalysis currentYear;

  int get annualRentCents => monthlyRentCents * 12;
  int get annualTotalCents => monthlyTotalCents * 12;

  double get occupancy => lotCount == 0 ? 0 : occupied / lotCount;

  /// Charges d'exploitation annuelles de référence : celles de la dernière
  /// année complète, sinon celles de l'année en cours.
  int get operatingChargesCents => lastYear.operatingChargesCents > 0
      ? lastYear.operatingChargesCents
      : currentYear.operatingChargesCents;

  /// Rendement brut : loyers hors charges des baux en cours / coût de revient.
  double? get grossYield => cost.grossYield(monthlyRentCents);

  /// Rendement net estimé : (loyers charges comprises − charges
  /// d'exploitation) / coût de revient.
  double? get netYield => cost.totalCents <= 0 || monthlyTotalCents <= 0
      ? null
      : (annualTotalCents - operatingChargesCents) / cost.totalCents;

  /// Cash-flow annuel estimé avant impôt : loyers des baux en cours −
  /// charges d'exploitation − échéances des douze prochains mois.
  int get annualCashflowCents =>
      annualTotalCents - operatingChargesCents - debtService12mCents;

  /// Capital restant dû / coût de revient.
  double? get debtRatio =>
      cost.totalCents <= 0 ? null : remainingCents / cost.totalCents;
}

/// Somme des bilans annuels de plusieurs immeubles (même année).
AnnualAnalysis sumAnalyses(int year, Iterable<AnnualAnalysis> list) {
  final charges = <ChargeCategory, int>{};
  var rents = 0, expected = 0, interest = 0, principal = 0, insurance = 0;
  var cost = CostBasis.zero;
  for (final a in list) {
    rents += a.rentsCents;
    expected += a.expectedRentsCents;
    interest += a.loanInterestCents;
    principal += a.loanPrincipalCents;
    insurance += a.loanInsuranceCents;
    cost = cost + a.cost;
    for (final e in a.charges.entries) {
      charges[e.key] = (charges[e.key] ?? 0) + e.value;
    }
  }
  return AnnualAnalysis(
    year: year,
    rentsCents: rents,
    expectedRentsCents: expected,
    charges: charges,
    loanInterestCents: interest,
    loanPrincipalCents: principal,
    loanInsuranceCents: insurance,
    cost: cost,
  );
}
