import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/modules/prospection/logic/listing_reader.dart';
import 'package:gestion_locative/modules/prospection/models/listing.dart';

Listing _read(String text) => withReading(
  Listing(
    id: 'l',
    sources: [
      ListingSource(
        text: text,
        firstSeen: DateTime(2026),
        lastSeen: DateTime(2026),
      ),
    ],
  ),
);

List<(String, double?)> _spaces(Listing l) => [
  for (final s in l.spaces) (s.type, s.surface),
];
Set<String> _types(List<ListingClue> c) => {for (final x in c) x.type};

void main() {
  group('T2 : pièges de lecture', () {
    test('« Aucun travaux à prévoir »', () {
      expect(_read('Aucun travaux à prévoir').condition, ListingCondition.bon);
    });
    test('« Maison rénovée en 1985, travaux à prévoir »', () {
      final l = _read('Maison rénovée en 1985, travaux à prévoir');
      expect(l.condition, ListingCondition.aRenover);
      expect(l.year, isNull);
    });
    test('« Toiture refaite, intérieur à rénover »', () {
      final l = _read('Toiture refaite, intérieur à rénover');
      expect(l.condition, ListingCondition.aRenover);
      expect(_types(l.worksClues), {'toiture_refaite'});
    });
    test('« Maison de 70 m² avec dépendance de 50 m² »', () {
      final l = _read('Maison de 70 m² avec dépendance de 50 m²');
      expect(l.livingArea, 70);
      expect(_spaces(l), [('dependance', 50.0)]);
      expect(l.type, ListingType.maison);
    });
    test('« Sans garage ni cave »', () {
      expect(_read('Sans garage ni cave').spaces, isEmpty);
    });
    test('« Grange attenante »', () {
      expect(_spaces(_read('Grange attenante')), [('grange', null)]);
    });
    test('« Terrain de 270 m², 4 pièces, 98,30 m² »', () {
      final l = _read('Terrain de 270 m², 4 pièces, 98,30 m²');
      expect((l.livingArea, l.landArea, l.rooms), (98.3, 270, 4));
    });
    test('« Proche garage automobile »', () {
      expect(_read('Proche garage automobile').spaces, isEmpty);
    });
  });

  test('annonce complète', () {
    final l = _read(
      'Maison de village de 98,3 m2 habitables sur 3 niveaux, construite en '
      '1920. Séjour de 32 m², cuisine 12 m², deux chambres. Combles aménagés '
      'de 25 m². Cave de 30 m² (hauteur 1,60 m). Garage. Entrée indépendante '
      'au rez-de-chaussée, escalier extérieur. Terrain 1 200 m². '
      'Électricité à refaire, chauffage au fioul, assainissement individuel. '
      'DPE : F, GES : C. Taxe foncière : 850 €. Prix : 160 000 € honoraires '
      'charge vendeur. Servitude de passage.',
    );
    expect((l.livingArea, l.landArea, l.levels, l.year), (98.3, 1200, 3, 1920));
    expect(_spaces(l), [('combles', 25.0), ('cave', 30.0), ('garage', null)]);
    expect(l.spaces[0].inLiving, isNull);
    expect(l.spaces[1].height, 1.6);
    expect(
      _types(l.divisionClues),
      containsAll(['entrees_independantes', 'escalier_exterieur', 'niveaux']),
    );
    expect(_types(l.worksClues), {
      'electricite_a_refaire',
      'fioul',
      'assainissement_individuel',
    });
    expect(_types(l.alerts), {'servitude'});
    expect((l.dpe, l.ges), ('F', 'C'));
    expect((l.propertyTaxCents, l.priceCents), (85000, 16000000));
    expect(l.spaces[1].excerpt, contains('Cave de 30 m²'));
  });

  test('une hauteur ne vaut que pour son espace', () {
    final l = _read(
      'Combles de 40 m², garage de 25 m², cave de 20 m² (hauteur 1,60 m). '
      'Sous-sol. Séjour avec 2,50 m sous plafond.',
    );
    expect(
      [for (final s in l.spaces) (s.type, s.height)],
      [('combles', null), ('garage', null), ('cave', 1.6), ('sous_sol', null)],
    );
  });

  test('autres formulations', () {
    final a = _read(
      'Immeuble de rapport comprenant trois appartements, loués 1 250 € par '
      'mois. Mise à prix 45 000 €. Local commercial 40 m² au rez-de-chaussée.',
    );
    expect(a.type, ListingType.immeuble);
    expect(a.currentRentCents, 125000);
    expect(a.priceCents, 4500000);
    expect(_types(a.alerts), {'encheres'});
    expect(_spaces(a), [('atelier', 40.0)]);
    expect(_types(a.divisionClues), {'immeuble', 'plusieurs_logements'});

    final b = _read(
      'Appartement T3 de 62 m² dans un immeuble en copropriété, 1.250 €/m². '
      'Pas de garage. 50 m² de grenier. À deux pas des commerces.',
    );
    expect(b.type, ListingType.appartement);
    expect((b.livingArea, b.rooms, b.coOwnership), (62, 3, true));
    expect(b.divisionClues, isEmpty);
    expect(_spaces(b), [('combles', 50.0)]);
    expect(b.priceCents, isNull);

    final c = _read('Corps de ferme à réhabiliter, 300 m² de terrain.');
    expect(c.condition, ListingCondition.grosTravaux);
    expect((c.livingArea, c.landArea), (null, 300));
  });

  test('une valeur connue reste, un élément retiré ne revient pas', () {
    final l = Listing(
      id: 'l',
      livingArea: 72,
      removedFindings: const ['espace:garage'],
      sources: [
        ListingSource(
          text: 'Maison 70 m², garage, grange',
          firstSeen: DateTime(2026),
          lastSeen: DateTime(2026),
        ),
      ],
    );
    final once = withReading(l);
    expect(once.livingArea, 72);
    expect(_spaces(once), [('grange', null)]);
    expect(withReading(once).toJson(), once.toJson());
  });

  test('dictionnaire modifié', () {
    final l = readListing(
      'Belle chèvrerie de 60 m²',
      dictionary: {
        'espace:grange': ['chèvrerie'],
      },
    );
    expect((l.values['spaces']! as List).single['surface'], 60);
  });
}
