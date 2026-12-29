import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/core/format.dart';
import 'package:gestion_locative/data/entity.dart';
import 'package:gestion_locative/domain/finance/rentability.dart';
import 'package:gestion_locative/modules/acquisition/models/acquisition.dart';
import 'package:gestion_locative/modules/charges/models/charge.dart';
import 'package:gestion_locative/modules/dossiers/report_data.dart';
import 'package:gestion_locative/modules/dossiers/report_model.dart';
import 'package:gestion_locative/modules/dossiers/report_pdf.dart';
import 'package:gestion_locative/modules/dossiers/report_text.dart';
import 'package:gestion_locative/modules/financement/models/loan.dart';
import 'package:gestion_locative/modules/location/models/lease.dart';
import 'package:gestion_locative/modules/location/models/rent_payment.dart';
import 'package:gestion_locative/modules/patrimoine/models/building.dart';
import 'package:gestion_locative/modules/patrimoine/models/property.dart';
import 'package:gestion_locative/modules/prospection/models/opportunity.dart';
import 'package:gestion_locative/modules/prospection/models/simulation.dart';
import 'package:gestion_locative/modules/societes/models/company.dart';
import 'package:gestion_locative/modules/travaux/models/work_expense.dart';
import 'package:gestion_locative/modules/travaux/models/work_project.dart';
import 'package:gestion_locative/modules/travaux/models/work_task.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

// Données fictives : une SCI, un immeuble loué, un projet d'achat.

final _today = DateTime(2026, 12, 17);

final _sci = Company(
  id: 'sci',
  name: 'SCI Les Tilleuls',
  kind: CompanyKind.sciIs,
  siren: '123456789',
  managerName: 'Mme Claire Exemple',
  address: '1 place des Essais',
  postalCode: '42000',
  city: 'Saint-Étienne',
  capitalCents: 100000,
  notes: 'Associés : penser à la cession de parts',
);

final _building = Building(
  id: 'b1',
  name: '12 rue Victor Hugo',
  companyId: 'sci',
  address: '12 rue Victor Hugo',
  postalCode: '42000',
  city: 'Saint-Étienne',
  constructionYear: 1930,
  purchaseDate: DateTime(2024, 3, 15),
  purchasePriceCents: 20000000,
  acquisitionCostsCents: 1600000,
  notes: 'Note privée sur l’immeuble',
);

final _lots = [
  Property(
    id: 'lotA',
    name: 'T2 1er étage',
    buildingId: 'b1',
    surface: 45,
    rooms: 2,
  ),
  Property(
    id: 'lotB',
    name: 'T3 2e étage',
    buildingId: 'b1',
    surface: 60,
    rooms: 3,
  ),
  Property(
    id: 'lotC',
    name: 'Studio RDC',
    buildingId: 'b1',
    type: PropertyType.studio,
    surface: 20,
    rooms: 1,
    furnished: true,
  ),
];

final _leases = [
  Lease(
    id: 'lA',
    propertyId: 'lotA',
    tenantIds: const ['t1'],
    startDate: DateTime(2024, 6, 1),
    rentCents: 55000,
    chargesCents: 5000,
  ),
  Lease(
    id: 'lB',
    propertyId: 'lotB',
    tenantIds: const ['t2'],
    startDate: DateTime(2025, 1, 1),
    rentCents: 70000,
    chargesCents: 6000,
  ),
  // Terminé : le studio est vacant.
  Lease(
    id: 'lC',
    propertyId: 'lotC',
    tenantIds: const ['t3'],
    startDate: DateTime(2024, 9, 1),
    endDate: DateTime(2026, 10, 31),
    rentCents: 40000,
  ),
];

final _payments = [
  for (var m = 1; m <= 12; m++)
    RentPayment(
      id: 'pA$m',
      leaseId: 'lA',
      propertyId: 'lotA',
      year: 2025,
      month: m,
      rentCents: 55000,
      chargesCents: 5000,
      paidCents: 60000,
      paymentDate: DateTime(2025, m, 5),
      receiptNumber: '',
    ),
];

