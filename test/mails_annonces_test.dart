import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/data/providers.dart';
import 'package:gestion_locative/modules/prospection/listing_providers.dart';
import 'package:gestion_locative/modules/prospection/logic/listing_text.dart';
import 'package:gestion_locative/modules/prospection/logic/mail_inbox.dart';
import 'package:gestion_locative/modules/prospection/logic/mail_reader.dart';
import 'package:gestion_locative/modules/prospection/mail_importer.dart';
import 'package:gestion_locative/modules/prospection/models/listing.dart';
import 'package:gestion_locative/modules/prospection/models/received_mail.dart';
import 'package:sembast/sembast_memory.dart';

/// Même présentation que les vrais mails, avec des biens inventés.
String _card(int id, String price, List<String> lines) {
  final link =
      '→ https://www.leboncoin.fr/vi/$id.htm#at_medium=email&at_campaign=x';
  return [link, '', price, ...lines, '', "Voir l'annonce", link].join('\n');
}

ReceivedMail _lbc(
  String id,
  List<String> cards, {
  int? announced,
  String? subject,
  DateTime? at,
}) => ReceivedMail(
  id: id,
  from: 'leboncoin <alerte@recherche.leboncoin.fr>',
  subject:
      subject ??
      '${announced ?? cards.length} nouveaux biens à vendre à Aigremont (99101)',
  text: [
    '→ https://www.leboncoin.fr',
    'Bonjour,',
    ...cards,
    'Voir toutes les nouvelles annonces',
    '→ https://www.leboncoin.fr/my-searches/abc/#at_medium=email',
    "désactiver l'alerte",
    '→ https://www.leboncoin.fr/my-searches/',
  ].join('\n'),
  receivedAt: at ?? DateTime(2026, 12, 20, 6),
);

final _house = _card(3000000001, '180 000 € 1 104 €/m² Pro', [
  'Maison · 5 pièces · 163 m²',
  'Terrain : 269m² · Piscine',
  'Aigremont 99101',
]);

ReceivedMail _jinka(String body, {int announced = 3}) => ReceivedMail(
  id: 'jinka',
  from: 'Jinka <contact@jinka.fr>',
  subject: '$announced nouvelles annonces sur votre alerte',
  text:
      'Depuis le 24/12, votre alerte « Test » a reçu $announced nouvelles '
      'annonces.\n→ https://suivi.example.com/photo\n$body\n'
      '2 autres annonces à découvrir\n→ https://suivi.example.com/tout',
  receivedAt: DateTime(2026, 12, 21, 6),
);

