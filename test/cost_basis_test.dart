import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/domain/finance/cost_basis.dart';
import 'package:gestion_locative/modules/acquisition/models/acquisition.dart';
import 'package:gestion_locative/modules/financement/models/loan.dart';
import 'package:gestion_locative/modules/patrimoine/cost_basis_providers.dart';
import 'package:gestion_locative/modules/patrimoine/models/building.dart';
import 'package:gestion_locative/modules/patrimoine/models/property.dart';
import 'package:gestion_locative/modules/travaux/models/work_expense.dart';
import 'package:gestion_locative/modules/travaux/models/work_project.dart';

void main() {
  test(
    'coût de revient : achat + frais + travaux facturés + frais bancaires',
    () {
      const c = CostBasis(
        purchaseCents: 20000000,
        feesCents: 1500000,
        worksCents: 3000000,
        loanFeesCents: 100000,
        worksCommittedCents: 500000,
      );
      expect(c.totalCents, 24600000);
      expect(c.projectedCents, 25100000);
      // 1 500 € de loyers HC par mois sur 246 000 €.
      expect(c.grossYield(150000), closeTo(18000 / 246000, 1e-9));
      expect(CostBasis.zero.grossYield(150000), isNull);
      expect(c.grossYield(0), isNull);
    },
  );

  test('les travaux font baisser le rendement réel', () {
    const sans = CostBasis(purchaseCents: 10000000);
    final avec = sans + const CostBasis(worksCents: 2500000);
    expect(avec.grossYield(80000)!, lessThan(sans.grossYield(80000)!));
  });

  test('répartition entre lots : surfaces, sinon parts égales', () {
    final s = allocationShares({'a': 30, 'b': 70});
    expect(s.bySurface, isTrue);
    expect(s.shares['a'], closeTo(0.3, 1e-9));
    final e = allocationShares({'a': 30, 'b': null, 'c': 50});
    expect(e.bySurface, isFalse);
    expect(e.shares.values, everyElement(closeTo(1 / 3, 1e-9)));
    const c = CostBasis(purchaseCents: 1000, worksCents: 333);
    final part = c.share(0.3);
    expect(part.purchaseCents, 300);
    expect(part.worksCents, 100);
  });

  group('Composition depuis les entités', () {
    WorkExpense invoice(
      String id,
      String project,
      int amount,
      ExpenseStatus s,
    ) => WorkExpense(
      id: id,
      projectId: project,
      label: id,
      kind: ExpenseKind.facture,
      status: s,
      amountCents: amount,
    );
    final lots = [
      Property(id: 'a', name: 'T2', buildingId: 'b', surface: 40),
      Property(id: 'c', name: 'T3', buildingId: 'b', surface: 60),
    ];
    final projects = [
      WorkProject(id: 'commun', buildingId: 'b', name: 'Toiture'),
      WorkProject(
        id: 't2',
        buildingId: 'b',
        propertyId: 'a',
        name: 'Rénovation T2',
      ),
    ];
    final expenses = [
      invoice('f1', 'commun', 1000000, ExpenseStatus.paye),
      invoice('f2', 't2', 500000, ExpenseStatus.aPayer),
      WorkExpense(
        id: 'd1',
        projectId: 't2',
        label: 'Cuisine',
        kind: ExpenseKind.devis,
        status: ExpenseStatus.accepte,
        amountCents: 300000,
      ),
    ];

    test(
      "immeuble : prix et frais du suivi d'achat à défaut, frais bancaires",
      () {
        final c = purchaseCost(
          building: Building(id: 'b', name: 'Immeuble', companyId: 'sci'),
          lots: lots,
          acquisition: Acquisition(
            id: 'acq',
            buildingId: 'b',
            priceCents: 20000000,
            notaryFeesCents: 1500000,
            agencyFeesCents: 500000,
          ),
          loans: [
            Loan(
              id: 'l',
              label: 'Prêt',
              feesCents: 120000,
              startDate: DateTime(2026),
            ),
          ],
        );
        expect(c.purchaseCents, 20000000);
        expect(c.feesCents, 2000000);
        expect(c.loanFeesCents, 120000);
        final total = c + worksCost(projects, expenses);
        expect(total.worksCents, 1500000);
        expect(total.worksCommittedCents, 300000);
        expect(total.totalCents, 20000000 + 2000000 + 120000 + 1500000);
      },
    );

    test('anciens biens : prix de l\'immeuble = somme des prix des lots', () {
      final c = purchaseCost(
        building: Building(id: 'b', name: 'Nom propre', companyId: 'p'),
        lots: [
          Property(id: 'x', name: 'Studio', purchasePriceCents: 9000000),
          Property(id: 'y', name: 'T2', purchasePriceCents: 15000000),
        ],
      );
      expect(c.purchaseCents, 24000000);
    });

    test('lot : quote-part des coûts communs + ses propres travaux', () {
      const purchase = CostBasis(purchaseCents: 20000000, feesCents: 2000000);
      final t2 = lotCost(
        lot: lots[0],
        lots: lots,
        buildingPurchase: purchase,
        projects: projects,
        expenses: expenses,
      );
      expect(t2.bySurface, isTrue);
      expect(t2.share, closeTo(0.4, 1e-9));
      expect(t2.cost.purchaseCents, 8000000);
      expect(t2.cost.feesCents, 800000);
      expect(t2.cost.worksCents, 400000 + 500000); // toiture 40 % + T2
      expect(t2.cost.worksCommittedCents, 300000);
      final t3 = lotCost(
        lot: lots[1],
        lots: lots,
        buildingPurchase: purchase,
        projects: projects,
        expenses: expenses,
      );
      expect(t3.cost.worksCents, 600000);
      // Les lots se partagent exactement le coût de l'immeuble.
      expect(
        t2.cost.totalCents + t3.cost.totalCents,
        (purchase + worksCost(projects, expenses)).totalCents,
      );
    });

    test('lot acheté seul : son prix remplace la quote-part', () {
      final lot = Property(
        id: 'x',
        name: 'Studio',
        purchasePriceCents: 9000000,
      );
      final c = lotCost(
        lot: lot,
        lots: [lot],
        buildingPurchase: const CostBasis(purchaseCents: 9000000),
        projects: const [],
        expenses: const [],
      );
      expect(c.ownPurchase, isTrue);
      expect(c.cost.totalCents, 9000000);
    });
  });
}