final _loan = Loan(
  id: 'loan1',
  label: 'Prêt acquisition',
  bank: 'Banque Exemple',
  companyId: 'sci',
  buildingId: 'b1',
  principalCents: 18000000,
  annualRatePct: 3.5,
  years: 20,
  insuranceRatePct: 0.3,
  startDate: DateTime(2024, 4, 5),
  feesCents: 150000,
  notes: 'Note privée sur le prêt',
);

final _work = WorkProject(
  id: 'w1',
  buildingId: 'b1',
  propertyId: 'lotA',
  name: 'Rénovation du T2',
  status: WorkProjectStatus.termine,
  budgetCents: 2500000,
  startDate: DateTime(2024, 4, 1),
  endDate: DateTime(2024, 5, 31),
  description: 'Salle d’eau refaite, électricité mise aux normes.',
);

final _workTask = WorkTask(
  id: 'tk1',
  projectId: 'w1',
  name: 'Salle d’eau',
  trade: 'Plomberie',
  contactId: 'c1',
  progress: 100,
);

final _workExpenses = [
  WorkExpense(
    id: 'q1',
    projectId: 'w1',
    label: 'Devis plomberie',
    kind: ExpenseKind.devis,
    status: ExpenseStatus.accepte,
    amountCents: 2200000,
    contactId: 'c1',
    date: DateTime(2024, 3, 20),
  ),
  WorkExpense(
    id: 'f1',
    projectId: 'w1',
    label: 'Facture plomberie',
    kind: ExpenseKind.facture,
    status: ExpenseStatus.paye,
    amountCents: 2200000,
    quoteId: 'q1',
    contactId: 'c1',
    reference: 'F-2024-118',
    date: DateTime(2024, 6, 2),
  ),
  // Devis accepté pas encore facturé : à venir, hors coût de revient.
  WorkExpense(
    id: 'q2',
    projectId: 'w1',
    label: 'Peinture',
    kind: ExpenseKind.devis,
    status: ExpenseStatus.accepte,
    amountCents: 300000,
    date: DateTime(2026, 11, 2),
  ),
];

final _charges = [
  Charge(
    id: 'ch1',
    buildingId: 'b1',
    category: ChargeCategory.taxeFonciere,
    amountCents: 180000,
    date: DateTime(2025, 10, 15),
  ),
  Charge(
    id: 'ch2',
    buildingId: 'b1',
    category: ChargeCategory.assurance,
    amountCents: 40000,
    date: DateTime(2025, 2, 1),
  ),
  Charge(
    id: 'ch3',
    buildingId: 'b1',
    category: ChargeCategory.taxeFonciere,
    amountCents: 185000,
    date: DateTime(2026, 10, 15),
  ),
];

// ---- Projet -----------------------------------------------------------------

final _project = Building(
  id: 'p1',
  name: 'Immeuble rue Neuve',
  companyId: 'sci',
  status: BuildingStatus.prospection,
  address: '5 rue Neuve',
  postalCode: '69002',
  city: 'Lyon',
  coOwnership: false,
);

final _projectLots = [
  Property(
    id: 'pl1',
    name: 'Appartement A',
    buildingId: 'p1',
    surface: 70,
    rooms: 3,
    floor: '1',
  ),
  Property(
    id: 'pl2',
    name: 'Appartement B',
    buildingId: 'p1',
    surface: 80,
    rooms: 4,
    floor: '2',
  ),
];

final _opportunity = Opportunity(
  id: 'o1',
  title: 'Immeuble de rapport, Lyon 2e',
  status: OpportunityStatus.offre,
  url: 'https://annonces.example/123',
  askingPriceCents: 30000000,
  offerPriceCents: 28000000,
  surface: 150,
  lotCount: 2,
  currentRentCents: 150000,
  dpe: 'D',
  contactName: 'Agence du Centre',
  rating: 4,
  visits: [Visit(date: DateTime(2026, 11, 3), notes: 'Toiture fatiguée')],
  notes: 'Vendeur pressé, négocier fort',
  buildingId: 'p1',
);