void main() {
  group('Lecteurs', () {
    test('Leboncoin : maison, terrain, bien « Autre »', () {
      final r = readMail(
        _lbc('m', [
          _house,
          _card(3000000002, '89 000 € 103 €/m² Pro', [
            'Terrain',
            'Terrain : 860m²',
            'Fontbelle 99102',
          ]),
          _card(3000000003, '250 000 € 1 000 €/m²', [
            'Autre · 10 pièces · 250 m²',
            'Vieille Ville - Halles',
            'Grandville 99104',
          ]),
        ], announced: 5),
      );
      expect(r.others, 2);
      expect(r.moreUrl, contains('/my-searches/abc'));
      final [house, land, other] = r.listings;
      expect(house.url, 'https://www.leboncoin.fr/vi/3000000001.htm');
      expect(house.values, {
        'type': 'maison',
        'priceCents': 18000000,
        'livingArea': 163.0,
        'landArea': 269.0,
        'rooms': 5,
        'city': 'Aigremont',
        'postalCode': '99101',
      });
      expect(house.details, 'Piscine');
      expect((land.livingArea, land.landArea), (null, 860.0));
      // Le mail ne dit pas « immeuble » : le type reste inconnu.
      expect(other.type, ListingType.inconnu);
      expect(other.values.containsKey('type'), isFalse);
      expect(other.details, 'Vieille Ville - Halles');
    });

    test('au moindre doute, l’annonce n’est pas lue', () {
      MailReading one(String price, List<String> lines, {String? subject}) =>
          readMail(
            _lbc('m', [_card(3000000009, price, lines)], subject: subject),
          );
      const lines = ['Maison · 5 pièces · 163 m²', 'Aigremont 99101'];
      expect(one('180 000 € 1 104 €/m²', lines).listings, hasLength(1));
      // Prix au m² incohérent, commune absente, type jamais vu.
      expect(one('180 000 € 2 000 €/m²', lines).others, 1);
      expect(one('180 000 €', ['Maison · 163 m²', 'Aigremont']).others, 1);
      expect(one('180 000 €', ['Péniche · 60 m²', lines[1]]).others, 1);
      // Location : rien n'est lu.
      final rent = one(
        '650 €',
        lines,
        subject: '1 nouveau bien à louer à Aigremont (99101)',
      );
      expect((rent.listings.length, rent.others), (0, 0));
      expect(
        readMail(ReceivedMail(id: 'x', from: 'a@example.com', text: _house))
            .listings,
        isEmpty,
      );
    });

    test('vendeur suivi : un bien, pas une moto', () {
      ReceivedMail mail(String title, String price) => _lbc('m', [
        [
          '→ https://www.leboncoin.fr/vi/3000000005.htm/',
          title,
          '→ https://www.leboncoin.fr/vi/3000000005.htm/',
          price,
        ].join('\n'),
      ], subject: 'Nouvelle annonce de Agence');
      final l = readMail(
        mail(
          'Vente | Maison de village | 4p | 3ch | 82.80 m² | Fontbelle | Balcon',
          '157500 €',
        ),
        knownCity: (c) => c == 'Fontbelle',
      ).listings.single;
      expect(
        (l.type, l.livingArea, l.rooms, l.city, l.priceCents),
        (ListingType.maison, 82.8, 4, 'Fontbelle', 15750000),
      );
      // Commune inconnue : elle reste vide.
      expect(
        readMail(mail('Maison 7 pièces 141 m²', '270000 €'))
            .listings
            .single
            .city,
        '',
      );
      expect(
        readMail(mail('Moto ancienne 125cm3', '6150 €')).listings,
        isEmpty,
      );
    });

    test('Jinka : surface, prix, pièces ; le reste est compté', () {
      final r = readMail(
        _jinka(
          'Fontbelle - 90m² - 4p.\n2 667 € / m² - Fontbelle - Agence\n'
          '240 000 €\n→ https://suivi.example.com/ls?u=1\n'
          'Aigremont - 60m² - 2p.\n30 € / m² - Agence\n'
          '1 800 €\n→ https://suivi.example.com/ls?u=2',
        ),
      );
      expect(r.listings.single.values, {
        'priceCents': 24000000,
        'livingArea': 90.0,
        'rooms': 4,
        'city': 'Fontbelle',
      });
      expect(r.others, 2);
      expect(r.moreUrl, 'https://suivi.example.com/tout');
    });
  });

  test('les deux adresses Leboncoin d’une annonce sont la même', () {
    const mail = 'https://www.leboncoin.fr/vi/3000000001.htm';
    const site = 'https://www.leboncoin.fr/ad/ventes_immobilieres/3000000001';
    expect(sameLink(mail, site), isTrue);
    expect(sameLink(mail, site.replaceFirst('0001', '0002')), isFalse);
  });

  test('un site qui change de présentation est signalé', () {
    ReceivedMail m(int day, {List<String> ids = const []}) => ReceivedMail(
      id: '$day',
      from: 'alerte@recherche.leboncoin.fr',
      subject: '2 nouveaux biens à vendre à Aigremont',
      readerVersion: 1,
      listingIds: ids,
      receivedAt: DateTime(2026, 12, day),
    );
    expect(unreadableSites([m(1), m(2)]), isEmpty);
    expect(
      unreadableSites([
        m(1, ids: ['a']),
        m(2),
        m(3),
        m(4),
      ]),
      ['Leboncoin'],
    );
    expect(
      unreadableSites([
        m(1),
        m(2),
        m(3),
        m(4, ids: ['a']),
      ]),
      isEmpty,
    );
  });

  group('Enregistrement', () {
    late ProviderContainer c;
    var n = 0;
    setUp(() async {
      final db = await newDatabaseFactoryMemory().openDatabase('mails${n++}');
      c = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      addTearDown(c.dispose);
    });
    Future<int> receive(ReceivedMail m) async {
      await c.read(receivedMailRepositoryProvider).save(m);
      return c.read(mailImporterProvider).run();
    }

    Future<List<Listing>> all() => c.read(listingRepositoryProvider).getAll();

    test('créée une fois, puis mise à jour par le mail suivant', () async {
      expect(await receive(_lbc('m1', [_house])), 1);
      final first = (await all()).single;
      expect(first.origins['priceCents'], ValueOrigin.annonce);
      expect(first.missing, ['texte de l’annonce']);
      final m1 = await c.read(receivedMailRepositoryProvider).getById('m1');
      expect(m1!.handled, isTrue);
      expect(m1.listingIds, [first.id]);
      // Relancer ne change rien.
      expect(await c.read(mailImporterProvider).run(), 0);

      // L'utilisateur corrige la surface et écarte l'annonce.
      await c
          .read(listingRepositoryProvider)
          .save(
            first.withValues({
              'livingArea': 150.0,
              'stage': 'ecartee',
            }, origin: ValueOrigin.utilisateur),
          );
      final cheaper = _house.replaceFirst('180 000 € 1 104', '163 000 € 1 000');
      expect(
        await receive(_lbc('m2', [cheaper], at: DateTime(2026, 12, 28, 6))),
        0,
      );
      final after = (await all()).single;
      expect(after.livingArea, 150);
      expect(after.stage, ListingStage.ecartee);
      expect(after.prices.map((p) => p.priceCents), [18000000, 16300000]);
      expect(after.sources.single.lastSeen, DateTime(2026, 12, 28, 6));
    });

    test('un mail plus ancien ne change pas le prix', () async {
      await receive(_lbc('m2', [_house], at: DateTime(2026, 12, 28)));
      final old = _house.replaceFirst('180 000 € 1 104', '200 000 € 1 227');
      await receive(_lbc('m1', [old], at: DateTime(2026, 12, 20)));
      expect((await all()).single.priceCents, 18000000);
    });

    test('une annonce collée à la main est reconnue', () async {
      await c
          .read(listingRepositoryProvider)
          .save(
            Listing(
              id: 'main',
              sources: [
                ListingSource(
                  url: 'https://www.leboncoin.fr/ad/ventes_immobilieres/3000000001',
                  site: 'Leboncoin',
                  text: 'Belle maison',
                  firstSeen: DateTime(2026, 12),
                  lastSeen: DateTime(2026, 12),
                ),
              ],
            ),
          );
      expect(await receive(_lbc('m1', [_house])), 0);
      final l = (await all()).single;
      expect((l.id, l.priceCents, l.hasText), ('main', 18000000, true));
    });

    test(
      'annonces non détaillées ou illisibles : le mail reste à lire',
      () async {
        await receive(_lbc('m1', [_house], announced: 4));
        final m = await c.read(receivedMailRepositoryProvider).getById('m1');
        expect((m!.handled, m.others), (false, 3));
        expect(mailOutcome(m), '1 annonce reprise, 3 à voir sur le site');
        await receive(
          ReceivedMail(id: 'autre', from: 'a@example.com', text: 'Bonjour'),
        );
        final other = await c
            .read(receivedMailRepositoryProvider)
            .getById('autre');
        expect((other!.handled, other.listingIds.length), (false, 0));
      },
    );
  });
}
