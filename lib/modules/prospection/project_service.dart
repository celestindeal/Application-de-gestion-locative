import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../depenses/depenses_providers.dart';
import '../depenses/models/expense.dart';
import '../../data/repository.dart';
import '../acquisition/acquisition_providers.dart';
import '../acquisition/models/acquisition.dart';
import '../financement/financement_providers.dart';
import '../financement/models/loan.dart';
import '../patrimoine/models/building.dart';
import '../patrimoine/models/property.dart';
import '../patrimoine/patrimoine_providers.dart';
import '../travaux/models/work_expense.dart';
import '../travaux/models/work_project.dart';
import '../travaux/models/work_task.dart';
import '../taches/models/project_note.dart';
import '../taches/taches_providers.dart';
import '../travaux/travaux_providers.dart';
import 'models/opportunity.dart';
import 'models/purchase_offer.dart';
import 'models/simulation.dart';
import 'models/visit_sheet.dart';
import 'prospection_providers.dart';

// Cycle de vie d'un projet d'achat (voir docs/CYCLE_DE_VIE.md) :
//
//   piste créée ─► immeuble « projet » + lots (hors patrimoine)
//               ─► visites, simulations, travaux envisagés, devis, offre…
//               ─► « Passer en acquis » : société choisie, immeuble au
//                  patrimoine, travaux dans la rubrique Travaux.
//
// L'immeuble d'un projet est un immeuble ordinaire ; seule son étape
// (Prospection ou Acquisition, [Building.isProject]) le tient hors du
// patrimoine. Rien n'est recopié à l'achat : tout est déjà au bon endroit.

/// Étape de l'immeuble correspondant à l'étape de la piste.
BuildingStatus projectStatusFor(OpportunityStatus s) => switch (s) {
  OpportunityStatus.offre ||
  OpportunityStatus.compromis ||
  OpportunityStatus.acquis => BuildingStatus.acquisition,
  _ => BuildingStatus.prospection,
};

const _ns = 'gestion-locative:projet';

/// Identifiants déterministes de la migration : le même résultat sur tous
/// les appareils, donc aucun doublon après synchronisation.
String buildingIdForOpportunity(String opportunityId) =>
    const Uuid().v5(Namespace.url.value, '$_ns:immeuble:$opportunityId');

String lotIdForOpportunity(String opportunityId, int index) =>
    const Uuid().v5(Namespace.url.value, '$_ns:lot:$opportunityId:$index');

String opportunityIdForBuilding(String buildingId) =>
    const Uuid().v5(Namespace.url.value, '$_ns:piste:$buildingId');

/// Nombre maximal de lots créés d'après l'annonce (au-delà : saisie à la
/// main dans l'onglet Lots).
const maxSeededLots = 30;

/// Immeuble d'un nouveau projet, d'après la piste.
Building projectBuilding(Opportunity o, String id) => Building(
  id: id,
  name: o.title,
  companyId: '',
  status: projectStatusFor(o.status),
  address: o.address,
  postalCode: o.postalCode,
  city: o.city,
  notes: o.url.isEmpty ? '' : 'Annonce : ${o.url}',
  createdAt: o.createdAt,
);

/// Lots d'un nouveau projet : autant que l'annonce en indique (un au
/// moins), avec la surface de l'annonce s'il n'y en a qu'un.
List<Property> seedLots(
  Opportunity o,
  String buildingId, {
  required String Function(int index) idFor,
}) {
  final count = (o.lotCount ?? 1).clamp(1, maxSeededLots);
  return [
    for (var k = 1; k <= count; k++)
      Property(
        id: idFor(k),
        name: count == 1 ? o.title : 'Lot $k',
        buildingId: buildingId,
        address: o.address,
        postalCode: o.postalCode,
        city: o.city,
        surface: count == 1 ? o.surface : null,
        energyClass: o.dpe,
        createdAt: o.createdAt,
      ),
  ];
}

