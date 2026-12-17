import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/modules/location/letting.dart';
import 'package:gestion_locative/modules/location/models/lease.dart';
import 'package:gestion_locative/modules/patrimoine/models/building.dart';
import 'package:gestion_locative/modules/patrimoine/models/property.dart';

void main() {
  final today = DateTime(2026, 12, 17);
  final loue = Building(id: 'b1', name: 'Hello', companyId: 'c');
  final chantier = Building(
    id: 'b2',
    name: 'Chantier',
    companyId: 'c',
    status: BuildingStatus.travaux,
  );
  Property lot(String id, String b) =>
      Property(id: id, name: id, buildingId: b);
  Lease bail(String lot, DateTime start, [DateTime? end]) => Lease(
    id: '$lot-${start.toIso8601String()}',
    propertyId: lot,
    tenantIds: const ['t'],
    startDate: start,
    endDate: end,
    rentCents: 50000,
  );

  List<LettingItem> run(List<Property> lots, List<Lease> leases) =>
      lettingPriorities(
        buildings: [loue, chantier],
        lots: lots,
        leases: leases,
        today: today,
      );

  test('lot rendu le 15 : vide, à louer', () {
    final r = run(
      [lot('marengo', 'b1')],
      [bail('marengo', DateTime(2024, 1, 1), DateTime(2026, 12, 15))],
    );
    expect(r.single.need, LettingNeed.vacant);
    expect(r.single.relet, isFalse);
    expect(r.single.endDate, DateTime(2026, 12, 15));
  });

  test('lot vide d\'un immeuble en travaux : ignoré', () {
    expect(run([lot('x', 'b2')], const []), isEmpty);
  });

  test('bail en cours sans fin, ou fin lointaine : rien', () {
    expect(
      run(
        [lot('a', 'b1'), lot('b', 'b1')],
        [
          bail('a', DateTime(2025, 1, 1)),
          bail('b', DateTime(2025, 1, 1), DateTime(2027, 3, 31)),
        ],
      ),
      isEmpty,
    );
  });

  test('dédit : fin dans le mois signalée, sauf si reloué', () {
    final lots = [lot('a', 'b1'), lot('b', 'b1')];
    final leases = [
      bail('a', DateTime(2025, 1, 1), DateTime(2027, 1, 10)),
      bail('b', DateTime(2025, 1, 1), DateTime(2027, 1, 10)),
      bail('b', DateTime(2027, 1, 11)),
    ];
    final r = run(lots, leases);
    expect(r.single.lot.id, 'a');
    expect(r.single.need, LettingNeed.ending);
    // Juste au-delà d'un mois : pas encore.
    expect(
      run(
        [lot('a', 'b1')],
        [bail('a', DateTime(2025, 1, 1), DateTime(2027, 1, 18))],
      ),
      isEmpty,
    );
  });

  test('ordre : vides, puis vides reloués, puis fins de bail', () {
    final r = run(
      [lot('fin', 'b1'), lot('reloue', 'b1'), lot('vide', 'b1')],
      [
        bail('fin', DateTime(2025, 1, 1), DateTime(2026, 12, 31)),
        bail('reloue', DateTime(2025, 1, 1), DateTime(2026, 11, 30)),
        bail('reloue', DateTime(2027, 1, 1)),
      ],
    );
    expect(r.map((i) => i.lot.id), ['vide', 'reloue', 'fin']);
    expect(r[1].relet, isTrue);
  });
}
