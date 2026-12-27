import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/data/providers.dart';
import 'package:gestion_locative/data/sembast_repository.dart';
import 'package:gestion_locative/modules/depenses/models/expense.dart';
import 'package:gestion_locative/modules/acquisition/models/acquisition.dart';
import 'package:gestion_locative/modules/financement/models/loan.dart';
import 'package:gestion_locative/modules/patrimoine/models/building.dart';
import 'package:gestion_locative/modules/patrimoine/models/property.dart';
import 'package:gestion_locative/modules/prospection/models/opportunity.dart';
import 'package:gestion_locative/modules/taches/models/project_note.dart';
import 'package:gestion_locative/modules/prospection/models/visit_sheet.dart';
import 'package:gestion_locative/modules/prospection/models/simulation.dart';
import 'package:gestion_locative/modules/prospection/project_service.dart';
import 'package:gestion_locative/modules/prospection/prospection_providers.dart';
import 'package:gestion_locative/modules/travaux/models/work_expense.dart';
import 'package:gestion_locative/modules/travaux/models/work_project.dart';
import 'package:gestion_locative/modules/travaux/models/work_task.dart';
import 'package:sembast/sembast_memory.dart';

/// Pistes qui déclenchent [onDelete] juste après chaque suppression.
class _HookedOpportunities extends SembastRepository<Opportunity> {
  _HookedOpportunities(Database db, this.onDelete)
    : super(db, opportunityType.store, Opportunity.fromJson);

  final Future<void> Function() onDelete;

  @override
  Future<void> delete(String id) async {
    await super.delete(id);
    await onDelete();
  }
}