/// Une piste a-t-elle besoin d'être complétée (immeuble manquant), ou un
/// immeuble en projet n'a-t-il pas de piste ?
bool needsProjectMigration(
  List<Opportunity> opportunities,
  List<Building> buildings,
) {
  if (opportunities.any((o) => (o.buildingId ?? '').isEmpty)) return true;
  final linked = opportunities.map((o) => o.buildingId).toSet();
  return buildings.any((b) => b.isProject && !linked.contains(b.id));
}

/// Nombre de jours calendaires de [from] à [to] (sans effet du changement
/// d'heure).
int calendarDays(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

DateTime? _shift(DateTime? d, int days) =>
    d == null ? null : DateTime(d.year, d.month, d.day + days);

/// Opérations sur les projets, indépendantes de l'interface (testées dans
/// `test/projet_test.dart`).
class ProjectStore {
  ProjectStore({
    required this.opportunities,
    required this.buildings,
    required this.lots,
    required this.simulations,
    required this.acquisitions,
    required this.workProjects,
    required this.workTasks,
    required this.workExpenses,
    required this.expenses,
    required this.loans,
    required this.notes,
    required this.visitSheets,
  });

  final Repository<Opportunity> opportunities;
  final Repository<Building> buildings;
  final Repository<Property> lots;
  final Repository<Simulation> simulations;
  final Repository<Acquisition> acquisitions;
  final Repository<WorkProject> workProjects;
  final Repository<WorkTask> workTasks;
  final Repository<WorkExpense> workExpenses;
  final Repository<Expense> expenses;
  final Repository<Loan> loans;
  final Repository<ProjectNote> notes;
  final Repository<VisitSheet> visitSheets;

  Future<Opportunity?> opportunityOf(String buildingId) async =>
      (await opportunities.getAll())
          .where((o) => o.buildingId == buildingId)
          .firstOrNull;

  Future<Acquisition?> acquisitionOf(String buildingId) async =>
      (await acquisitions.getAll())
          .where((a) => a.buildingId == buildingId)
          .firstOrNull;

  /// Crée le projet d'une piste : l'immeuble (hors patrimoine) et ses lots,
  /// et y rattache les simulations de la piste. [deterministic] : ids
  /// calculés depuis la piste (migration). Renvoie la piste reliée.
  Future<Opportunity> createProject(
    Opportunity o, {
    bool deterministic = false,
  }) async {
    final id = deterministic
        ? buildingIdForOpportunity(o.id)
        : const Uuid().v4();
    // La piste d'abord : un autre appareil qui recevrait l'immeuble seul
    // le prendrait pour un projet sans piste et en créerait une.
    final linked = o.copyWith(buildingId: id);
    await opportunities.save(linked);
    if (await buildings.getById(id) == null) {
      await buildings.save(projectBuilding(o, id));
      for (final lot in seedLots(
        o,
        id,
        idFor: (k) =>
            deterministic ? lotIdForOpportunity(o.id, k) : const Uuid().v4(),
      )) {
        await lots.save(lot);
      }
    }
    for (final s in await simulations.getAll()) {
      if (s.opportunityId == o.id && s.buildingId == null) {
        await simulations.save(s.copyWith(buildingId: id));
      }
    }
    return linked;
  }

  /// Reporte sur l'immeuble du projet le nom et l'adresse de la piste
  /// (après modification de la piste).
  Future<void> syncBuilding(Opportunity o) async {
    if (o.buildingId == null) return;
    final b = await buildings.getById(o.buildingId!);
    if (b == null || !b.isProject) return;
    final updated = b.copyWith(
      name: o.title,
      address: o.address,
      postalCode: o.postalCode,
      city: o.city,
      status: o.status == OpportunityStatus.acquis
          ? null
          : projectStatusFor(o.status),
    );
    if (updated.toJson().toString() != b.toJson().toString()) {
      await buildings.save(updated);
    }
  }

  /// Change l'étape d'une piste (sauf « Acquis » : voir [acquire]) et met
  /// à jour l'immeuble du projet et le suivi d'achat.
  Future<Opportunity> setStatus(Opportunity o, OpportunityStatus s) async {
    assert(s != OpportunityStatus.acquis, 'Passer par acquire()');
    final updated = o.copyWith(status: s);
    await opportunities.save(updated);
    await syncBuilding(updated);
    final b = o.buildingId == null
        ? null
        : await buildings.getById(o.buildingId!);
    if (b != null && b.isProject && s.index >= OpportunityStatus.offre.index) {
      if (s == OpportunityStatus.abandonne) return updated;
      var a = await ensureAcquisition(b, opportunity: updated);
      // Compromis : le jalon est coché (date modifiable dans l'onglet Achat).
      if (s == OpportunityStatus.compromis &&
          !a.step(AcquisitionStepKind.compromis).done) {
        a = a.withStep(
          a
              .step(AcquisitionStepKind.compromis)
              .copyWith(doneDate: DateTime.now()),
        );
        await acquisitions.save(a);
      }
    }
    return updated;
  }

  /// Met une piste en attente, sans toucher à son étape ; sur une piste déjà
  /// en attente, change seulement le motif.
  Future<Opportunity> hold(Opportunity o, {String reason = ''}) async {
    final current = await opportunities.getById(o.id) ?? o;
    final now = DateTime.now();
    final updated = current.copyWith(
      onHoldSince:
          current.onHoldSince ?? DateTime(now.year, now.month, now.day),
      onHoldReason: reason.trim(),
    );
    await opportunities.save(updated);
    return updated;
  }

  /// Reprend une piste en attente, à l'étape où elle s'était arrêtée.
  Future<Opportunity> resume(Opportunity o) async {
    final current = await opportunities.getById(o.id) ?? o;
    final updated = current.copyWith(clearHold: true);
    await opportunities.save(updated);
    return updated;
  }

  /// Enregistre une offre d'achat rédigée : termes et prix sur la piste ;
  /// si [advance], la piste passe à l'étape « Offre » (si elle n'y est pas
  /// déjà ou plus loin), ce qui ouvre le suivi d'achat.
  Future<Opportunity> recordOffer(
    Opportunity o,
    PurchaseOffer offer, {
    bool advance = true,
  }) async {
    final current = await opportunities.getById(o.id) ?? o;
    var updated = current.copyWith(
      offer: offer,
      offerPriceCents: offer.priceCents,
    );
    await opportunities.save(updated);
    if (advance &&
        current.status.index < OpportunityStatus.offre.index &&
        current.status != OpportunityStatus.abandonne) {
      updated = await setStatus(updated, OpportunityStatus.offre);
    }
    return updated;
  }

  /// Suivi d'achat de l'immeuble, créé si besoin d'après la piste.
  Future<Acquisition> ensureAcquisition(
    Building b, {
    Opportunity? opportunity,
  }) async {
    final existing = await acquisitionOf(b.id);
    if (existing != null) return existing;
    final o = opportunity ?? await opportunityOf(b.id);
    final status = o?.status ?? OpportunityStatus.repere;
    final since = o?.statusChangedAt;
    final a = Acquisition(
      id: const Uuid().v4(),
      buildingId: b.id,
      opportunityId: o?.id,
      priceCents: b.purchasePriceCents ?? o?.offerPriceCents,
      agent: o?.contactName ?? '',
      steps: [
        if (status.index >= OpportunityStatus.offre.index &&
            status != OpportunityStatus.abandonne)
          AcquisitionStep(kind: AcquisitionStepKind.offre, doneDate: since),
        if (status.index >= OpportunityStatus.compromis.index &&
            status != OpportunityStatus.abandonne)
          AcquisitionStep(kind: AcquisitionStepKind.compromis, doneDate: since),
      ],
    );
    await acquisitions.save(a);
    return a;
  }

  /// Après un changement des jalons : la piste suit (offre acceptée ⇒ au
  /// moins « Offre », compromis signé ⇒ au moins « Compromis »).
  Future<void> onStepsChanged(Acquisition a) async {
    final b = await buildings.getById(a.buildingId);
    if (b == null || !b.isProject) return;
    final o = await opportunityOf(b.id);
    if (o == null || o.status == OpportunityStatus.abandonne) return;
    final target = a.step(AcquisitionStepKind.compromis).done
        ? OpportunityStatus.compromis
        : a.step(AcquisitionStepKind.offre).done
        ? OpportunityStatus.offre
        : null;
    if (target != null && o.status.index < target.index) {
      await setStatus(o, target);
    }
  }

  /// Date de début la plus tôt du planning des travaux de l'immeuble.
  Future<DateTime?> earliestWorkStart(String buildingId) async {
    final projects = (await workProjects.getAll())
        .where((p) => p.buildingId == buildingId)
        .toList();
    final ids = projects.map((p) => p.id).toSet();
    final dates = [
      for (final p in projects) ?p.startDate,
      for (final t in await workTasks.getAll())
        if (ids.contains(t.projectId)) ?t.startDate,
    ]..sort();
    return dates.firstOrNull;
  }

  /// Décale tout le planning des travaux de l'immeuble de [days] jours.
  Future<void> shiftWorks(String buildingId, int days) async {
    if (days == 0) return;
    final projects = (await workProjects.getAll())
        .where((p) => p.buildingId == buildingId)
        .toList();
    final ids = projects.map((p) => p.id).toSet();
    for (final p in projects) {
      await workProjects.save(
        p.copyWith(
          startDate: _shift(p.startDate, days),
          endDate: _shift(p.endDate, days),
        ),
      );
    }
    for (final t in await workTasks.getAll()) {
      if (!ids.contains(t.projectId)) continue;
      await workTasks.save(
        t.copyWith(
          startDate: _shift(t.startDate, days),
          endDate: _shift(t.endDate, days),
        ),
      );
    }
  }

  /// « Passer en acquis » : l'immeuble rejoint le patrimoine de
  /// [companyId] à l'étape [next], avec la date d'acte, le prix et les
  /// frais ; le suivi d'achat est clos et la piste passe à « Acquis ».
  /// [worksStart] : nouvelle date de début du planning des travaux
  /// (tout le planning est décalé d'autant).
  Future<Building> acquire({
    required Building building,
    required String companyId,
    required DateTime deedDate,
    required BuildingStatus next,
    int? priceCents,
    int? notaryFeesCents,
    int? agencyFeesCents,
    DateTime? worksStart,
  }) async {
    assert(!next.isProject, 'Étape du patrimoine attendue');
    final fees = (notaryFeesCents ?? 0) + (agencyFeesCents ?? 0);
    final b = building.copyWith(
      companyId: companyId,
      status: next,
      purchaseDate: deedDate,
      purchasePriceCents: priceCents,
      acquisitionCostsCents: fees == 0 ? null : fees,
    );
    await buildings.save(b);

    final o = await opportunityOf(b.id);
    var a = await ensureAcquisition(building, opportunity: o);
    a = a
        .copyWith(
          priceCents: priceCents,
          notaryFeesCents: notaryFeesCents,
          agencyFeesCents: agencyFeesCents,
        )
        .withStep(
          a.step(AcquisitionStepKind.acte).copyWith(doneDate: deedDate),
        );
    await acquisitions.save(a);

    if (o != null) {
      await opportunities.save(o.copyWith(status: OpportunityStatus.acquis));
    }
    if (worksStart != null) {
      final first = await earliestWorkStart(b.id);
      if (first != null) {
        await shiftWorks(b.id, calendarDays(first, worksStart));
      }
    }
    return b;
  }

  /// Supprime un projet et tout ce qui s'y rattache : piste, lots,
  /// simulations, suivi d'achat, travaux envisagés (tâches, devis), emprunts,
  /// notes et grille de visite.
  /// Refusé pour un immeuble du patrimoine.
  Future<void> deleteProject(Building b) async {
    if (!b.isProject) {
      throw StateError('« ${b.name} » est au patrimoine : suppression refusée');
    }
    final opps = (await opportunities.getAll())
        .where((o) => o.buildingId == b.id)
        .toList();
    final oppIds = opps.map((o) => o.id).toSet();
    for (final s in await simulations.getAll()) {
      if (s.buildingId == b.id || oppIds.contains(s.opportunityId)) {
        await simulations.delete(s.id);
      }
    }
    for (final a in await acquisitions.getAll()) {
      if (a.buildingId == b.id) await acquisitions.delete(a.id);
    }
    final projects = (await workProjects.getAll())
        .where((p) => p.buildingId == b.id)
        .map((p) => p.id)
        .toSet();
    for (final t in await workTasks.getAll()) {
      if (projects.contains(t.projectId)) await workTasks.delete(t.id);
    }
    for (final e in await workExpenses.getAll()) {
      if (projects.contains(e.projectId)) await workExpenses.delete(e.id);
    }
    // Les factures restent des dépenses réelles, sans chantier.
    for (final e in await expenses.getAll()) {
      if (projects.contains(e.workProjectId)) {
        await expenses.save(e.copyWith(clearProject: true));
      }
    }
    for (final id in projects) {
      await workProjects.delete(id);
    }
    for (final l in await loans.getAll()) {
      if (l.buildingId == b.id) await loans.delete(l.id);
    }
    for (final n in await notes.getAll()) {
      if (n.buildingId == b.id) await notes.delete(n.id);
    }
    await visitSheets.delete(b.id);
    for (final p in await lots.getAll()) {
      if (p.buildingId == b.id) await lots.delete(p.id);
    }
    // L'immeuble avant la piste : resté seul, même un instant, il passerait
    // pour un projet sans piste et [migrate] en recréerait une.
    await buildings.delete(b.id);
    for (final o in opps) {
      await opportunities.delete(o.id);
    }
  }

  /// Migration (idempotente, mêmes ids sur tous les appareils) :
  /// - chaque piste sans immeuble reçoit son immeuble « projet » et ses lots ;
  /// - chaque immeuble en prospection ou en cours d'achat sans piste (créé
  ///   avant la refonte) reçoit sa piste, pour apparaître dans Prospection.
  /// Renvoie le nombre de pistes créées ou complétées.
  Future<int> migrate() async {
    var changed = 0;
    final opps = await opportunities.getAll();
    final linked = <String>{};
    for (final o in opps) {
      if ((o.buildingId ?? '').isEmpty) {
        final l = await createProject(o, deterministic: true);
        linked.add(l.buildingId!);
        changed++;
      } else {
        linked.add(o.buildingId!);
      }
    }
    for (final b in await buildings.getAll()) {
      if (!b.isProject || linked.contains(b.id)) continue;
      final id = opportunityIdForBuilding(b.id);
      if (await opportunities.getById(id) != null) continue;
      final a = await acquisitionOf(b.id);
      final status = b.status == BuildingStatus.prospection
          ? OpportunityStatus.repere
          : a != null && a.step(AcquisitionStepKind.compromis).done
          ? OpportunityStatus.compromis
          : OpportunityStatus.offre;
      await opportunities.save(
        Opportunity(
          id: id,
          title: b.name,
          status: status,
          address: b.address,
          postalCode: b.postalCode,
          city: b.city,
          offerPriceCents: a?.priceCents ?? b.purchasePriceCents,
          buildingId: b.id,
          createdAt: b.createdAt,
        ),
      );
      changed++;
    }
    return changed;
  }
}

final projectStoreProvider = Provider<ProjectStore>(
  (ref) => ProjectStore(
    opportunities: ref.watch(opportunityRepositoryProvider),
    buildings: ref.watch(buildingRepositoryProvider),
    lots: ref.watch(propertyRepositoryProvider),
    simulations: ref.watch(simulationRepositoryProvider),
    acquisitions: ref.watch(acquisitionRepositoryProvider),
    workProjects: ref.watch(workProjectRepositoryProvider),
    workTasks: ref.watch(workTaskRepositoryProvider),
    workExpenses: ref.watch(workExpenseRepositoryProvider),
    expenses: ref.watch(expenseRepositoryProvider),
    loans: ref.watch(loanRepositoryProvider),
    notes: ref.watch(projectNoteRepositoryProvider),
    visitSheets: ref.watch(visitSheetRepositoryProvider),
  ),
);

/// Piste d'un immeuble (null si l'immeuble ne vient pas d'une piste).
final opportunityOfBuildingProvider = Provider.family<Opportunity?, String>(
  (ref, id) => (ref.watch(opportunitiesProvider).value ?? const <Opportunity>[])
      .where((o) => o.buildingId == id)
      .firstOrNull,
);
