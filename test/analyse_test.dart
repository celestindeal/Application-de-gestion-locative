import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/core/format.dart';
import 'package:gestion_locative/domain/finance/analysis.dart';
import 'package:gestion_locative/domain/finance/rentability.dart';
import 'package:gestion_locative/modules/prospection/logic/comparison.dart';
import 'package:gestion_locative/modules/prospection/logic/visit_catalog.dart';
import 'package:gestion_locative/modules/prospection/models/opportunity.dart';
import 'package:gestion_locative/modules/taches/models/project_note.dart';
import 'package:gestion_locative/modules/prospection/models/simulation.dart';
import 'package:gestion_locative/modules/prospection/models/visit_sheet.dart';
import 'package:gestion_locative/modules/travaux/models/work_project.dart';
import 'package:gestion_locative/modules/travaux/models/work_task.dart';
import 'package:gestion_locative/modules/travaux/works_catalog.dart';

const _base = RentabilityInputs(
  priceCents: 20000000,
  worksCents: 3000000,
  downPaymentCents: 3000000,
  monthlyRentCents: 180000,
  propertyTaxCents: 200000,
  insuranceCents: 40000,
);

void main() {
  group('Prix à ne pas dépasser', () {
    test('le prix trouvé tient l’objectif, 100 € de plus non', () {
      for (final regime in TaxRegime.values) {
        final i = _base.copyWith(regime: regime);
        final max = maxPriceForCashflow(i, 5000)!;
        int cashflow(int price) =>
            RentabilityResult(i.copyWith(priceCents: price))
                .monthlyCashflowAfterTax;
        expect(cashflow(max), greaterThanOrEqualTo(5000), reason: regime.name);
        expect(cashflow(max + 10000), lessThan(5000), reason: regime.name);
      }
    });

    test('rendement brut visé, sur le coût total', () {
      final max = maxPriceForYield(_base, 9)!;
      final r = RentabilityResult(_base.copyWith(priceCents: max));
      expect(r.grossYield * 100, greaterThanOrEqualTo(9));
      expect(r.grossYield * 100, lessThan(9.01));
    });

    test('objectif impossible ou prix inconnu : rien', () {
      expect(maxPriceForCashflow(_base, 1000000), isNull);
      expect(
        maxPriceForCashflow(const RentabilityInputs(monthlyRentCents: 1), 0),
        isNull,
      );
    });
  });

  test('« et si » : une seule hypothèse change à la fois', () {
    final cases = {for (final c in whatIfs(_base)) c.label: c.result};
    final base = cases['Hypothèses retenues']!;
    expect(cases['Prix négocié de 10 %']!.inputs.priceCents, 18000000);
    expect(cases['Prix négocié de 10 %']!.inputs.worksCents, 3000000);
    expect(cases['Travaux 20 % plus chers']!.inputs.worksCents, 3600000);
    expect(cases['Taux du prêt 1 point plus haut']!.inputs.loanRatePct, 4.5);
    for (final MapEntry(:key, :value) in cases.entries) {
      if (value == base) continue;
      expect(
        value.monthlyCashflowAfterTax > base.monthlyCashflowAfterTax,
        key.startsWith('Prix'),
        reason: key,
      );
    }
    expect(
      whatIfs(_base.copyWith(worksCents: 0)).map((c) => c.label),
      isNot(contains('Travaux 20 % plus chers')),
    );
  });

  test('« et si » : chantier 6 mois plus long, seulement s’il y en a un', () {
    WhatIf? longer(RentabilityInputs i) =>
        whatIfs(i)
            .where((c) => c.label == 'Chantier 6 mois plus long')
            .firstOrNull;
    expect(longer(_base), isNull);
    final i = _base.copyWith(constructionMonths: 12);
    final c = longer(i)!.result;
    expect(c.inputs.constructionMonths, 18);
    expect(
      c.monthlyCashflowAfterTax,
      lessThan(RentabilityResult(i).monthlyCashflowAfterTax),
    );
  });

  test('comparaison : chantier, capital et mensualité réelle', () {
    final site = _base.copyWith(constructionMonths: 18);
    final rows = {
      for (final r in compareScenarios([
        Simulation(id: 'a', name: 'a', inputs: _base),
        Simulation(id: 'b', name: 'b', inputs: site),
      ]))
        r.label: r.values,
    };
    expect(rows['Chantier'], ['Aucun', '18 mois, différé total']);
    expect(rows['Capital à rembourser'], [
      moneyShort(_base.loanCents),
      moneyShort(site.repaidCapitalCents),
    ]);
    expect(rows['Mensualité']!.last, moneyShort(site.loan.monthlyTotalCents));
    expect(rows['Revente']!.last, contains('21 ans et 6 mois après l’achat'));
  });

  test('meilleur d’une comparaison : égalités et valeurs manquantes', () {
    expect(bestIndexes([1, 3, null, 3]), {1, 3});
    expect(bestIndexes([5, 2, 9], higher: false), {1});
    expect(bestIndexes([4, 4]), isEmpty);
    expect(bestIndexes([null, 4]), isEmpty);
  });

  group('Comparer des pistes', () {
    Candidate candidate(String id, {int? rent, int? price, double? surface}) =>
        Candidate(
          id: id,
          title: id,
          opportunity: Opportunity(id: id, title: id, askingPriceCents: price),
          surface: surface,
          simulation: rent == null
              ? null
              : Simulation(
                  id: id,
                  name: id,
                  inputs: _base.copyWith(monthlyRentCents: rent),
                ),
        );

    test('classement, sans simulation à la fin', () {
      final list = [
        candidate('sans'),
        candidate('faible', rent: 150000),
        candidate('fort', rent: 200000),
      ];
      expect(sortCandidates(list, CompareSort.cashflow).map((c) => c.id), [
        'fort',
        'faible',
        'sans',
      ]);
    });

    test('le moins cher au m² est mis en avant et passe devant', () {
      final list = [
        candidate('cher', price: 20000000, surface: 100),
        candidate('bon', price: 20000000, surface: 160),
        candidate('inconnu', price: 10000000),
      ];
      final row = compareProjects(list)
          .firstWhere((r) => r.label == 'Prix au m²');
      expect(row.best, {1});
      expect(row.values.last, '—');
      expect(sortCandidates(list, CompareSort.price).first.id, 'bon');
    });

    test('une valeur par colonne, cash-flow négatif signalé', () {
      final sims = [
        Simulation(id: 'a', name: 'a', inputs: _base),
        Simulation(
          id: 'b',
          name: 'b',
          inputs: _base.copyWith(monthlyRentCents: 50000),
        ),
      ];
      final rows = compareScenarios(sims);
      expect(rows.every((r) => r.values.length == 2), isTrue);
      expect(
        rows.firstWhere((r) => r.label.startsWith('Cash-flow')).problems,
        contains(1),
      );
    });
  });

  test('scénario retenu en premier, sinon ordre gardé', () {
    final sims = [
      for (final id in ['a', 'b', 'c']) Simulation(id: id, name: id),
    ];
    expect(mainFirst(sims, 'c').map((s) => s.id), ['c', 'a', 'b']);
    expect(mainFirst(sims, null).map((s) => s.id), ['a', 'b', 'c']);
    expect(mainFirst(sims, 'supprimé').map((s) => s.id), ['a', 'b', 'c']);
  });

  group('Chiffrage des travaux', () {
    final tasks = [
      WorkTask(id: '1', projectId: 'p', name: 'a', budgetCents: 100000),
      WorkTask(id: '2', projectId: 'p', name: 'b', budgetCents: 50000),
      WorkTask(id: '3', projectId: 'p', name: 'c'),
    ];

    test('postes + imprévus, sauf budget saisi à la main', () {
      final p = WorkProject(
        id: 'p',
        buildingId: 'b',
        name: 'Travaux',
        contingencyPct: 10,
        budgetCents: 900000,
      );
      expect(p.estimateCents(tasks), 165000);
      expect(p.plannedCents(tasks), 900000);
      expect(p.copyWith(clearBudget: true).plannedCents(tasks), 165000);
    });

    test('un chantier d’avant n’a pas d’imprévus', () {
      final json = WorkProject(id: 'p', buildingId: 'b', name: 'x').toJson()
        ..remove('contingencyPct');
      expect(WorkProject.fromJson(json).plannedCents(tasks), 150000);
    });

    test('quantité × prix, au centime', () {
      expect(WorkTask.measuredCents(12.5, 3333), 41663);
      expect(WorkTask.measuredCents(null, 3333), isNull);
    });

    test('catalogue : fourchettes et unités cohérentes, sans doublon', () {
      for (final i in worksCatalog) {
        expect(i.low, lessThan(i.high), reason: i.label);
        expect(workUnits, contains(i.unit), reason: i.label);
        expect(findWorkItem(i.trade, i.label), same(i));
      }
    });
  });

  group('Grille de visite', () {
    test('clés uniques, postes proposés présents au catalogue', () {
      final points = [for (final (_, p) in visitSections) ...p];
      expect(points.map((p) => p.key).toSet().length, points.length);
      expect(
        visitDocuments.map((d) => d.$1).toSet().length,
        visitDocuments.length,
      );
      for (final p in points.where((p) => p.trade != null)) {
        expect(findWorkItem(p.trade!, p.work!), isNotNull, reason: p.key);
      }
    });

    test('effacer une réponse ne perd pas la remarque', () {
      var s = VisitSheet(id: 'b')
          .withAnswer(
            'toiture',
            const VisitAnswer(state: CheckState.moyen, note: 'Poreuse'),
          )
          .withDocument('dpe', DocumentState.demande);
      expect((s.checkedCount, s.awaitedCount), (1, 1));
      s = s
          .withAnswer('toiture', const VisitAnswer(note: 'Poreuse'))
          .withDocument('dpe', null);
      expect((s.checkedCount, s.awaitedCount), (0, 0));
      expect(s.answers['toiture']!.note, 'Poreuse');
      expect(s.withAnswer('toiture', const VisitAnswer()).isEmpty, isTrue);
    });
  });

  test('à faire : échéance la plus proche d’abord, retard le lendemain', () {
    ProjectNote todo(String id, DateTime? due) =>
        ProjectNote(id: id, kind: NoteKind.aFaire, text: id, dueDate: due);
    final list = [
      todo('sans', null),
      todo('tard', DateTime(2027, 2, 1)),
      todo('tôt', DateTime(2027, 1, 5)),
    ]..sort(ProjectNote.byDueDate);
    expect(list.map((n) => n.id), ['tôt', 'tard', 'sans']);
    expect(list.first.isLateAt(DateTime(2027, 1, 5, 20)), isFalse);
    expect(list.first.isLateAt(DateTime(2027, 1, 6)), isTrue);
    expect(
      list.first.withDone(DateTime(2027, 1, 6)).isLateAt(DateTime(2027, 2)),
      isFalse,
    );
  });
}
