import 'dart:typed_data';

import 'package:flutter/material.dart' hide Simulation;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/platform/file_io.dart';
import '../../core/ui/ui.dart';
import '../acquisition/acquisition_providers.dart';
import '../acquisition/models/acquisition.dart';
import '../annuaire/annuaire_providers.dart';
import '../charges/charges_providers.dart';
import '../charges/models/charge.dart';
import '../financement/financement_providers.dart';
import '../financement/models/loan.dart';
import '../location/location_providers.dart';
import '../location/models/lease.dart';
import '../location/models/rent_payment.dart';
import '../patrimoine/models/building.dart';
import '../patrimoine/models/property.dart';
import '../patrimoine/patrimoine_providers.dart';
import '../prospection/models/opportunity.dart';
import '../prospection/models/simulation.dart';
import '../prospection/prospection_providers.dart';
import '../societes/models/company.dart';
import '../societes/societes_providers.dart';
import '../travaux/models/work_expense.dart';
import '../travaux/models/work_project.dart';
import '../travaux/models/work_task.dart';
import '../travaux/travaux_providers.dart';
import 'report_data.dart';
import 'report_model.dart';
import 'report_pdf.dart';
import 'report_text.dart';

/// Toutes les données d'un dossier de présentation, une fois chargées.
class ReportSources {
  const ReportSources({
    required this.buildings,
    required this.companies,
    required this.properties,
    required this.leases,
    required this.payments,
    required this.loans,
    required this.works,
    required this.tasks,
    required this.expenses,
    required this.charges,
    required this.acquisitions,
    required this.opportunities,
    required this.simulations,
    required this.contactNames,
  });

  final List<Building> buildings;
  final List<Company> companies;
  final List<Property> properties;
  final List<Lease> leases;
  final List<RentPayment> payments;
  final List<Loan> loans;
  final List<WorkProject> works;
  final List<WorkTask> tasks;
  final List<WorkExpense> expenses;
  final List<Charge> charges;
  final List<Acquisition> acquisitions;
  final List<Opportunity> opportunities;
  final List<Simulation> simulations;
  final Map<String, String> contactNames;

  BuildingReportData building(Building b, DateTime today) =>
      BuildingReportData.select(
        building: b,
        today: today,
        companies: companies,
        properties: properties,
        leases: leases,
        payments: payments,
        loans: loans,
        works: works,
        tasks: tasks,
        expenses: expenses,
        charges: charges,
        acquisitions: acquisitions,
        opportunities: opportunities,
        simulations: simulations,
        contactNames: contactNames,
      );

  /// Société : ses immeubles au patrimoine, ses projets en cours, ses emprunts
  /// sans immeuble (nom propre : aussi ceux sans société).
  CompanyReportData company(Company c, DateTime today) {
    final owned = buildings.where((b) => b.companyId == c.id).toList();
    bool abandoned(Building b) => opportunities.any(
      (o) => o.buildingId == b.id && o.status == OpportunityStatus.abandonne,
    );
    return CompanyReportData(
      company: c,
      today: today,
      buildings: [
        for (final b in owned.where((b) => !b.isProject)) building(b, today),
      ],
      projects: [
        for (final b in owned.where((b) => b.isProject && !abandoned(b)))
          building(b, today),
      ],
      otherLoans: loans
          .where(
            (l) =>
                l.buildingId == null &&
                (l.companyId == c.id || (l.companyId == null && c.isPersonal)),
          )
          .toList(),
    );
  }
}

/// Sources du dossier (null tant que tout n'est pas chargé). Regardé par le
/// bouton d'export pour que les données soient prêtes au moment du clic.
final reportSourcesProvider = Provider<ReportSources?>((ref) {
  final buildings = ref.watch(buildingsProvider).value;
  final companies = ref.watch(companiesProvider).value;
  final properties = ref.watch(propertiesProvider).value;
  final leases = ref.watch(leasesProvider).value;
  final payments = ref.watch(paymentsProvider).value;
  final loans = ref.watch(loansProvider).value;
  final works = ref.watch(workProjectsProvider).value;
  final tasks = ref.watch(workTasksProvider).value;
  final expenses = ref.watch(workExpensesProvider).value;
  final charges = ref.watch(chargesProvider).value;
  final acquisitions = ref.watch(acquisitionsProvider).value;
  final opportunities = ref.watch(opportunitiesProvider).value;
  final simulations = ref.watch(simulationsProvider).value;
  final contacts = ref.watch(contactsProvider).value;
  if (buildings == null ||
      companies == null ||
      properties == null ||
      leases == null ||
      payments == null ||
      loans == null ||
      works == null ||
      tasks == null ||
      expenses == null ||
      charges == null ||
      acquisitions == null ||
      opportunities == null ||
      simulations == null ||
      contacts == null) {
    return null;
  }
  return ReportSources(
    buildings: buildings,
    companies: companies,
    properties: properties,
    leases: leases,
    payments: payments,
    loans: loans,
    works: works,
    tasks: tasks,
    expenses: expenses,
    charges: charges,
    acquisitions: acquisitions,
    opportunities: opportunities,
    simulations: simulations,
    contactNames: {
      for (final c in contacts)
        if (c.displayName.isNotEmpty) c.id: c.displayName,
    },
  );
});

/// Bouton « Exporter en PDF » d'une société, d'un immeuble au patrimoine ou
/// d'un projet (dossier de financement). Le PDF s'ouvre dans un nouvel
/// onglet, ouvert pendant le clic (bloqueur de popups).
class ReportExportButton extends ConsumerWidget {
  const ReportExportButton.company(String this.companyId, {super.key})
    : buildingId = null;
  const ReportExportButton.building(String this.buildingId, {super.key})
    : companyId = null;

  final String? companyId;
  final String? buildingId;

  /// Dossier à jour à l'instant du clic (null si introuvable).
  Report? _report(ReportSources s) {
    final today = DateTime.now();
    if (companyId != null) {
      final c = s.companies.where((c) => c.id == companyId).firstOrNull;
      return c == null ? null : companyReport(s.company(c, today));
    }
    final b = s.buildings.where((b) => b.id == buildingId).firstOrNull;
    if (b == null) return null;
    final data = s.building(b, today);
    return b.isProject ? projectReport(data) : buildingReport(data);
  }

  void _export(BuildContext context, ReportSources s) {
    // Rien de lent avant l'ouverture de l'onglet : rédaction et rendu sont
    // différés.
    final bytes = Future(() {
      final r = _report(s);
      if (r == null) throw StateError('Fiche introuvable');
      return renderReportPdf(r);
    });
    FileIO.openInNewTab(bytes, 'application/pdf');
    bytes.catchError((Object e) {
      if (context.mounted) {
        showMessage(context, 'Export impossible : $e', error: true);
      }
      return Uint8List(0);
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sources = ref.watch(reportSourcesProvider);
    final onPressed = sources == null ? null : () => _export(context, sources);
    const icon = Icon(AppIcons.pdf);
    return context.isWide
        ? TextButton.icon(
            onPressed: onPressed,
            icon: icon,
            label: const Text('Exporter en PDF'),
          )
        : IconButton(
            tooltip: 'Exporter en PDF',
            onPressed: onPressed,
            icon: icon,
          );
  }
}
