import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/domain/finance/cost_basis.dart';
import 'package:gestion_locative/modules/charges/annual_analysis.dart';
import 'package:gestion_locative/modules/charges/models/charge.dart';
import 'package:gestion_locative/modules/financement/models/loan.dart';
import 'package:gestion_locative/modules/location/models/lease.dart';
import 'package:gestion_locative/modules/location/models/rent_payment.dart';

RentPayment _pay(int year, int month, int cents) => RentPayment(
  id: 'p$year-$month',
  leaseId: 'l',
  propertyId: 'lot',
  year: year,
  month: month,
  rentCents: cents,
  chargesCents: 0,
  paidCents: cents,
  paymentDate: DateTime(year, month, 5),
  receiptNumber: '',
);

Charge _charge(ChargeCategory c, int cents, DateTime date, {String? lot}) =>
    Charge(
      id: '${c.name}-${date.year}-$lot',
      buildingId: 'b',
      propertyId: lot,
      category: c,
      amountCents: cents,
      date: date,
    );

void main() {
  test('bilan annuel : charges, emprunt, impôts et cash-flow', () {
    final loan = Loan(
      id: 'e',
      label: 'Prêt',
      principalCents: 12000000,
      annualRatePct: 0,
      years: 10,
      startDate: DateTime(2025, 1, 10),
    );
    final a = AnnualAnalysis.compute(
      year: 2026,
      // 10 mois payés sur 12 à 800 €.
      payments: [
        for (var m = 1; m <= 10; m++) _pay(2026, m, 80000),
        _pay(2025, 12, 80000),
      ],
      leases: [
        Lease(
          id: 'l',
          propertyId: 'lot',
          tenantIds: const [],
          startDate: DateTime(2024, 1, 1),
          rentCents: 80000,
        ),
      ],
      charges: [
        _charge(ChargeCategory.taxeFonciere, 90000, DateTime(2026, 10, 15)),
        _charge(ChargeCategory.copropriete, 120000, DateTime(2026, 4, 1)),
        _charge(ChargeCategory.impot, 50000, DateTime(2026, 9, 15)),
        // Autre année : ignorée.
        _charge(ChargeCategory.copropriete, 999900, DateTime(2025, 4, 1)),
      ],
      loans: [loan],
      cost: const CostBasis(purchaseCents: 16000000),
    );
    expect(a.rentsCents, 800000);
    expect(a.expectedRentsCents, 960000);
    expect(a.unpaidCents, 160000);
    expect(a.chargesCents, 260000);
    expect(a.taxCents, 50000);
    expect(a.operatingChargesCents, 210000);
    // Prêt à 0 % : 1 000 € de capital par mois.
    expect(a.loanPrincipalCents, 1200000);
    expect(a.loanInterestCents, 0);
    expect(a.netOperatingCents, 590000);
    expect(a.cashflowBeforeTaxCents, 590000 - 1200000);
    expect(a.cashflowCents, 590000 - 1200000 - 50000);
    expect(a.netYield, closeTo(5900 / 160000, 1e-9));
    expect(a.grossYield, closeTo(8000 / 160000, 1e-9));
  });

  test("loyer attendu : prorata le mois d'entrée et de sortie", () {
    final a = AnnualAnalysis.compute(
      year: 2026,
      leases: [
        Lease(
          id: 'l',
          propertyId: 'lot',
          tenantIds: const [],
          startDate: DateTime(2026, 9, 16),
          endDate: DateTime(2026, 11, 15),
          rentCents: 60000,
        ),
      ],
    );
    expect(a.expectedRentsCents, 30000 + 60000 + 30000);
  });

  test('bilan d\'un lot : charges propres + quote-part des communes', () {
    final charges = [
      _charge(ChargeCategory.copropriete, 100000, DateTime(2026, 3, 1)),
      _charge(ChargeCategory.entretien, 30000, DateTime(2026, 5, 1), lot: 'a'),
    ];
    final a = AnnualAnalysis.compute(
      year: 2026,
      charges: charges.where((c) => c.propertyId == 'a'),
      sharedCharges: charges.where((c) => c.propertyId == null),
      share: 0.4,
    );
    expect(a.charges[ChargeCategory.copropriete], 40000);
    expect(a.charges[ChargeCategory.entretien], 30000);
    expect(a.netYield, isNull);
    expect(a.isEmpty, isFalse);
  });

  test("reprise d'une charge sur l'année suivante", () {
    final c = _charge(ChargeCategory.assurance, 25000, DateTime(2025, 2, 28));
    final n = c.nextYear('x');
    expect(n.id, 'x');
    expect(n.date, DateTime(2026, 2, 28));
    expect(n.amountCents, 25000);
    expect(n.category, ChargeCategory.assurance);
  });
}