final _sims = [
  Simulation(
    id: 's1',
    name: 'Scénario banque',
    opportunityId: 'o1',
    buildingId: 'p1',
    inputs: const RentabilityInputs(
      priceCents: 28000000,
      agencyFeesCents: 1000000,
      worksCents: 4000000,
      downPaymentCents: 3000000,
      monthlyRentCents: 260000,
      propertyTaxCents: 250000,
      insuranceCents: 50000,
      regime: TaxRegime.sciIs,
    ),
  ),
  Simulation(
    id: 's2',
    name: 'Prudent',
    opportunityId: 'o1',
    buildingId: 'p1',
    inputs: const RentabilityInputs(
      priceCents: 28000000,
      worksCents: 5000000,
      downPaymentCents: 3000000,
      monthlyRentCents: 230000,
      vacancyPct: 8,
      regime: TaxRegime.sciIs,
    ),
  ),
];

final _acquisition = Acquisition(
  id: 'a1',
  buildingId: 'p1',
  opportunityId: 'o1',
  steps: [
    AcquisitionStep(
      kind: AcquisitionStepKind.offre,
      doneDate: DateTime(2026, 11, 20),
    ),
    AcquisitionStep(
      kind: AcquisitionStepKind.compromis,
      plannedDate: DateTime(2026, 12, 22),
    ),
  ],
  priceCents: 28000000,
  agencyFeesCents: 1000000,
  notaryFeesCents: 2200000,
  depositCents: 1400000,
  notary: 'Me Notaire',
);

final _projectWork = WorkProject(
  id: 'pw1',
  buildingId: 'p1',
  name: 'Rénovation complète',
  budgetCents: 4000000,
);

final _projectQuotes = [
  WorkExpense(
    id: 'pq1',
    projectId: 'pw1',
    label: 'Électricité',
    status: ExpenseStatus.enAttente,
    amountCents: 1200000,
    contactId: 'c2',
    date: DateTime(2026, 11, 25),
  ),
  WorkExpense(
    id: 'pq2',
    projectId: 'pw1',
    label: 'Toiture',
    status: ExpenseStatus.accepte,
    amountCents: 1800000,
    date: DateTime(2026, 11, 28),
  ),
];

const _contacts = {'c1': 'Plomberie Exemple', 'c2': 'Élec Exemple'};

BuildingReportData _select(Building b) => BuildingReportData.select(
  building: b,
  today: _today,
  companies: [_sci],
  properties: [..._lots, ..._projectLots],
  leases: _leases,
  payments: _payments,
  loans: [_loan],
  works: [_work, _projectWork],
  tasks: [_workTask],
  expenses: [..._workExpenses, ..._projectQuotes],
  charges: _charges,
  acquisitions: [_acquisition],
  opportunities: [_opportunity],
  simulations: _sims,
  contactNames: _contacts,
);

