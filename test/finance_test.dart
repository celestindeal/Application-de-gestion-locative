import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/domain/compta/fiscal_rules.dart';
import 'package:gestion_locative/domain/finance/analysis.dart';
import 'package:gestion_locative/domain/finance/loan_math.dart';
import 'package:gestion_locative/domain/finance/rentability.dart';

void main() {
  group('Prêt', () {
    // 200 000 € à 4 % sur 20 ans : mensualité de référence 1 211,96 €.
    const loan = LoanMath(
      principalCents: 20000000,
      annualRatePct: 4,
      years: 20,
      insuranceRatePct: 0.3,
    );

    test('mensualité et assurance', () {
      expect(loan.monthlyPaymentCents, 121196);
      expect(loan.monthlyInsuranceCents, 5000);
      expect(loan.monthlyTotalCents, 126196);
    });

    test('le tableau solde exactement le capital', () {
      final rows = loan.schedule();
      expect(rows.length, 240);
      expect(rows.last.remainingCents, 0);
      expect(rows.fold(0, (s, r) => s + r.principalCents), 20000000);
      expect(rows.first.interestCents, 66667);
      expect(loan.remainingAfter(0), 20000000);
      expect(loan.remainingAfter(240), 0);
    });

    test('taux nul et différé', () {
      const zero = LoanMath(principalCents: 120000, annualRatePct: 0, years: 1);
      expect(zero.monthlyPaymentCents, 10000);
      const deferred = LoanMath(
        principalCents: 10000000,
        annualRatePct: 3,
        years: 10,
        deferralMonths: 12,
      );
      final rows = deferred.schedule();
      expect(rows[0].principalCents, 0);
      expect(rows[11].remainingCents, 10000000);
      expect(rows.last.remainingCents, 0);
    });

    test('totaux annuels', () {
      final y1 = loan.yearTotals(1);
      expect(y1.payments, 126196 * 12);
      expect(y1.interest + y1.principal, 121196 * 12);
    });
  });

  test('TRI : 1000 investis rapportant 1100 un an après = 10 %', () {
    expect(internalRateOfReturn([-1000, 1100]), closeTo(0.10, 1e-4));
    expect(internalRateOfReturn([100, 100]), isNull);
  });

  test('TRI : flux datés, en années', () {
    // 21 % en deux ans = 10 % par an ; 10 % en six mois = 21 % par an.
    expect(
      internalRateOfReturn([-1000, 1210], dates: [0, 2]),
      closeTo(0.10, 1e-4),
    );
    expect(
      internalRateOfReturn([-1000, 1100], dates: [0, 0.5]),
      closeTo(0.21, 1e-4),
    );
  });

  test('assurance sur l’emprunt initial, pas sur le capital augmenté', () {
    const loan = LoanMath(
      principalCents: 22000000,
      insuredCents: 20000000,
      annualRatePct: 4,
      years: 20,
      insuranceRatePct: 0.3,
    );
    expect(loan.monthlyInsuranceCents, 5000);
    expect(loan.schedule().first.insuranceCents, 5000);
  });

  group('Rentabilité', () {
    const base = RentabilityInputs(
      priceCents: 15000000,
      worksCents: 2000000,
      downPaymentCents: 2000000,
      loanRatePct: 4,
      loanYears: 20,
      loanInsurancePct: 0,
      monthlyRentCents: 120000,
      vacancyPct: 0,
      propertyTaxCents: 120000,
      insuranceCents: 20000,
      managementPct: 0,
      rentIndexPct: 0,
      chargesIndexPct: 0,
      appreciationPct: 0,
      holdYears: 20,
    );

    test('coût total, emprunt, rendements', () {
      final r = RentabilityResult(base);
      // 150 000 + 12 000 (notaire 8 %) + 20 000 travaux.
      expect(base.totalCostCents, 18200000);
      expect(base.loanCents, 16200000);
      expect(r.grossYield, closeTo(14400 / 182000, 1e-9));
      expect(r.netYield, closeTo((14400 - 1400) / 182000, 1e-9));
      expect(r.firstYear.charges, 140000);
    });

    test('cash-flow avant impôt = loyers − charges − échéances', () {
      final r = RentabilityResult(base);
      final payments = base.loan.monthlyTotalCents * 12;
      expect(r.firstYear.cashflowBeforeTax, 1440000 - 140000 - payments);
    });

    test('micro-foncier : 70 % des loyers imposés à TMI + 17,2 %', () {
      final r = RentabilityResult(
        base.copyWith(regime: TaxRegime.microFoncier, marginalTaxPct: 30),
      );
      expect(r.firstYear.tax, (1440000 * 0.7 * 0.472).round());
    });

    test('LMNP réel : les amortissements effacent l\'impôt', () {
      final r = RentabilityResult(
        base.copyWith(regime: TaxRegime.lmnpReel, furnitureCents: 500000),
      );
      expect(r.firstYear.amortization, greaterThan(0));
      expect(r.firstYear.tax, 0);
    });

    test('IS : 15 % puis 25 %', () {
      final r = RentabilityResult(
        base.copyWith(
          regime: TaxRegime.sciIs,
          monthlyRentCents: 1000000,
          landSharePct: 100,
          worksCents: 0,
        ),
      );
      final y = r.firstYear;
      expect(y.amortization, 0);
      final b = y.taxableIncome;
      expect(b, greaterThan(4250000));
      expect(y.tax, (4250000 * 0.15 + (b - 4250000) * 0.25).round());
    });

    test('projection : capital remboursé et TRI calculé', () {
      final r = RentabilityResult(base);
      expect(r.years.length, 20);
      expect(r.years.last.remainingLoan, 0);
      expect(r.resaleCents, 15000000);
      expect(r.irr, isNotNull);
    });

    test('prix d\'équilibre : cash-flow nul', () {
      final r = RentabilityResult(base);
      final p = r.breakEvenPriceCents!;
      final cf = RentabilityResult(base.copyWith(priceCents: p));
      expect(cf.firstYear.cashflowBeforeTax, greaterThanOrEqualTo(0));
      final above = RentabilityResult(base.copyWith(priceCents: p + 100000));
      expect(above.firstYear.cashflowBeforeTax, lessThan(0));
    });

    group('SCI à l\'IS : revente', () {
      final sci = base.copyWith(
        regime: TaxRegime.sciIs,
        monthlyRentCents: 100000,
        resaleAtFirstTax: true,
        resalePriceCents: 25000000,
      );

      test('à la première année d\'impôt, déficits reportés', () {
        final r = RentabilityResult(sci);
        // Même calcul, posé à part : résultat de chaque année, déficits
        // cumulés jusqu'à ce qu'ils soient absorbés.
        final long = RentabilityResult(
          sci.copyWith(resaleAtFirstTax: false, holdYears: 30),
        );
        var carried = 0, first = 0;
        for (final y in long.years) {
          carried += y.rents - y.charges - y.interest - y.amortization;
          if (carried > 0) {
            first = y.year;
            break;
          }
          expect(y.tax, 0, reason: 'année ${y.year}');
        }
        expect(first, greaterThan(1));
        expect(r.saleYear, first);
        expect(r.firstTaxYear, first);
        expect(long.firstTaxYear, first);
        expect(r.years.last.tax, (carried * 0.15).round());
      });

      test('plus-value sur la valeur après amortissements', () {
        final r = RentabilityResult(sci);
        final amortized = r.years.fold(0, (s, y) => s + y.amortization);
        final gain = 25000000 - (sci.totalCostCents - amortized);
        final base = r.years.last.taxableIncome + gain;
        final tax = base <= 4250000
            ? base * 0.15
            : 4250000 * 0.15 + (base - 4250000) * 0.25;
        expect(r.resaleCents, 25000000);
        expect(r.resaleTaxCents, closeTo(tax - r.years.last.tax, 1));
        expect(
          r.netGainCents,
          25000000 -
              r.years.last.remainingLoan -
              r.resaleTaxCents +
              r.cumulatedCashflowCents -
              sci.downPaymentCents,
        );
      });

      test('jamais d\'impôt : durée choisie, sans total impossible', () {
        final r = RentabilityResult(
          sci.copyWith(
            monthlyRentCents: 10000,
            holdYears: 12,
            resalePriceCents: 15000000,
          ),
        );
        expect(r.neverTaxed, isTrue);
        expect(r.saleYear, 12);
        // Le déficit accumulé absorbe d'abord la plus-value.
        expect(r.resaleTaxCents, 0);
      });

      test('sans effet dans un autre régime', () {
        final r = RentabilityResult(
          sci.copyWith(regime: TaxRegime.reelFoncier),
        );
        expect(r.saleYear, 20);
        expect(r.resaleTaxCents, 0);
      });
    });

    group('Chantier et différé', () {
      // Cas de référence donnés par l'utilisateur, à 1 € près (TRI à 0,05
      // point près).
      const a = RentabilityInputs(
        priceCents: 20000000,
        worksCents: 15000000,
        furnitureCents: 500000,
        bankFeesCents: 500000,
        downPaymentCents: 5000000,
        loanRatePct: 4,
        loanYears: 20,
        loanInsurancePct: 0.3,
        monthlyRentCents: 302000,
        vacancyPct: 6,
        propertyTaxCents: 200000,
        insuranceCents: 70000,
        maintenanceCents: 156000,
        otherChargesCents: 143000,
        regime: TaxRegime.sciIs,
        landSharePct: 15,
        rentIndexPct: 0.5,
        chargesIndexPct: 2,
        resalePriceCents: 44000000,
        resaleAtFirstTax: true,
      );
      final b = a.copyWith(
        constructionMonths: 18,
        constructionMonthlyCents: 25800,
      );
      Matcher euros(double v) => closeTo(v * 100, 100);
      Matcher pct(double v) => closeTo(v / 100, 0.0005);

      test('A. sans chantier', () {
        final r = RentabilityResult(a);
        expect(a.loanCents, euros(326000));
        expect(a.repaidCapitalCents, a.loanCents);
        expect(a.loan.monthlyTotalCents, euros(2057));
        expect(a.constructionPaymentsCents, 0);
        expect(a.creditCostCents, a.loan.totalCostCents);
        expect(r.monthlyCashflowAfterTax, euros(307.63));
        expect(maxPrice(a), (cents: 24510000, byLoan: false));
        expect(r.saleYear, 9);
        expect(r.monthsToSale, 108);
        expect(r.netGainCents, euros(163839.75));
        expect(r.irr, pct(20));
      });

      test('B. 18 mois, différé total', () {
        final r = RentabilityResult(b);
        expect(b.totalCostCents, euros(380644));
        expect(b.loanCents, euros(330644));
        expect(b.capitalizedInterestCents, euros(14878.98));
        expect(b.repaidCapitalCents, euros(345522.98));
        expect(b.loan.monthlyTotalCents, euros(2176.46));
        expect(b.constructionPaymentsCents, euros(1487.88));
        expect(
          b.creditCostCents,
          b.loan.totalCostCents + 1487898 + b.constructionInsuranceCents,
        );
        expect(r.monthlyCashflowAfterTax, euros(188.17));
        expect(maxPrice(b), (cents: 22640000, byLoan: false));
        expect(r.saleYear, 15);
        expect(r.monthsToSale, 198);
        expect(r.netGainCents, euros(238439.84));
        expect(r.irr, pct(12.3));
      });

      test('C. différé partiel', () {
        final c = b.copyWith(loanDeferral: LoanDeferral.partial);
        expect(c.repaidCapitalCents, euros(330644));
        expect(c.loan.monthlyTotalCents, euros(2086.30));
        expect(c.constructionPaymentsCents, euros(16366.86));
        expect(RentabilityResult(c).monthlyCashflowAfterTax, euros(278.33));
        expect(maxPrice(c).cents, 24080000);
      });

      test('D. prix et loyers plus bas', () {
        final d = b.copyWith(priceCents: 19000000, monthlyRentCents: 277000);
        expect(d.loan.monthlyTotalCents, euros(2105.37));
        expect(RentabilityResult(d).monthlyCashflowAfterTax, euros(24.26));
        expect(maxPrice(d).cents, 19340000);
      });

      test('E. chantier de 24 mois', () {
        final e = b.copyWith(constructionMonths: 24);
        expect(e.loan.monthlyTotalCents, euros(2216.85));
        expect(RentabilityResult(e).monthlyCashflowAfterTax, euros(147.78));
      });

      test('F. prêt maximum', () {
        final f = b.copyWith(maxLoanCents: 30000000);
        expect(maxPrice(f), (cents: 17160000, byLoan: true));
        expect(f.loanShortfallCents, euros(30644));
        // Assez haut, il ne change rien ; trop bas, aucun prix ne convient.
        final high = b.copyWith(maxLoanCents: 40000000);
        expect(maxPrice(high), (cents: 22640000, byLoan: false));
        expect(high.loanShortfallCents, 0);
        expect(maxPrice(b.copyWith(maxLoanCents: 100000)), (
          cents: null,
          byLoan: true,
        ));
      });

      test('G. frais de vente, indemnités et sortie de l’argent', () {
        final g = b.copyWith(resaleFeesPct: 5, prepaymentPenaltyPct: 3);
        final r = RentabilityResult(g);
        final before = RentabilityResult(b);
        expect(r.resaleFeesCents, euros(22000));
        expect(r.prepaymentPenaltyCents, euros(3410.75));
        expect(r.resaleTaxCents, euros(68659.30));
        expect(r.netGainCents, euros(219381.78));
        final rate = FiscalRules.at(
          FiscalRules.dividendTax,
          DateTime(2026, 12),
        );
        expect(rate.value, 3140);
        expect(
          r.netGainCents - r.dividendTaxCents(rate.value),
          euros(150495.90),
        );
        // La revente seule change.
        expect(r.saleYear, before.saleYear);
        expect(r.cumulatedCashflowCents, before.cumulatedCashflowCents);
        expect(maxPrice(g), maxPrice(b));
        expect(r.irr, lessThan(before.irr!));
      });

      test('H. revente du terrain : à part, jamais dans les résultats', () {
        final h = b.copyWith(landSaleNetCents: 3890000);
        final sale = LandSale.of(h)!;
        expect(sale.loan.principalCents, euros(306622.98));
        expect(sale.loan.monthlyTotalCents, euros(1940.73));
        expect(sale.monthlyCashflowCents, euros(423.90));
        expect((sale.netCents, sale.leftoverCents), (3890000, 0));
        // Tout le reste est identique à B, au centime près.
        final r = RentabilityResult(h);
        final before = RentabilityResult(b);
        List<Object?> all(RentabilityResult r) => [
          r.inputs.totalCostCents,
          r.inputs.loanCents,
          r.inputs.repaidCapitalCents,
          r.inputs.loan.monthlyTotalCents,
          r.inputs.creditCostCents,
          r.inputs.constructionPaymentsCents,
          r.monthlyCashflowBeforeTax,
          r.monthlyCashflowAfterTax,
          r.grossYield,
          r.netYield,
          r.netNetYield,
          r.saleYear,
          r.firstTaxYear,
          r.resaleCents,
          r.resaleTaxCents,
          r.saleNetCents,
          r.netGainCents,
          r.dividendTaxCents(3140),
          r.irr,
          r.breakEvenPriceCents,
          maxPrice(r.inputs),
          for (final w in whatIfs(r.inputs)) w.result.netGainCents,
          for (final y in r.years) ...[
            y.interest,
            y.tax,
            y.cashflowAfterTax,
            y.remainingLoan,
          ],
        ];
        expect(all(r), all(before));
      });

      test('revente du terrain : vide, sans chantier, au-delà du prêt', () {
        expect(LandSale.of(b), isNull);
        expect(LandSale.of(b.copyWith(landSaleNetCents: 0)), isNull);
        // Sans chantier : le capital est l'emprunt initial.
        final now = LandSale.of(a.copyWith(landSaleNetCents: 2600000))!;
        expect(now.loan.principalCents, 30000000);
        // Tout le prêt remboursé : plus de mensualité ni d'assurance.
        final all = LandSale.of(a.copyWith(landSaleNetCents: 33000000))!;
        expect((all.repaidCents, all.leftoverCents), (32600000, 400000));
        expect(all.loan.monthlyTotalCents, 0);
        final y = RentabilityResult(a).firstYear;
        final result = RentabilityResult(a, loan: all.loan).firstYear;
        expect(result.cashflowBeforeTax, y.rents - y.charges);
        expect(result.remainingLoan, 0);
        // Moins d'intérêts à déduire : l'impôt est compté.
        expect(result.tax, greaterThan(y.tax));
        expect(
          all.monthlyCashflowCents,
          (result.cashflowAfterTax / 12).round(),
        );
        // Payé comptant : rien à rembourser, tout est récupéré.
        final cash = LandSale.of(
          a.copyWith(downPaymentCents: 40000000, landSaleNetCents: 100),
        )!;
        expect((cash.repaidCents, cash.leftoverCents), (0, 100));
      });

      test('frais de vente hors SCI ; enrichissement négatif sans impôt', () {
        final nu = b.copyWith(regime: TaxRegime.reelFoncier, holdYears: 10);
        final before = RentabilityResult(nu);
        final r = RentabilityResult(
          nu.copyWith(resaleFeesPct: 5, prepaymentPenaltyPct: 3),
        );
        expect(r.resaleTaxCents, 0);
        expect(
          r.netGainCents,
          before.netGainCents - r.resaleFeesCents - r.prepaymentPenaltyCents,
        );
        final loss = RentabilityResult(b.copyWith(resalePriceCents: 1000000));
        expect(loss.netGainCents, isNegative);
        expect(loss.dividendTaxCents(3140), 0);
      });

      test('durée à 0 : les autres champs sont sans effet', () {
        final r = RentabilityResult(
          a.copyWith(
            constructionMonthlyCents: 99900,
            loanDeferral: LoanDeferral.partial,
            drawnSharePct: 10,
          ),
        );
        final base = RentabilityResult(a);
        expect(r.inputs.totalCostCents, a.totalCostCents);
        expect(r.netGainCents, base.netGainCents);
        expect(r.irr, base.irr);
      });

      test('un scénario enregistré avant garde ses résultats', () {
        final old = a.toJson()
          ..removeWhere(
            (k, _) => const {
              'constructionMonths',
              'constructionMonthlyCents',
              'loanDeferral',
              'drawnSharePct',
              'maxLoanCents',
              'resaleFeesPct',
              'prepaymentPenaltyPct',
              'landSaleNetCents',
            }.contains(k),
          );
        final i = RentabilityInputs.fromJson(old);
        expect(i.toJson(), a.toJson());
        expect(i.hasConstruction, isFalse);
        expect(i.drawnSharePct, 75);
      });

      test('déficit du chantier : à l’IS seulement, hors valeur du bien', () {
        final r = RentabilityResult(b);
        final y = r.years.first;
        final deficit =
            b.constructionInterestCents +
            b.constructionInsuranceCents +
            b.constructionFeesCents;
        // Sans impôt jusqu'à la vente : tous les déficits s'y imputent.
        final carried = r.years.fold(
          -deficit,
          (s, y) =>
              s +
              y.rents -
              y.charges -
              y.interest -
              b.loan.monthlyInsuranceCents * 12 -
              y.amortization,
        );
        expect(r.years.last.taxableIncome, carried);
        expect(y.amortization, RentabilityResult(a).firstYear.amortization);
        final nu = b.copyWith(regime: TaxRegime.reelFoncier);
        final n = RentabilityResult(nu).firstYear;
        expect(
          n.taxableIncome,
          n.rents - n.charges - n.interest - nu.loan.monthlyInsuranceCents * 12,
        );
      });

      test('prix estimé : revalorisé depuis l’achat', () {
        final r = RentabilityResult(
          b.copyWith(
            regime: TaxRegime.reelFoncier,
            appreciationPct: 2,
            holdYears: 10,
          ),
        );
        expect(r.resaleCents, 44000000);
        final json = r.inputs.toJson()..['resalePriceCents'] = null;
        final e = RentabilityResult(RentabilityInputs.fromJson(json));
        expect(e.resaleCents, (20000000 * math.pow(1.02, 11.5)).round());
      });
    });

    test('aller-retour JSON des hypothèses', () {
      final i = base.copyWith(
        regime: TaxRegime.lmnpReel,
        notaryFeesCents: 1,
        resalePriceCents: 2,
        resaleAtFirstTax: true,
        constructionMonths: 3,
        constructionMonthlyCents: 4,
        loanDeferral: LoanDeferral.partial,
        drawnSharePct: 60,
        maxLoanCents: 5,
        resaleFeesPct: 6,
        prepaymentPenaltyPct: 7,
        landSaleNetCents: 8,
      );
      expect(RentabilityInputs.fromJson(i.toJson()).toJson(), i.toJson());
      expect(
        RentabilityInputs.fromJson(i.copyWith(clearNotaryFees: true).toJson())
            .notaryFeesCents,
        isNull,
      );
    });
  });
}
