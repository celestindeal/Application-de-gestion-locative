import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/modules/prospection/logic/market.dart';
import 'package:gestion_locative/modules/prospection/logic/study.dart';
import 'package:gestion_locative/modules/prospection/logic/zone.dart';
import 'package:gestion_locative/modules/prospection/models/listing.dart';
import 'package:gestion_locative/modules/prospection/models/market_sales.dart';
import 'package:gestion_locative/modules/prospection/models/study_settings.dart';

Map<String, Object?> _row(
  String id, {
  num? price = 150000,
  String? type = 'Maison',
  num? area = 90,
  String nature = 'Vente',
  String parcel = 'A1',
  String? ground = 'S',
  String? lot,
}) => {
  'id_mutation': id,
  'date_mutation': '2025-03-02',
  'nature_mutation': nature,
  'valeur_fonciere': price,
  'type_local': type,
  'surface_reelle_bati': area,
  'nombre_pieces_principales': 4,
  'id_parcelle': parcel,
  'code_nature_culture': ground,
  'lot1_numero': lot,
};

MarketSale _sale(int monthsAgo, double area, int perSqm, {bool house = true}) =>
    MarketSale(
      date: DateTime(2026, 12 - monthsAgo, 1),
      house: house,
      area: area,
      priceCents: (area * perSqm * 100).round(),
    );

void main() {
  test('DVF : une vente par mutation, un seul logement', () {
    final sales = groupSales([
      // Maison sur sol et jardin : deux lignes, une vente.
      _row('1'),
      _row('1', ground: 'J'),
      _row('1', type: 'Dépendance', area: 0),
      // Deux appartements ensemble, deux maisons identiques, VEFA, local,
      // prix absent, symbolique ou différent : écartés.
      _row('2', type: 'Appartement', lot: '1', area: 40),
      _row('2', type: 'Appartement', lot: '2', area: 45),
      _row('3'),
      _row('3'),
      _row('4', nature: "Vente en l'état futur d'achèvement"),
      _row('5'),
      _row('5', type: 'Local industriel. commercial ou assimilé'),
      _row('6', price: null),
      _row('7', price: 1),
      _row('8'),
      _row('8', price: 90000, parcel: 'B'),
      _row('9', type: 'Appartement', area: 50, price: 100000, lot: '12'),
    ]);
    expect(
      [for (final s in sales) (s.house, s.area, s.priceCents)],
      [(true, 90.0, 15000000), (false, 50.0, 10000000)],
    );
  });

  final now = DateTime(2026, 12, 25);
  final house = Listing(id: 'l', type: ListingType.maison, livingArea: 100);
  ({MarketReference? reference, int count, bool needsNearby}) find(
    List<MarketSale> own, {
    List<MarketSale> near = const [],
    List<String>? nearby,
    Listing? listing,
  }) => marketFor(
    listing ?? house,
    '1',
    {
      '1': MarketSales(cityCode: '1', sales: own, nearby: nearby),
      '2': MarketSales(cityCode: '2', sales: near),
    },
    StudySettings(),
    now,
  );

  test('médiane et quarts, à type et surface proches', () {
    final m = find([
      for (var i = 0; i < 11; i++) _sale(i + 1, 90, 1500 + i * 100),
      _sale(2, 100, 9000, house: false),
      _sale(2, 200, 100),
    ]).reference!;
    expect(
      (m.lowCents, m.medianCents, m.highCents, m.count, m.widened.length),
      (175000, 200000, 225000, 11, 0),
    );
  });

  test('trop peu de ventes : élargir dans l’ordre, et le dire', () {
    final recent = [for (var i = 0; i < 4; i++) _sale(i + 1, 100, 1800)];
    final old = [for (var i = 0; i < 6; i++) _sale(40 + i, 100, 1600)];
    expect(find([...recent, ...old]).reference!.widened, [
      'ventes sur 60 mois',
    ]);
    // Communes voisines pas encore cherchées : à charger, pas de repère.
    final waiting = find(recent);
    expect((waiting.reference, waiting.needsNearby), (null, true));
    expect(find(recent, near: old, nearby: ['2']).reference!.widened, [
      'ventes sur 60 mois',
      'communes à moins de 10 min',
    ]);
    final all = find([
      ...recent,
      for (var i = 0; i < 6; i++) _sale(5, 200, 1200),
    ], nearby: const []).reference!;
    expect(all.widened.last, 'toutes les surfaces');
    final few = find(recent, nearby: const []);
    expect((few.reference, few.count, few.needsNearby), (null, 4, false));
    // Un immeuble ne se compare pas à une maison.
    expect(
      find(
        recent,
        listing: Listing(id: 'i', type: ListingType.immeuble, livingArea: 100),
      ).reference,
      isNull,
    );
  });

  test('contour et phrases d’écart', () {
    const square = [(0.0, 0.0), (2.0, 0.0), (2.0, 2.0), (0.0, 2.0)];
    expect(insideOutline((1, 1), square), isTrue);
    expect(insideOutline((3, 1), square), isFalse);
    expect(gapText(-0.286), endsWith('sous la médiane'));
    expect(gapText(-0.286), startsWith('29'));
    expect(gapText(0.12), endsWith('au-dessus de la médiane'));
  });
}
