import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/modules/prospection/logic/listing_compare.dart';
import 'package:gestion_locative/modules/prospection/logic/study.dart';
import 'package:gestion_locative/modules/prospection/logic/visit_prep.dart';
import 'package:gestion_locative/modules/prospection/logic/zone.dart';
import 'package:gestion_locative/modules/prospection/models/listing.dart';
import 'package:gestion_locative/modules/prospection/models/prospect_settings.dart';
import 'package:gestion_locative/modules/prospection/models/study_settings.dart';
import 'package:intl/date_symbol_data_local.dart';

ListingAnalysis _a(Listing l) => ListingAnalysis(
  l,
  StudyContext(settings: StudySettings()),
  Zone(ProspectSettings(), null),
);

Listing _known(
  String id, {
  int price = 5000000,
  double area = 100,
  ListingStage stage = ListingStage.nouvelle,
  DismissalReason? reason,
  DateTime? dismissedAt,
}) => Listing(
  id: id,
  type: ListingType.maison,
  city: 'Aigremont',
  address: '4 chemin / des Vignes',
  livingArea: area,
  landArea: 300,
  existingUnits: 1,
  propertyTaxCents: 80000,
  year: 1950,
  dpe: 'C',
  condition: ListingCondition.aRenover,
  prices: [PricePoint(date: DateTime(2026, 12), priceCents: price)],
  sources: [
    ListingSource(
      text: 'Maison',
      firstSeen: DateTime(2026, 12),
      lastSeen: DateTime(2026, 12),
    ),
  ],
  study: const ListingStudy(rentCentsPerSqm: 1200),
  stage: stage,
  dismissalReason: reason,
  dismissedAt: dismissedAt,
);

void main() {
  setUpAll(() => initializeDateFormatting('fr_FR'));

  test('questions : seulement ce que la fiche ne dit pas', () {
    final blank = agentQuestions(
      _a(
        Listing(
          id: 'v',
          type: ListingType.maison,
          spaces: const [ListingSpace(type: 'grange', height: 3)],
          alerts: const [ListingClue(type: 'servitude')],
          toCheck: const ['Date du ravalement'],
        ),
      ),
    ).join('\n');
    for (final word in [
      'prix', 'adresse exacte', 'quelle surface', 'taxe foncière', 'DPE', //
      'servitude citée', 'Date du ravalement ?', 'déclarés', 'parcelles',
    ]) {
      expect(blank, contains(word), reason: word);
    }
    expect(blank, isNot(contains('quelle hauteur')));
    final known = agentQuestions(_a(_known('k'))).join('\n');
    for (final word in [
      'Quel est le prix',
      'taxe foncière',
      '(DPE)',
      'audit',
    ]) {
      expect(known, isNot(contains(word)), reason: word);
    }
  });

  test('dossier et résumé', () {
    final now = DateTime(2026, 12, 25);
    // Une barre dans l'adresse ne crée pas de sous-dossier.
    expect(
      driveFolder(_known('k'), now),
      '01 - Recherche de Biens/2026/Maison Aigremont 4 chemin - des Vignes',
    );
    final text = studySummary(_a(_known('k')), now);
    expect(text, contains('A. Tel quel : 1 logement, loyer'));
    expect(text, contains('Prix maximum'));
    // Rien de connu : pas de chiffre inventé.
    final bare = studySummary(_a(Listing(id: 'v')), now);
    expect(bare.split('\n'), hasLength(1));
  });

  test('comparaison : inconnu jamais meilleur, égalité sans gagnant', () {
    final rows = {
      for (final r in compareListings([
        _a(_known('a')),
        _a(_known('b', price: 7000000)),
        _a(Listing(id: 'c')),
      ]))
        r.label: r,
    };
    expect(rows['Prix affiché']!.best, {0});
    expect(rows['Prix affiché']!.values.last, 'Inconnu');
    expect(rows['Surface habitable']!.best, isEmpty);
    expect(rows['Rendement tel quel']!.best, {0});
    expect(rows['Score']!.values.last, 'Inconnu');
    expect(rows.values.every((r) => r.values.length == 3), isTrue);
  });

  test('refus : par mois, raisons les plus fréquentes d’abord', () {
    Listing no(String id, DismissalReason? r, DateTime at, {int? price}) =>
        _known(
          id,
          price: price ?? 5000000,
          stage: ListingStage.ecartee,
          reason: r,
          dismissedAt: at,
        );
    final months = refusalsByMonth([
      _a(_known('garde')),
      _a(no('1', DismissalReason.urbanisme, DateTime(2026, 11, 3))),
      _a(no('2', DismissalReason.tropCher, DateTime(2026, 12, 1))),
      _a(no('3', null, DateTime(2026, 12, 2))),
      _a(
        no(
          '4',
          DismissalReason.tropCher,
          DateTime(2026, 12, 3),
          price: 90000000,
        ),
      ),
    ], goodScore: 40);
    expect([for (final m in months) m.month.month], [12, 11]);
    expect(
      [for (final r in months.first.reasons) (r.label, r.count)],
      [('Trop cher', 2), ('Sans raison', 1)],
    );
    // La trop chère a une mauvaise note : pas dans les « bien notées ».
    expect({for (final a in months.first.wellRated) a.listing.id}, {'2', '3'});
  });
}
