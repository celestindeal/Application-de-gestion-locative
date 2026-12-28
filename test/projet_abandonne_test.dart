import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/data/providers.dart';
import 'package:gestion_locative/modules/accueil/upcoming_section.dart';
import 'package:gestion_locative/modules/financement/financement_providers.dart';
import 'package:gestion_locative/modules/financement/models/loan.dart';
import 'package:gestion_locative/modules/prospection/models/opportunity.dart';
import 'package:gestion_locative/modules/prospection/project_service.dart';
import 'package:gestion_locative/modules/prospection/prospection_providers.dart';
import 'package:sembast/sembast_memory.dart';

import '../tool/demo_data.dart';

void main() {
  for (final onHold in [false, true]) {
    final name = onHold ? 'en attente' : 'abandonné';
    test('Un projet $name disparaît des listes, puis revient', () async {
      final db = await newDatabaseFactoryMemory().openDatabase(name);
      final c = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      addTearDown(c.dispose);
      await seedDemoData(c);
      await c
          .read(loanRepositoryProvider)
          .save(
            Loan(
              id: 'pret-gare',
              label: 'Prêt gare',
              buildingId: 'projet-gare',
              principalCents: 25000000,
              annualRatePct: 3,
              startDate: DateTime(2027, 2),
            ),
          );

      bool simulations() => c
          .read(activeSimulationsProvider)
          .value!
          .any((s) => s.id == 'simulation');
      bool loans() =>
          c.read(scopedLoansProvider).value!.any((l) => l.id == 'pret-gare');
      bool project() =>
          c.read(projectBuildingsProvider).any((b) => b.id == 'projet-gare');
      bool milestones() => c
          .read(upcomingItemsProvider)
          .any((i) => i.route.contains('projet-gare'));
      void expectVisible(bool visible) {
        expect(simulations(), visible, reason: 'simulations');
        expect(loans(), visible, reason: 'emprunts');
        expect(project(), visible, reason: 'projets');
        expect(milestones(), visible, reason: 'à suivre');
      }

      for (final p in [
        activeSimulationsProvider,
        scopedLoansProvider,
        projectBuildingsProvider,
        upcomingItemsProvider,
        onHoldOpportunitiesProvider,
      ]) {
        c.listen(p, (_, _) {});
      }
      Future<void> settle() =>
          Future.delayed(const Duration(milliseconds: 100));
      await settle();
      expectVisible(true);

      final store = c.read(projectStoreProvider);
      final o = (await store.opportunityOf('projet-gare'))!;
      if (onHold) {
        await store.hold(o, reason: ' Le vendeur hésite ');
      } else {
        await store.setStatus(o, OpportunityStatus.abandonne);
      }
      await settle();
      expectVisible(false);
      // Rien n'est supprimé : la fiche du projet garde ses simulations.
      expect(c.read(simulationsOfBuildingProvider('projet-gare')), isNotEmpty);
      expect(c.read(loansOfBuildingProvider('projet-gare')), isNotEmpty);

      final shelved = (await store.opportunityOf('projet-gare'))!;
      expect(shelved.isOnHold, onHold);
      if (onHold) {
        // L'étape atteinte est gardée, et retrouvée à la reprise.
        expect(shelved.status, OpportunityStatus.offre);
        expect(shelved.onHoldReason, 'Le vendeur hésite');
        expect(
          c.read(onHoldOpportunitiesProvider).value!.map((o) => o.id),
          contains('gare'),
        );
        await store.resume(shelved);
      } else {
        await store.setStatus(shelved, OpportunityStatus.offre);
      }
      await settle();
      expectVisible(true);
      final back = (await store.opportunityOf('projet-gare'))!;
      expect(back.status, OpportunityStatus.offre);
      expect(back.isShelved, isFalse);
    });
  }

  test('Abandonner met fin à l’attente', () {
    final o = Opportunity(
      id: 'o',
      title: 'Maison',
      onHoldSince: DateTime(2026, 12, 28),
      onHoldReason: 'Succession',
    ).copyWith(status: OpportunityStatus.abandonne);
    expect(o.onHoldSince, isNull);
    expect(o.onHoldReason, isEmpty);
  });
}
