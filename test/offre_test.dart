import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/core/number_words.dart';
import 'package:gestion_locative/data/sembast_repository.dart';
import 'package:gestion_locative/modules/depenses/models/expense.dart';
import 'package:gestion_locative/modules/acquisition/models/acquisition.dart';
import 'package:gestion_locative/modules/financement/models/loan.dart';
import 'package:gestion_locative/modules/location/lease_document/doc_model.dart';
import 'package:gestion_locative/modules/patrimoine/models/building.dart';
import 'package:gestion_locative/modules/patrimoine/models/property.dart';
import 'package:gestion_locative/modules/prospection/models/opportunity.dart';
import 'package:gestion_locative/modules/prospection/models/project_note.dart';
import 'package:gestion_locative/modules/prospection/models/visit_sheet.dart';
import 'package:gestion_locative/modules/prospection/models/purchase_offer.dart';
import 'package:gestion_locative/modules/prospection/models/simulation.dart';
import 'package:gestion_locative/modules/prospection/offer/offer_text.dart';
import 'package:gestion_locative/modules/prospection/project_service.dart';
import 'package:gestion_locative/modules/societes/models/company.dart';
import 'package:gestion_locative/modules/travaux/models/work_expense.dart';
import 'package:gestion_locative/modules/travaux/models/work_project.dart';
import 'package:gestion_locative/modules/travaux/models/work_task.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sembast/sembast_memory.dart';

String _text(DocFile f) => [
  for (final b in f.blocks)
    switch (b) {
      DocTitle(:final text) => text,
      DocCentered(:final text) => text,
      DocSection(:final text) => text,
      DocSub(:final text) => text,
      DocField(:final label, :final value) => '$label : $value',
      DocPara(:final text) => text,
      DocBullet(:final text) => text,
      DocSignatures(:final signers, :final intro) =>
        '$intro\n${signers.map((s) => '${s.title} ${s.name}').join(' | ')}',
      DocTable(:final rows) => rows.map((r) => r.join(' ; ')).join('\n'),
      DocPageBreak() => '',
    },
].join('\n').replaceAll(RegExp('[\u00A0\u202F]'), ' ');

final _sci = Company(
  id: 'sci',
  name: 'SCI Les Essais',
  kind: CompanyKind.sciIr,
  siren: '123456789',
  address: '5 place du Test',
  postalCode: '42000',
  city: 'Saint-Étienne',
  managerName: 'Paul Exemple',
  capitalCents: 100000,
  rcsCity: 'Saint-Étienne',
);

final _me = Company(
  id: Company.personalId,
  name: 'Nom propre',
  kind: CompanyKind.personal,
  managerName: 'Paul Exemple',
  address: '1 rue des Essais',
  postalCode: '42000',
  city: 'Saint-Étienne',
);

final _building = Building(
  id: 'b',
  name: 'Immeuble rue des Lilas',
  companyId: '',
  status: BuildingStatus.prospection,
  address: '5 rue des Lilas',
  postalCode: '49000',
  city: 'Angers',
);

final _lots = [
  Property(id: 'l1', name: 'RDC', buildingId: 'b', surface: 45, floor: 'RDC'),
  Property(id: 'l2', name: '1er', buildingId: 'b', surface: 52, floor: '1'),
  Property(
    id: 'l3',
    name: 'Studio',
    buildingId: 'b',
    type: PropertyType.studio,
    surface: 21,
    floor: '2',
  ),
];

final _opportunity = Opportunity(
  id: 'o',
  title: 'Immeuble rue des Lilas',
  address: '5 rue des Lilas',
  city: 'Angers',
  askingPriceCents: 25000000,
  buildingId: 'b',
  visits: [Visit(date: DateTime(2026, 12, 10))],
);

PurchaseOffer _offer({
  OfferFinancing financing = OfferFinancing.loan,
  AgencyFeesPayer fees = AgencyFeesPayer.seller,
  int? feesCents,
  List<String> conditions = const [],
  String otherTerms = '',
}) => PurchaseOffer(
  date: DateTime(2026, 12, 18),
  priceCents: 23000000,
  agencyFeesPayer: fees,
  agencyFeesCents: feesCents,
  financing: financing,
  loanCents: 21000000,
  loanYears: 25,
  loanRatePct: 3.8,
  downPaymentCents: 2000000,
  loanDelayDays: 45,
  conditions: conditions,
  otherTerms: otherTerms,
  validUntil: DateTime(2026, 12, 28),
  compromisBy: DateTime(2027, 1, 31),
  notary: 'Maître Dupont, notaire à Angers',
  recipient: 'Agence du Centre\n12 rue Nationale\n49000 Angers',
  place: 'Saint-Étienne',
);

