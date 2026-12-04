import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/modules/acquisition/models/acquisition.dart';
import 'package:gestion_locative/modules/financement/models/loan.dart';

void main() {
  group('Emprunt réel', () {
    final loan = Loan(
      id: 'l',
      label: 'Prêt',
      principalCents: 12000000,
      annualRatePct: 3,
      years: 10,
      startDate: DateTime(2026, 3, 5),
    );

    test('échéances passées à une date', () {
      expect(loan.paymentsMadeAt(DateTime(2026, 3, 4)), 0);
      expect(loan.paymentsMadeAt(DateTime(2026, 3, 5)), 1);
      expect(loan.paymentsMadeAt(DateTime(2026, 4, 4)), 1);
      expect(loan.paymentsMadeAt(DateTime(2027, 3, 5)), 13);
      expect(loan.paymentsMadeAt(DateTime(2040)), 120);
    });

    test('capital restant dû et fin du prêt', () {
      expect(loan.remainingAt(DateTime(2026)), 12000000);
      expect(loan.remainingAt(DateTime(2027, 3, 5)), lessThan(12000000));
      expect(loan.remainingAt(DateTime(2040)), 0);
      expect(loan.endDate, DateTime(2036, 2, 5));
      expect(loan.isRepaidAt(DateTime(2036, 2, 5)), isTrue);
    });
  });

  group('Acquisition', () {
    test('jalons complétés dans l\'ordre, même si le JSON en manque', () {
      final a = Acquisition.fromJson({
        'id': 'a',
        'buildingId': 'b',
        'steps': [
          {'kind': 'acte', 'doneDate': '2026-06-01'},
          {'kind': 'inconnu'},
        ],
      });
      expect(a.steps.map((s) => s.kind), AcquisitionStepKind.values);
      expect(a.completed, isTrue);
      expect(a.doneCount, 1);
      expect(a.nextStep, isNull, reason: 'acte signé : achat terminé');
    });

    test('dates usuelles déduites du compromis', () {
      final a = Acquisition(id: 'a', buildingId: 'b').withStep(
        AcquisitionStep(
          kind: AcquisitionStepKind.compromis,
          doneDate: DateTime(2026, 1, 10),
        ),
      );
      expect(
        a.expectedDate(AcquisitionStepKind.retractation),
        DateTime(2026, 1, 20),
      );
      expect(a.expectedDate(AcquisitionStepKind.acte), DateTime(2026, 4, 10));
      final planned = a.withStep(
        a
            .step(AcquisitionStepKind.acte)
            .copyWith(plannedDate: DateTime(2026, 5, 2)),
      );
      expect(
        planned.expectedDate(AcquisitionStepKind.acte),
        DateTime(2026, 5, 2),
      );
    });
  });
}
