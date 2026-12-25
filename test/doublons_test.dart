import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/modules/prospection/logic/listing_merge.dart';
import 'package:gestion_locative/modules/prospection/logic/mail_inbox.dart';
import 'package:gestion_locative/modules/prospection/logic/study.dart';
import 'package:gestion_locative/modules/prospection/logic/zone.dart';
import 'package:gestion_locative/modules/prospection/models/listing.dart';
import 'package:gestion_locative/modules/prospection/models/prospect_settings.dart';
import 'package:gestion_locative/modules/prospection/models/received_mail.dart';
import 'package:gestion_locative/modules/prospection/models/study_settings.dart';

Listing _l(
  String id,
  double area, {
  int price = 16000000,
  double? land,
  String url = '',
  DateTime? at,
  List<String> notSameAs = const [],
  String notes = '',
}) => Listing(
  id: id,
  type: ListingType.maison,
  city: 'Saint-Marc des Bois',
  livingArea: area,
  landArea: land,
  notes: notes,
  notSameAs: notSameAs,
  createdAt: at ?? DateTime(2026, 8),
  prices: [PricePoint(date: at ?? DateTime(2026, 8), priceCents: price)],
  sources: [
    if (url.isNotEmpty)
      ListingSource(
        url: url,
        firstSeen: at ?? DateTime(2026, 8),
        lastSeen: at ?? DateTime(2026, 8),
      ),
  ],
);

void main() {
  test('T9 : même maison sur deux sites, puis baisse de prix', () {
    final a = _l('a', 98, url: 'https://un.example.com/annonce/12345');
    final b = _l(
      'b',
      98.3,
      land: 270,
      url: 'https://deux.example.com/bien/67890',
      at: DateTime(2026, 8, 20),
      notes: 'vu',
    );
    expect(maybeSame(a, b), isTrue);
    final one = mergeListings(a, b);
    expect((one.id, one.livingArea, one.landArea), ('a', 98, 270));
    expect(one.sources, hasLength(2));
    expect(one.prices, hasLength(1));
    expect(one.createdAt, DateTime(2026, 8));
    expect(one.notes, 'vu');
    final cheaper = one.withValues({
      'priceCents': 12900000,
    }, now: DateTime(2026, 12, 1));
    expect(cheaper.prices, hasLength(2));
    expect(priceTrend(cheaper.prices), startsWith('−19'));
    expect(priceTrend(cheaper.prices), endsWith('en 4 mois, 1 baisse'));
    expect(priceTrend(one.prices), isNull);
  });

  test('jamais de rapprochement sans preuve', () {
    final a = _l('a', 98, land: 270);
    expect(maybeSame(a, _l('b', 98, land: 300)), isFalse);
    expect(maybeSame(a, _l('b', 102)), isFalse);
    expect(maybeSame(a, _l('b', 98, price: 17000000)), isFalse);
    expect(maybeSame(a, _l('b', 98, notSameAs: ['a'])), isFalse);
    // Surface ou prix inconnu : on ne suppose rien.
    final bare = Listing(id: 'c', type: ListingType.maison, city: a.city);
    expect(maybeSame(a, bare), isFalse);
    // Même lien : même annonce, même sans surface.
    final link = _l('d', 98, url: 'https://x.example.com/annonce/1234567');
    expect(
      sameSource(
        link,
        _l('e', 50, url: 'https://www.x.example.com/annonce/1234567?utm=mail'),
      ),
      isTrue,
    );
  });

  test('signal : baisse sous le prix max, bien noté', () {
    final now = DateTime(2026, 12, 25);
    String? signal(List<PricePoint> prices, {DateTime? at}) => signalOf(
      ListingAnalysis(
        Listing(
          id: 'l',
          type: ListingType.maison,
          stage: ListingStage.aCreuser,
          livingArea: 70,
          condition: ListingCondition.bon,
          prices: prices,
          study: const ListingStudy(rentCentsPerSqm: 1000),
        ),
        StudyContext(settings: StudySettings()),
        Zone(ProspectSettings(), null),
      ),
      at ?? now,
    );
    PricePoint p(int month, int euros) =>
        PricePoint(date: DateTime(2026, month, 20), priceCents: euros * 100);
    // 700 € de loyer, bien en bon état : prix max sous 70 000 €.
    expect(signal([p(10, 90000), p(12, 50000)]), contains('prix max'));
    expect(signal([p(10, 90000), p(12, 85000)]), isNull);
    expect(signal([p(8, 90000), p(9, 50000)]), isNull);
  });

  test('mails : site, texte lisible, sites silencieux', () {
    ReceivedMail mail(String from, DateTime at) => ReceivedMail(
      id: from,
      from: from,
      text: 'Maison\n→ https://suivi.example.com/x\n120 000 €',
      receivedAt: at,
    );
    final now = DateTime(2026, 12, 25);
    final known = mail(
      'Alertes <no-reply@mail.leboncoin.fr>',
      DateTime(2026, 12, 10),
    );
    final other = mail('ami@example.com', DateTime(2026, 11));
    expect(mailSite(known), 'Leboncoin');
    expect(mailSite(other), '');
    expect(readableMail(known), 'Maison\n120 000 €');
    expect(silentSites([known, other], now).single, (
      site: 'Leboncoin',
      days: 15,
    ));
    expect(silentSites([known], DateTime(2026, 12, 15)), isEmpty);
  });
}