OfferDocData _data({PurchaseOffer? offer, Company? buyer}) => OfferDocData(
  offer: offer ?? _offer(),
  opportunity: _opportunity,
  building: _building,
  lots: _lots,
  buyer: buyer,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('fr_FR'));

  group('Montants en toutes lettres', () {
    test('nombres', () {
      const cases = {
        0: 'zéro',
        1: 'un',
        17: 'dix-sept',
        21: 'vingt et un',
        71: 'soixante et onze',
        77: 'soixante-dix-sept',
        80: 'quatre-vingts',
        81: 'quatre-vingt-un',
        91: 'quatre-vingt-onze',
        100: 'cent',
        200: 'deux cents',
        201: 'deux cent un',
        1000: 'mille',
        80000: 'quatre-vingt mille',
        200000: 'deux cent mille',
        230000: 'deux cent trente mille',
        1000000: 'un million',
        2500000: 'deux millions cinq cent mille',
        200000000: 'deux cents millions',
      };
      cases.forEach((n, w) => expect(NumberWords.integer(n), w, reason: '$n'));
    });

    test('euros et centimes', () {
      expect(NumberWords.euros(100), 'un euro');
      expect(NumberWords.euros(23000000), 'deux cent trente mille euros');
      expect(NumberWords.euros(100000000), 'un million d’euros');
      expect(NumberWords.euros(1050), 'dix euros et cinquante centimes');
    });
  });

  group('Offre d’achat', () {
    test('rédaction complète pour une SCI', () {
      final f = purchaseOfferDocFile(_data(buyer: _sci));
      final t = _text(f);
      expect(t, contains('OFFRE D’ACHAT'));
      expect(
        t,
        contains(
          'SCI Les Essais, société civile immobilière au capital de '
          '1 000 €, immatriculée au RCS de Saint-Étienne sous le numéro '
          '123456789',
        ),
      );
      expect(
        t,
        contains('représentée par Paul Exemple, en sa qualité de gérant'),
      );
      expect(t, contains('ci-après dénommée « l’acquéreur »'));
      expect(t, contains('se substituer toute personne'));
      expect(t, contains('Adresse : 5 rue des Lilas, 49000 Angers'));
      expect(t, contains('Immeuble comprenant 3 lots'));
      expect(t, contains('118 m²'));
      expect(t, contains('Prix demandé : 250 000 €'));
      expect(t, contains('visité par l’acquéreur le 10 décembre 2026'));
      expect(
        t,
        contains('au prix de 230 000 € (deux cent trente mille euros)'),
      );
      expect(t, contains('honoraires de négociation inclus'));
      expect(t, contains('apport personnel de 20 000 €'));
      expect(t, contains('montant total maximal de 210 000 €'));
      expect(t, contains('durée maximale de 25 ans'));
      expect(t, contains('taux nominal maximal de 3,80 % l’an'));
      expect(t, contains('délai de 45 jours'));
      expect(t, contains('droit de préemption'));
      expect(t, contains('au plus tard le 31 janvier 2027'));
      expect(t, contains('Maître Dupont'));
      expect(t, contains('valable jusqu’au 28 décembre 2026 inclus'));
      expect(t, contains('1589-1'));
      expect(t, contains('Bon pour offre d’achat au prix de 230 000 €'));
      expect(t, contains('Fait à Saint-Étienne, le 18 décembre 2026'));
      expect(t, contains('Agence du Centre'));
      expect(f.initials, isFalse);
      // Roboto n'a pas l'espace fine U+202F : jamais dans le document.
      expect(_rawText(f).contains('\u202F'), isFalse);
      expect(offerBlockers(_data(buyer: _sci)), isEmpty);
      expect(offerWarnings(_data(buyer: _sci)), isEmpty);
    });

    test('nom propre, sans prêt, honoraires acquéreur, clauses', () {
      final f = purchaseOfferDocFile(
        _data(
          buyer: _me,
          offer: _offer(
            financing: OfferFinancing.cash,
            fees: AgencyFeesPayer.buyer,
            feesCents: 1000000,
            conditions: [offerConditionSuggestions[1]],
            otherTerms: offerTermSuggestions.first,
          ),
        ),
      );
      final t = _text(f);
      expect(t, contains('Paul Exemple, demeurant 1 rue des Essais'));
      expect(t, contains('ci-après dénommé « l’acquéreur »'));
      expect(t, contains('net vendeur'));
      expect(t, contains('soit un total de 240 000 €'));
      expect(t, contains('sans recourir à un prêt'));
      expect(t, isNot(contains('obtention du ou des prêts')));
      expect(t, contains('diagnostics techniques ne révélant'));
      expect(t, contains('libre de toute occupation'));
    });

    test('points bloquants et avertissements', () {
      expect(offerBlockers(_data()), contains(startsWith('Choisissez')));
      final noPrice = PurchaseOffer(
        date: DateTime(2026, 12, 18),
        priceCents: 0,
      );
      final b = offerBlockers(_data(buyer: _sci, offer: noPrice));
      expect(b, contains('Indiquez le prix proposé.'));
      expect(b, contains('Indiquez la durée de validité de l’offre.'));
      final w = offerWarnings(
        _data(
          buyer: _me.copyWith(address: '', city: '', postalCode: ''),
          offer: noPrice,
        ),
      );
      expect(w, contains(contains('adresse')));
      expect(w, contains(contains('Montant du prêt')));
    });

    test('rendu PDF et RTF', () async {
      final f = purchaseOfferDocFile(_data(buyer: _sci));
      final pdf = await renderPdf(f);
      expect(pdf.length, greaterThan(1000));
      expect(renderRtf(f).length, greaterThan(1000));
      // Offre à relire : OFFER_SAMPLES_DIR=<dossier> flutter test
      // test/offre_test.dart
      final dir = Platform.environment['OFFER_SAMPLES_DIR'];
      if (dir != null) {
        final out = Directory(dir)..createSync(recursive: true);
        File('${out.path}/offre_sci.pdf').writeAsBytesSync(pdf);
        File('${out.path}/offre_sci.rtf').writeAsBytesSync(renderRtf(f));
      }
    });
  });

  group('Enregistrement sur la piste', () {
    late ProjectStore store;
    var n = 0;
    setUp(() async {
      final db = await newDatabaseFactoryMemory().openDatabase('offre${n++}');
      store = ProjectStore(
        opportunities: SembastRepository(
          db,
          opportunityType.store,
          Opportunity.fromJson,
        ),
        buildings: SembastRepository(db, buildingType.store, Building.fromJson),
        lots: SembastRepository(db, propertyType.store, Property.fromJson),
        simulations: SembastRepository(
          db,
          simulationType.store,
          Simulation.fromJson,
        ),
        acquisitions: SembastRepository(
          db,
          acquisitionType.store,
          Acquisition.fromJson,
        ),
        workProjects: SembastRepository(
          db,
          workProjectType.store,
          WorkProject.fromJson,
        ),
        workTasks: SembastRepository(db, workTaskType.store, WorkTask.fromJson),
        workExpenses: SembastRepository(
          db,
          workExpenseType.store,
          WorkExpense.fromJson,
        ),
        expenses: SembastRepository(db, expenseType.store, Expense.fromJson),
        loans: SembastRepository(db, loanType.store, Loan.fromJson),
        notes: SembastRepository(
          db,
          projectNoteType.store,
          ProjectNote.fromJson,
        ),
        visitSheets: SembastRepository(
          db,
          visitSheetType.store,
          VisitSheet.fromJson,
        ),
      );
    });

    test('prix et termes gardés, piste passée à « Offre »', () async {
      final o = await store.createProject(
        Opportunity(id: 'o1', title: 'Immeuble', city: 'Angers', lotCount: 2),
      );
      final saved = await store.recordOffer(o, _offer(conditions: ['Test']));
      expect(saved.status, OpportunityStatus.offre);
      final reread = (await store.opportunities.getById('o1'))!;
      expect(reread.offerPriceCents, 23000000);
      expect(reread.offer!.conditions, ['Test']);
      expect(reread.offer!.validUntil, DateTime(2026, 12, 28));
      final b = (await store.buildings.getById(o.buildingId!))!;
      expect(b.status, BuildingStatus.acquisition);
      expect(await store.acquisitionOf(b.id), isNotNull);
    });

    test('sans changer d’étape, ni reculer', () async {
      final o = await store.createProject(
        Opportunity(id: 'o2', title: 'Immeuble', lotCount: 1),
      );
      final kept = await store.recordOffer(o, _offer(), advance: false);
      expect(kept.status, OpportunityStatus.repere);
      final c = await store.setStatus(kept, OpportunityStatus.compromis);
      final after = await store.recordOffer(c, _offer());
      expect(after.status, OpportunityStatus.compromis);
    });

    test('JSON : aller-retour et pistes anciennes', () {
      final o = _opportunity.copyWith(
        offer: _offer(conditions: ['A', 'B'], otherTerms: 'X'),
      );
      final back = Opportunity.fromJson(o.toJson());
      expect(back.toJson(), o.toJson());
      final old = Map<String, Object?>.of(o.toJson())..remove('offer');
      expect(Opportunity.fromJson(old).offer, isNull);
    });
  });
}

String _rawText(DocFile f) => [
  for (final b in f.blocks)
    switch (b) {
      DocPara(:final text) => text,
      DocField(:final value) => value,
      DocBullet(:final text) => text,
      _ => '',
    },
].join('\n');