void main() {
  late ProjectStore store;
  var n = 0;

  setUp(() async {
    final db = await newDatabaseFactoryMemory().openDatabase('projet${n++}');
    store = ProjectStore(
      opportunities: SembastRepository(
        db,
        opportunityType.store,
        Opportunity.fromJson,
      ),
      buildings: SembastRepository(db, buildingType.store, Building.fromJson),
      lots: SembastRepository(db, propertyType.store, Property.fromJson),
      simulations: SembastRepository(
        db,
        simulationType.store,
        Simulation.fromJson,
      ),
      acquisitions: SembastRepository(
        db,
        acquisitionType.store,
        Acquisition.fromJson,
      ),
      workProjects: SembastRepository(
        db,
        workProjectType.store,
        WorkProject.fromJson,
      ),
      workTasks: SembastRepository(db, workTaskType.store, WorkTask.fromJson),
      workExpenses: SembastRepository(
        db,
        workExpenseType.store,
        WorkExpense.fromJson,
      ),
      expenses: SembastRepository(db, expenseType.store, Expense.fromJson),
      loans: SembastRepository(db, loanType.store, Loan.fromJson),
      notes: SembastRepository(db, projectNoteType.store, ProjectNote.fromJson),
      visitSheets: SembastRepository(
        db,
        visitSheetType.store,
        VisitSheet.fromJson,
      ),
    );
  });

  Future<List<Property>> lotsOf(String buildingId) async =>
      (await store.lots.getAll())
          .where((l) => l.buildingId == buildingId)
          .toList();

  group('Projet créé avec la piste', () {
    test('immeuble hors patrimoine, lots d’après l’annonce', () async {
      await store.simulations.save(
        Simulation(id: 's1', name: 'Scénario', opportunityId: 'o1'),
      );
      final o = await store.createProject(
        Opportunity(
          id: 'o1',
          title: 'Immeuble 3 lots',
          address: '5 rue des Lilas',
          city: 'Angers',
          lotCount: 3,
          dpe: 'E',
        ),
      );
      final b = (await store.buildings.getById(o.buildingId!))!;
      expect(b.isProject, isTrue);
      expect(b.status, BuildingStatus.prospection);
      expect(b.hasCompany, isFalse);
      expect(b.name, 'Immeuble 3 lots');
      expect(b.city, 'Angers');
      final lots = await lotsOf(b.id);
      expect(lots.map((l) => l.name), containsAll(['Lot 1', 'Lot 2', 'Lot 3']));
      expect(lots.every((l) => l.energyClass == 'E'), isTrue);
      expect((await store.opportunities.getById('o1'))!.buildingId, b.id);
      expect((await store.simulations.getById('s1'))!.buildingId, b.id);
    });

    test('un seul lot : nom et surface de l’annonce', () async {
      final o = await store.createProject(
        Opportunity(id: 'o1', title: 'Maison', surface: 92),
      );
      final lots = await lotsOf(o.buildingId!);
      expect(lots.length, 1);
      expect(lots.single.name, 'Maison');
      expect(lots.single.surface, 92);
    });

    test('nombre de lots plafonné', () async {
      final o = await store.createProject(
        Opportunity(id: 'o1', title: 'Résidence', lotCount: 500),
      );
      expect((await lotsOf(o.buildingId!)).length, maxSeededLots);
    });

    test('modifier la piste renomme l’immeuble du projet', () async {
      final o = await store.createProject(Opportunity(id: 'o1', title: 'A'));
      await store.syncBuilding(o.copyWith(title: 'B', city: 'Tours'));
      final b = (await store.buildings.getById(o.buildingId!))!;
      expect(b.name, 'B');
      expect(b.city, 'Tours');
    });
  });

  group('Étapes de la piste', () {
    test('Prospection jusqu’à l’analyse, Acquisition dès l’offre', () {
      expect(
        projectStatusFor(OpportunityStatus.analyse),
        BuildingStatus.prospection,
      );
      expect(
        projectStatusFor(OpportunityStatus.offre),
        BuildingStatus.acquisition,
      );
      expect(
        projectStatusFor(OpportunityStatus.abandonne),
        BuildingStatus.prospection,
      );
      expect(BuildingStatus.acquisition.isProject, isTrue);
      expect(BuildingStatus.travaux.isProject, isFalse);
    });

    test('compromis : immeuble en Acquisition, jalon coché', () async {
      final o = await store.createProject(Opportunity(id: 'o1', title: 'A'));
      await store.setStatus(o, OpportunityStatus.compromis);
      final b = (await store.buildings.getById(o.buildingId!))!;
      expect(b.status, BuildingStatus.acquisition);
      expect(b.isProject, isTrue);
      final a = (await store.acquisitionOf(b.id))!;
      expect(a.step(AcquisitionStepKind.compromis).done, isTrue);
      expect(a.opportunityId, 'o1');
    });

    test('jalon « Offre acceptée » coché : la piste passe à Offre', () async {
      final o = await store.createProject(Opportunity(id: 'o1', title: 'A'));
      final b = (await store.buildings.getById(o.buildingId!))!;
      var a = await store.ensureAcquisition(b);
      a = a.withStep(
        a.step(AcquisitionStepKind.offre).copyWith(doneDate: DateTime(2027)),
      );
      await store.acquisitions.save(a);
      await store.onStepsChanged(a);
      expect(
        (await store.opportunities.getById('o1'))!.status,
        OpportunityStatus.offre,
      );
      expect(
        (await store.buildings.getById(b.id))!.status,
        BuildingStatus.acquisition,
      );
    });
  });

  group('Passer en acquis', () {
    test('au patrimoine de la société, travaux recalés sur l’acte', () async {
      final o = await store.createProject(
        Opportunity(id: 'o1', title: 'A', status: OpportunityStatus.compromis),
      );
      final id = o.buildingId!;
      await store.workProjects.save(
        WorkProject(
          id: 'w1',
          buildingId: id,
          name: 'Rénovation',
          startDate: DateTime(2027, 1, 4),
          endDate: DateTime(2027, 3, 26),
        ),
      );
      await store.workTasks.save(
        WorkTask(
          id: 't1',
          projectId: 'w1',
          name: 'Électricité',
          startDate: DateTime(2027, 1, 4),
          endDate: DateTime(2027, 1, 29),
        ),
      );
      final b = (await store.buildings.getById(id))!;
      final acquired = await store.acquire(
        building: b,
        companyId: 'sci1',
        deedDate: DateTime(2027, 3, 1),
        next: BuildingStatus.travaux,
        priceCents: 20000000,
        notaryFeesCents: 1500000,
        agencyFeesCents: 500000,
        worksStart: DateTime(2027, 3, 15),
      );
      expect(acquired.isProject, isFalse);
      final saved = (await store.buildings.getById(id))!;
      expect(saved.companyId, 'sci1');
      expect(saved.status, BuildingStatus.travaux);
      expect(saved.purchaseDate, DateTime(2027, 3, 1));
      expect(saved.purchasePriceCents, 20000000);
      expect(saved.acquisitionCostsCents, 2000000);
      final a = (await store.acquisitionOf(id))!;
      expect(a.completed, isTrue);
      expect(a.step(AcquisitionStepKind.acte).doneDate, DateTime(2027, 3, 1));
      expect(a.notaryFeesCents, 1500000);
      expect(
        (await store.opportunities.getById('o1'))!.status,
        OpportunityStatus.acquis,
      );
      // 70 jours plus tard, en jours calendaires (changement d'heure).
      final t = (await store.workTasks.getById('t1'))!;
      expect(t.startDate, DateTime(2027, 3, 15));
      expect(t.endDate, DateTime(2027, 4, 9));
      final w = (await store.workProjects.getById('w1'))!;
      expect(w.startDate, DateTime(2027, 3, 15));
      expect(w.endDate, DateTime(2027, 6, 4));
    });

    test('sans recalage, le planning ne bouge pas', () async {
      final o = await store.createProject(Opportunity(id: 'o1', title: 'A'));
      await store.workTasks.save(
        WorkTask(
          id: 't1',
          projectId: 'w1',
          name: 'X',
          startDate: DateTime(2027, 1, 4),
        ),
      );
      await store.workProjects.save(
        WorkProject(id: 'w1', buildingId: o.buildingId!, name: 'W'),
      );
      await store.acquire(
        building: (await store.buildings.getById(o.buildingId!))!,
        companyId: 'sci1',
        deedDate: DateTime(2027, 3, 1),
        next: BuildingStatus.location,
      );
      expect(
        (await store.workTasks.getById('t1'))!.startDate,
        DateTime(2027, 1, 4),
      );
    });

    test('jours calendaires à travers le changement d’heure', () {
      expect(calendarDays(DateTime(2027, 3, 27), DateTime(2027, 3, 29)), 2);
      expect(calendarDays(DateTime(2027, 3, 1), DateTime(2027, 1, 4)), -56);
    });
  });

  group('Supprimer un projet', () {
    test('tout ce qui s’y rattache disparaît', () async {
      final o = await store.createProject(
        Opportunity(id: 'o1', title: 'A', lotCount: 2),
      );
      final id = o.buildingId!;
      await store.simulations.save(
        Simulation(id: 's1', name: 'S', opportunityId: 'o1', buildingId: id),
      );
      await store.workProjects.save(
        WorkProject(id: 'w1', buildingId: id, name: 'W'),
      );
      await store.workTasks.save(
        WorkTask(id: 't1', projectId: 'w1', name: 'T'),
      );
      await store.workExpenses.save(
        WorkExpense(id: 'e1', projectId: 'w1', label: 'Devis'),
      );
      await store.loans.save(
        Loan(
          id: 'l1',
          label: 'Prêt',
          buildingId: id,
          startDate: DateTime(2027),
        ),
      );
      await store.notes.save(ProjectNote(id: 'n1', buildingId: id));
      await store.notes.save(
        ProjectNote(
          id: 'n2',
          buildingId: id,
          subject: NoteSubject.chantier,
          subjectId: 'w1',
        ),
      );
      await store.visitSheets.save(VisitSheet(id: id));
      final b = (await store.buildings.getById(id))!;
      await store.ensureAcquisition(b);
      await store.deleteProject(b);
      expect(await store.buildings.getAll(), isEmpty);
      expect(await store.lots.getAll(), isEmpty);
      expect(await store.opportunities.getAll(), isEmpty);
      expect(await store.simulations.getAll(), isEmpty);
      expect(await store.acquisitions.getAll(), isEmpty);
      expect(await store.workProjects.getAll(), isEmpty);
      expect(await store.workTasks.getAll(), isEmpty);
      expect(await store.workExpenses.getAll(), isEmpty);
      expect(await store.loans.getAll(), isEmpty);
      expect(await store.notes.getAll(), isEmpty);
      expect(await store.visitSheets.getAll(), isEmpty);
    });

    test('la migration lancée pendant la suppression ne recrée rien', () async {
      final db = await newDatabaseFactoryMemory().openDatabase('course');
      late ProjectStore racing;
      // Comme dans l'app : la migration réagit à chaque piste supprimée.
      racing = ProjectStore(
        opportunities: _HookedOpportunities(db, () => racing.migrate()),
        buildings: SembastRepository(db, buildingType.store, Building.fromJson),
        lots: store.lots,
        simulations: store.simulations,
        acquisitions: store.acquisitions,
        workProjects: store.workProjects,
        workTasks: store.workTasks,
        workExpenses: store.workExpenses,
        expenses: store.expenses,
        loans: store.loans,
        notes: store.notes,
        visitSheets: store.visitSheets,
      );
      final o = await racing.createProject(Opportunity(id: 'o1', title: 'A'));
      await racing.deleteProject(
        (await racing.buildings.getById(o.buildingId!))!,
      );
      expect(await racing.opportunities.getAll(), isEmpty);
      expect(await racing.buildings.getAll(), isEmpty);
    });

    test('une piste dont le projet n’existe plus n’est pas listée', () async {
      final db = await newDatabaseFactoryMemory().openDatabase('fantome');
      final c = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      addTearDown(c.dispose);
      await c
          .read(projectStoreProvider)
          .createProject(Opportunity(id: 'o1', title: 'Vraie piste'));
      await c
          .read(opportunityRepositoryProvider)
          .save(Opportunity(id: 'o2', title: 'Fantôme', buildingId: 'parti'));
      c.listen(listedOpportunitiesProvider, (_, _) {});
      await Future.delayed(const Duration(milliseconds: 100));
      expect(c.read(listedOpportunitiesProvider).value!.map((o) => o.id), [
        'o1',
      ]);
    });

    test('refusé pour un immeuble du patrimoine', () async {
      final b = Building(id: 'b1', name: 'B', companyId: 'sci1');
      await store.buildings.save(b);
      expect(() => store.deleteProject(b), throwsStateError);
      expect(await store.buildings.getById('b1'), isNotNull);
    });
  });

  group('Migration des pistes et des achats en cours', () {
    test('piste sans immeuble : projet créé, idempotent', () async {
      await store.opportunities.save(
        Opportunity(id: 'o1', title: 'Ancienne piste', lotCount: 2),
      );
      final before = await store.opportunities.getAll();
      expect(needsProjectMigration(before, const []), isTrue);

      expect(await store.migrate(), 1);
      final o = (await store.opportunities.getById('o1'))!;
      expect(o.buildingId, buildingIdForOpportunity('o1'));
      expect((await lotsOf(o.buildingId!)).map((l) => l.id), [
        lotIdForOpportunity('o1', 1),
        lotIdForOpportunity('o1', 2),
      ]);

      expect(await store.migrate(), 0);
      expect((await store.buildings.getAll()).length, 1);
      expect((await store.lots.getAll()).length, 2);
      expect(
        needsProjectMigration(
          await store.opportunities.getAll(),
          await store.buildings.getAll(),
        ),
        isFalse,
      );
    });

    test('immeuble en cours d’achat sans piste : piste créée', () async {
      await store.buildings.save(
        Building(
          id: 'b1',
          name: 'Achat en cours',
          companyId: 'sci1',
          status: BuildingStatus.acquisition,
          purchasePriceCents: 18000000,
        ),
      );
      await store.acquisitions.save(
        Acquisition(
          id: 'a1',
          buildingId: 'b1',
          steps: [
            AcquisitionStep(
              kind: AcquisitionStepKind.compromis,
              doneDate: DateTime(2026, 11, 2),
            ),
          ],
        ),
      );
      await store.buildings.save(
        Building(id: 'b2', name: 'Au patrimoine', companyId: 'sci1'),
      );

      expect(await store.migrate(), 1);
      final o = (await store.opportunities.getById(
        opportunityIdForBuilding('b1'),
      ))!;
      expect(o.buildingId, 'b1');
      expect(o.status, OpportunityStatus.compromis);
      expect(o.offerPriceCents, 18000000);
      // La société déjà choisie est gardée.
      expect((await store.buildings.getById('b1'))!.companyId, 'sci1');
      expect(await store.migrate(), 0);
    });

    test('mêmes identifiants sur tous les appareils', () {
      expect(buildingIdForOpportunity('o1'), buildingIdForOpportunity('o1'));
      expect(
        buildingIdForOpportunity('o1'),
        isNot(buildingIdForOpportunity('o2')),
      );
      expect(lotIdForOpportunity('o1', 1), isNot(lotIdForOpportunity('o1', 2)));
    });
  });
}
