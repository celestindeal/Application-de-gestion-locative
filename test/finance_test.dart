import 'package:flutter_test/flutter_test.dart';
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

    test('aller-retour JSON des hypothèses', () {
      final i = base.copyWith(
        regime: TaxRegime.lmnpReel,
        notaryFeesCents: 1,
        resalePriceCents: 2,
        resaleAtFirstTax: true,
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