/// Tout le texte d'un dossier, pour y chercher des mentions.
String _text(Report r) {
  final out = <String>[
    r.kind,
    r.title,
    r.subtitle,
    ...r.coverLines,
    for (final k in r.coverKpis) ...[k.label, k.value, k.caption],
  ];
  for (final b in r.blocks) {
    switch (b) {
      case RSection(:final title):
      case RSub(:final title):
        out.add(title);
      case RKpis(:final items):
        for (final k in items) {
          out.addAll([k.label, k.value, k.caption]);
        }
      case RFacts(:final items):
        for (final (a, v) in items) {
          out.add('$a : $v');
        }
      case RTable(:final headers, :final rows, :final total):
        out.add(headers.join(' | '));
        for (final r in rows) {
          out.add(r.join(' | '));
        }
        if (total != null) out.add(total.join(' | '));
      case RPara(:final text):
      case RCallout(:final text):
        out.add(text);
      case RBullets(:final items):
        out.addAll(items);
    }
  }
  return out.join('\n');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await initializeDateFormatting('fr_FR');
    Intl.defaultLocale = 'fr_FR';
  });

  group('Chiffres d’un immeuble', () {
    test('état locatif, coût de revient, dette', () {
      final d = _select(_building);
      expect(d.lots.map((l) => l.id), ['lotC', 'lotA', 'lotB']);
      expect(d.works.map((w) => w.id), ['w1']);
      expect(d.opportunity, isNull);
      final f = BuildingFigures(d);
      expect(f.lotCount, 3);
      expect(f.occupied, 2, reason: 'le bail du studio est terminé');
      expect(f.monthlyRentCents, 125000);
      expect(f.monthlyTotalCents, 136000);
      expect(f.surface, 125);
      // 200 000 + 16 000 de frais + 22 000 facturés + 1 500 de frais bancaires.
      expect(f.cost.totalCents, 23950000);
      expect(f.cost.worksCommittedCents, 300000);
      expect(f.grossYield, closeTo(125000 * 12 / 23950000, 1e-9));
      expect(f.remainingCents, _loan.remainingAt(_today));
      expect(f.debtService12mCents, 12 * _loan.math.monthlyTotalCents);
      // Charges de référence : 2025, dernière année complète.
      expect(f.operatingChargesCents, 220000);
      expect(
        f.annualCashflowCents,
        136000 * 12 - 220000 - f.debtService12mCents,
      );
      expect(f.lastYear.rentsCents, 720000);
    });

    test('immeuble sans rien : pas de division par zéro', () {
      final empty = Building(id: 'x', name: 'Vide', companyId: 'sci');
      final f = BuildingFigures(
        BuildingReportData(building: empty, today: _today),
      );
      expect(f.grossYield, isNull);
      expect(f.netYield, isNull);
      expect(f.debtRatio, isNull);
      expect(f.annualCashflowCents, 0);
    });
  });

  group('Dossier immeuble', () {
    late final r = buildingReport(_select(_building));
    late final text = _text(r);

    test('parties dans l’ordre', () {
      expect(r.sections, [
        'Synthèse',
        'L’immeuble',
        'Lots et état locatif',
        'Acquisition et coût de revient',
        'Financement',
        'Travaux réalisés et en cours',
        'Charges d’exploitation',
        'Rentabilité',
      ]);
      expect(r.kind, 'Dossier immeuble');
      expect(r.fileStem, 'Dossier_12_rue_Victor_Hugo');
    });

    test('chiffres et chantiers décrits', () {
      expect(text, contains(Money.format(23950000)));
      expect(text, contains('Vacant'));
      expect(text, contains('Loué depuis le 01/06/2024'));
      expect(text, contains('Rénovation du T2'));
      expect(text, contains('Salle d’eau refaite'));
      expect(text, contains('Plomberie : Salle d’eau — Plomberie Exemple'));
      expect(text, contains('F-2024-118'));
      expect(text, contains('Devis acceptés restant à facturer'));
      expect(text, contains('Taxe foncière | ${Money.format(180000)}'));
      expect(text, contains('2026 (au 17/12/2026)'));
    });

    test('sans notes personnelles ni locataires', () {
      expect(text, isNot(contains('Note privée')));
      expect(text, isNot(contains('t1')));
    });
  });

  group('Dossier société', () {
    late final data = CompanyReportData(
      company: _sci,
      today: _today,
      buildings: [_select(_building)],
      projects: [_select(_project)],
    );
    late final r = companyReport(data);
    late final text = _text(r);

    test('identité, consolidé, projets puis un résumé par immeuble', () {
      expect(r.sections, [
        'Synthèse',
        'La société',
        'Patrimoine',
        'Financement',
        'Rentabilité consolidée',
        'Projets d’acquisition en cours',
        'Immeuble : 12 rue Victor Hugo',
      ]);
      expect(text, contains('SIREN : 123456789'));
      expect(text, contains('Représentant : Mme Claire Exemple, gérant'));
      expect(text, contains('Capital social : ${Money.format(100000)}'));
      expect(r.coverKpis.first.value, '1 immeuble');
      expect(text, contains('Immeuble rue Neuve, Lyon'));
      expect(text, isNot(contains('cession de parts')));
    });

    test('totaux consolidés = somme des immeubles', () {
      final f = BuildingFigures(_select(_building));
      final patrimoine = r.blocks.whereType<RTable>().first;
      expect(patrimoine.total![3], Money.format(f.annualRentCents));
      expect(patrimoine.total![4], Money.format(f.cost.totalCents));
    });

    test('nom propre sans immeuble', () {
      final me = Company(
        id: Company.personalId,
        name: 'Nom propre',
        kind: CompanyKind.personal,
        managerName: 'M. Paul Exemple',
      );
      final r = companyReport(CompanyReportData(company: me, today: _today));
      expect(r.title, 'M. Paul Exemple');
      expect(r.sections, contains('Le propriétaire'));
      expect(_text(r), contains('Aucun immeuble au patrimoine.'));
    });
  });

  group('Dossier de financement', () {
    late final d = _select(_project);
    late final r = projectReport(d);
    late final text = _text(r);

    test('parties du dossier pour le banquier', () {
      expect(r.sections, [
        'Synthèse du projet',
        'Le bien',
        'Lots prévus',
        'Prix et frais d’acquisition',
        'Travaux envisagés',
        'Plan de financement',
        'Rentabilité prévisionnelle',
        'Suivi de l’achat',
      ]);
      expect(r.kind, 'Dossier de financement');
    });

    test('annonce, prix, devis, financement et jalons', () {
      expect(text, contains('Prix affiché : ${Money.format(30000000)}'));
      expect(text, contains('Visites : 03/11/2026'));
      expect(text, contains('Rendement brut actuel (offre) : 6,4 %'));
      // Frais du suivi d'achat : 280 000 + 10 000 + 22 000.
      expect(text, contains('Coût d’acquisition | ${Money.format(31200000)}'));
      expect(text, contains('Élec Exemple'));
      expect(text, contains('Toiture'));
      final i = _sims.first.inputs;
      expect(
        text,
        contains('Total des emplois | ${Money.format(i.totalCostCents)}'),
      );
      expect(text, contains('Comparatif des scénarios'));
      expect(text, contains('Scénario principal : « Scénario banque »'));
      expect(text, contains('Offre acceptée | — | 20/11/2026'));
      expect(text, contains('Compromis signé | 22/12/2026 | —'));
      expect(text, contains('Notaire : Me Notaire'));
    });

    test('chantier et différé : emplois et ressources égaux', () {
      for (final deferral in LoanDeferral.values) {
        final i = _sims.first.inputs.copyWith(
          constructionMonths: 18,
          constructionMonthlyCents: 25800,
          loanDeferral: deferral,
        );
        final text = _text(
          projectReport(
            BuildingReportData(
              building: _project,
              today: _today,
              opportunity: _opportunity,
              simulations: [
                _sims.first.copyWith(inputs: i),
                _sims.last,
              ],
            ),
          ),
        );
        final total = Money.format(i.totalCostCents);
        expect(text, contains('Total des emplois | $total'));
        expect(text, contains('Total des ressources | $total'));
        expect(
          text,
          contains(
            'Frais fixes pendant le chantier (18 mois) | '
            '${Money.format(464400)}',
          ),
        );
        for (final line in [
          'Capital à rembourser : ${Money.format(i.repaidCapitalCents)}',
          'Mensualité après le chantier : '
              '${Money.format(i.loan.monthlyTotalCents)}',
          'À payer pendant le chantier : '
              '${Money.format(i.constructionPaymentsCents)}',
          'Coût total du crédit : ${Money.format(i.creditCostCents)}',
          'Chantier | 18 mois | —',
          'Chantier | — | — | ',
        ]) {
          expect(text, contains(line));
        }
      }
      expect(text, isNot(contains('hantier sans loyer')));
    });

    test('frais de vente et indemnités dans l’enrichissement', () {
      final s = _sims.first.copyWith(
        inputs: _sims.first.inputs.copyWith(
          holdYears: 10,
          resaleFeesPct: 5,
          prepaymentPenaltyPct: 3,
        ),
      );
      final r = s.result;
      final text = _text(
        projectReport(
          BuildingReportData(
            building: _project,
            today: _today,
            opportunity: _opportunity,
            simulations: [s],
          ),
        ),
      );
      for (final part in [
        'Frais de vente : 5 % du prix',
        'frais de vente de ${Money.format(r.resaleFeesCents)}',
        'anticipé de ${Money.format(r.prepaymentPenaltyCents)}',
      ]) {
        expect(text, contains(part));
      }
    });

    test('sans notes de visite ni notes de la piste', () {
      expect(text, isNot(contains('Vendeur pressé')));
      expect(text, isNot(contains('Toiture fatiguée')));
    });

    test('projet sans simulation ni suivi d’achat', () {
      final bare = BuildingReportData(
        building: _project,
        today: _today,
        opportunity: _opportunity,
      );
      final r = projectReport(bare);
      expect(r.sections, isNot(contains('Rentabilité prévisionnelle')));
      expect(_text(r), contains('Pas encore de simulation'));
    });
  });

  group('Rendu PDF', () {
    test('un montant ne se coupe pas en fin de ligne', () {
      expect(reportWords('soit 15 000,00 € par an'), [
        'soit',
        '15 000,00 €',
        'par',
        'an',
      ]);
      expect(reportWords('rendement de 6,3 % net'), [
        'rendement',
        'de',
        '6,3 %',
        'net',
      ]);
      expect(reportWords('a  b'), 'a  b'.split(' '));
    });

    test('les trois dossiers se rendent', () async {
      final reports = {
        'societe': companyReport(
          CompanyReportData(
            company: _sci,
            today: _today,
            buildings: [_select(_building)],
            projects: [_select(_project)],
          ),
        ),
        'immeuble': buildingReport(_select(_building)),
        'projet': projectReport(_select(_project)),
        'vide': buildingReport(
          BuildingReportData(
            building: Building(id: 'x', name: 'Vide', companyId: ''),
            today: _today,
          ),
        ),
      };
      // Exemples à relire : REPORT_SAMPLES_DIR=<dossier> flutter test
      // test/dossiers_test.dart
      final dir = Platform.environment['REPORT_SAMPLES_DIR'];
      for (final e in reports.entries) {
        final pdf = await renderReportPdf(e.value);
        expect(String.fromCharCodes(pdf.take(4)), '%PDF', reason: e.key);
        if (dir != null) {
          File('$dir/${e.key}.pdf').writeAsBytesSync(pdf);
        }
      }
      // Les mêmes données, en sauvegarde à importer dans l'app (test).
      if (dir != null) {
        List<Object?> all(List<Entity> l) => [for (final x in l) x.toJson()];
        File('$dir/sauvegarde.json').writeAsStringSync(
          jsonEncode({
            'app': 'gestion_locative',
            'formatVersion': 2,
            'companies': all([_sci]),
            'buildings': all([_building, _project]),
            'properties': all([..._lots, ..._projectLots]),
            'leases': all(_leases),
            'payments': all(_payments),
            'loans': all([_loan]),
            'work_projects': all([_work, _projectWork]),
            'work_tasks': all([_workTask]),
            'work_expenses': all([..._workExpenses, ..._projectQuotes]),
            'charges': all(_charges),
            'acquisitions': all([_acquisition]),
            'opportunities': all([_opportunity]),
            'simulations': all(_sims),
          }),
        );
      }
    });
  });
}
