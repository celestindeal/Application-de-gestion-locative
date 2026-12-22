import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/domain/compta/lmnp_tax.dart';

// Données fictives, en centimes.
AssetCharge _charge(int cents, {bool premises = true, String place = 'b'}) => (
  assetId: '$place$premises',
  buildingId: place,
  cents: cents,
  premises: premises,
);

void main() {
  const base = LmnpInput(
    year: 2026,
    incomeCents: 1000000,
    chargesCents: 700000,
  );

  test('l’amortissement ne crée pas de déficit, le reste est reporté', () {
    final r = computeLmnp(
      LmnpInput(
        year: 2026,
        incomeCents: 1000000,
        chargesCents: 700000,
        assets: [_charge(400000)],
      ),
    );
    expect(r.deductedCents, 300000);
    expect(r.taxableCents, 0);
    expect(r.newDeficitCents, 0);
    expect(stockTotal(r.deferred), 100000);
    expect(r.bookResultCents, -100000);
  });

  test('frais généraux hors limite : déficit, moins de report', () {
    final i = LmnpInput(
      year: 2026,
      incomeCents: 1000000,
      chargesCents: 700000,
      generalCents: 50000,
      generalInLimit: false,
      assets: [_charge(400000)],
    );
    final r = computeLmnp(i);
    expect(r.deductedCents, 350000);
    expect(r.newDeficitCents, 50000);
    expect(r.newDeferredCents, 50000);
  });

  test('ordre d’imputation : reports puis déficits, ou l’inverse', () {
    final i = base.copyWith(
      deferred: const [TaxStock(year: 2025, cents: 200000)],
      deficits: const [
        TaxStock(year: 2025, cents: 80000),
        TaxStock(year: 2024, cents: 70000),
      ],
    );
    final a = computeLmnp(i);
    expect((a.usedDeferredCents, a.usedDeficitCents), (200000, 100000));
    // Du plus ancien au plus récent.
    expect(a.deficits.single.year, 2025);
    expect(a.deficits.single.cents, 50000);
    final b = computeLmnp(i.copyWith(deficitsFirst: true));
    expect((b.usedDeferredCents, b.usedDeficitCents), (150000, 150000));
    expect(b.taxableCents, 0);
  });

  test('un déficit sert dix ans', () {
    LmnpResult at(int origin) => computeLmnp(
      base.copyWith(deficits: [TaxStock(year: origin, cents: 1000)]),
    );
    expect(at(2016).usedDeficitCents, 1000);
    expect(at(2015).usedDeficitCents, 0);
    expect(at(2015).expiredCents, 1000);
  });

  test('règles annoncées pour 2027 : 2,5 %, excédent perdu', () {
    final r = computeLmnp(
      LmnpInput(
        year: 2027,
        incomeCents: 1000000,
        chargesCents: 500000,
        assets: [_charge(400000), _charge(50000, premises: false)],
        premisesBaseCents: 10000000,
        deferred: const [TaxStock(year: 2026, cents: 500000)],
      ),
    );
    expect(r.pendingRules, isTrue);
    expect(r.deductedCents, 300000);
    expect(r.lostCents, 150000);
    expect(r.usedDeferredCents, 200000);
    expect(r.taxableCents, 0);
    expect(stockTotal(r.deferred), 300000);
    final late = computeLmnp(
      const LmnpInput(
        year: 2037,
        incomeCents: 1000,
        chargesCents: 0,
        deferred: [TaxStock(year: 2026, cents: 500)],
      ),
    );
    expect((late.usedDeferredCents, late.expiredCents), (0, 500));
  });

  test('T12 : plafond du foyer partagé au prorata', () {
    expect(premisesAllowance(9999999, 30000000, 2027), 750000);
    expect(premisesAllowance(9999999, 20000000, 2027), 500000);
    expect(shareHouseholdCap([750000, 500000], 2027), [600000, 400000]);
    expect(shareHouseholdCap([750000, 500000], 2026), [750000, 500000]);
  });

  test('part écartée répartie selon l’excédent de chaque bien', () {
    final r = computeLmnp(
      LmnpInput(
        year: 2026,
        incomeCents: 1000000,
        chargesCents: 700000,
        assets: [
          _charge(300000, place: 'a'),
          _charge(300000, place: 'b'),
        ],
        surplus: const {'a': 200000, 'b': 100000},
      ),
    );
    final s = {for (final x in r.shares) x.assetId: x};
    expect(s['atrue']!.deferredCents, 200000);
    expect(s['btrue']!.deferredCents, 100000);
    expect(s['btrue']!.deductedCents, 200000);
    // Un bien qui couvre son amortissement n'est pas concerné.
    final uneven = computeLmnp(
      LmnpInput(
        year: 2026,
        incomeCents: 1000000,
        chargesCents: 700000,
        assets: [
          _charge(50000, place: 'a'),
          _charge(400000, place: 'b'),
        ],
        surplus: const {'a': 290000, 'b': 10000},
      ),
    );
    expect(uneven.shares.first.deductedCents, 50000);
    expect(
      uneven.shares.fold(0, (t, x) => t + x.deductedCents),
      uneven.deductedCents,
    );
  });

  test('aller-retour JSON du résultat', () {
    final r = computeLmnp(
      base.copyWith(deficits: const [TaxStock(year: 2024, cents: 7)]),
    );
    expect(LmnpResult.fromJson(r.toJson()).toJson(), r.toJson());
  });
}
