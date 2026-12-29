import 'package:gestion_locative/data/entity.dart';
import 'package:gestion_locative/data/providers.dart';
import 'package:gestion_locative/domain/compta/lmnp_tax.dart';
import 'package:gestion_locative/modules/financement/models/loan_operation.dart';
import 'package:gestion_locative/modules/comptabilite/models/journal_entry.dart';
import 'package:gestion_locative/modules/comptabilite/models/accounting_book.dart';
import 'package:gestion_locative/modules/comptabilite/models/bank_line.dart';
import 'package:gestion_locative/modules/comptabilite/models/fiscal_closing.dart';
import 'package:gestion_locative/modules/comptabilite/models/fixed_asset.dart';
import 'package:gestion_locative/modules/acquisition/models/acquisition.dart';
import 'package:gestion_locative/modules/annuaire/models/contact.dart';
import 'package:gestion_locative/modules/charges/models/charge.dart';
import 'package:gestion_locative/modules/depenses/models/expense.dart';
import 'package:gestion_locative/modules/depenses/models/expense_category.dart';
import 'package:gestion_locative/modules/depenses/models/recurring_expense.dart';
import 'package:gestion_locative/modules/financement/models/loan.dart';
import 'package:gestion_locative/domain/finance/rentability.dart';
import 'package:gestion_locative/modules/location/inspection/inspection_defaults.dart';
import 'package:gestion_locative/modules/location/models/inspection.dart';
import 'package:gestion_locative/modules/location/models/lease.dart';
import 'package:gestion_locative/modules/patrimoine/models/lease_info.dart';
import 'package:gestion_locative/modules/location/models/rent_payment.dart';
import 'package:gestion_locative/modules/location/models/tenant.dart';
import 'package:gestion_locative/modules/entities.dart';
import 'package:gestion_locative/modules/patrimoine/models/building.dart';
import 'package:gestion_locative/modules/patrimoine/models/property.dart';
import 'package:gestion_locative/modules/prospection/models/opportunity.dart';
import 'package:gestion_locative/modules/taches/models/project_note.dart';
import 'package:gestion_locative/modules/prospection/models/search_mandate.dart';
import 'package:gestion_locative/modules/prospection/models/simulation.dart';
import 'package:gestion_locative/modules/prospection/models/visit_sheet.dart';
import 'package:gestion_locative/modules/societes/models/company.dart';
import 'package:gestion_locative/modules/travaux/models/work_expense.dart';
import 'package:gestion_locative/modules/travaux/models/work_project.dart';
import 'package:gestion_locative/modules/travaux/models/work_task.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Données fictives pour l'aperçu du design et ses tests : tous les statuts
/// de loyer, un lot vide, une fin de bail, un chantier en retard.
Future<void> seedDemoData(ProviderContainer container, {DateTime? now}) async {
  final n = now ?? DateTime.now();
  final y = n.year, m = n.month;
  DateTime day(int offset) => DateTime(y, m, n.day + offset);

  final sci = Company(
    id: 'sci',
    name: 'SCI des Lilas',
    kind: CompanyKind.sciIs,
    address: '1 place du Marché',
    postalCode: '69000',
    city: 'Lyon',
    managerName: 'Alex Morel',
  );
  final own = Company(
    id: Company.personalId,
    name: 'Nom propre',
    kind: CompanyKind.personal,
    address: '1 place du Marché',
    postalCode: '69000',
    city: 'Lyon',
    managerName: 'Alex Morel',
  );
  final buildings = [
    Building(
      id: 'lilas',
      name: '12 rue des Lilas',
      companyId: 'sci',
      status: BuildingStatus.travaux,
      address: '12 rue des Lilas',
      postalCode: '69000',
      city: 'Lyon',
      constructionYear: 1932,
      purchaseDate: DateTime(y - 4, 5, 12),
      purchasePriceCents: 42000000,
      acquisitionCostsCents: 3300000,
    ),
    Building(
      id: 'clos',
      name: 'Le Clos',
      companyId: 'sci',
      address: '3 chemin du Clos',
      postalCode: '42000',
      city: 'Saint-Étienne',
      coOwnership: true,
    ),
    Building(
      id: 'bellevue',
      name: 'Maison Bellevue',
      companyId: Company.personalId,
      address: '8 route de Bellevue',
      postalCode: '42000',
      city: 'Saint-Étienne',
    ),
    // Projets : hors patrimoine.
    Building(
      id: 'projet-gare',
      name: 'Immeuble 5 lots, rue de la Gare',
      companyId: 'sci',
      status: BuildingStatus.acquisition,
      address: '27 rue de la Gare',
      postalCode: '42000',
      city: 'Saint-Étienne',
    ),
    for (final (id, name) in const [
      ('projet-halles', 'T3 près des Halles'),
      ('projet-mairie', 'Deux studios, place de la Mairie'),
      ('projet-verger', 'Maison à diviser, le Verger'),
      ('projet-moulin', 'Maison du Moulin'),
    ])
      Building(
        id: id,
        name: name,
        companyId: '',
        status: BuildingStatus.prospection,
        city: 'Saint-Étienne',
      ),
  ];
  Property lot(String id, String name, String b) => Property(
    id: id,
    name: name,
    buildingId: b,
    type: switch (id) {
      'p4' => PropertyType.parking,
      'mb' => PropertyType.maison,
      's3' => PropertyType.studio,
      _ => PropertyType.appartement,
    },
    surface: id == 'p4' ? null : 48,
    address: id == '1a' ? '12 rue des Lilas' : '',
    postalCode: id == '1a' ? '69000' : '',
    city: id == '1a' ? 'Lyon' : '',
    rooms: id == 'p4' ? null : 2,
    furnished: id == '1a',
    leaseInfo: DwellingInfo(
      furniture: [
        if (id == '1a') ...[
          for (final m in MinimalFurniture.values)
            FurnitureItem(minimal: m, label: m.label),
          const FurnitureItem(label: 'Canapé deux places'),
        ],
      ],
    ),
  );
  final lots = [
    lot('1a', 'Appartement 1A', 'lilas'),
    lot('1b', 'Appartement 1B', 'lilas'),
    lot('2a', 'Appartement 2A', 'lilas'),
    lot('2b', 'Appartement 2B', 'lilas'),
    lot('s3', 'Studio 3', 'lilas'),
    lot('3b', 'Appartement 3B', 'lilas'),
    lot('t3', 'T3 rez-de-jardin', 'clos'),
    lot('p4', 'Parking 4', 'clos'),
    lot('mb', 'Maison Bellevue', 'bellevue'),
    for (var i = 1; i <= 5; i++) lot('g$i', 'Lot $i', 'projet-gare'),
    lot('h1', 'T3', 'projet-halles'),
  ];
  final people = {
    '1a': [('Sofia', 'Lopes')],
    '1b': [('Paul', 'Girard')],
    '2a': [('Camille', 'Roche')],
    '2b': [('Marc', 'Vidal')],
    's3': [('Nadia', 'Benali')],
    't3': [('Hugo', 'Martin'), ('Léa', 'Faure')],
    'p4': [('Julien', 'Caron')],
    'mb': [('Anne', 'Perrin')],
  };
  final tenants = [
    for (final e in people.entries)
      for (final (first, last) in e.value)
        Tenant(
          id: last,
          firstName: first,
          lastName: last,
          email: last == 'Benali' ? '' : '${last.toLowerCase()}@exemple.fr',
        ),
  ];
  const rents = {
    '1a': (54000, 7000),
    '1b': (51000, 7000),
    '2a': (55000, 7000),
    '2b': (57000, 7000),
    's3': (38500, 5000),
    't3': (79000, 10000),
    'p4': (6500, 0),
    'mb': (91000, 14000),
  };
  final leases = [
    for (final e in rents.entries)
      Lease(
        id: 'bail-${e.key}',
        propertyId: e.key,
        tenantIds: [for (final (_, last) in people[e.key]!) last],
        startDate: DateTime(y - 2, 3, 1),
        endDate: e.key == 'p4' ? day(24) : null,
        rentCents: e.value.$1,
        chargesCents: e.value.$2,
        dueDay: e.key == 'mb' ? 1 : 5,
      ),
    Lease(
      id: 'bail-3b',
      propertyId: '3b',
      tenantIds: const [],
      startDate: DateTime(y - 3, 1, 1),
      // Le mois précédent : aucun loyer attendu ce mois-ci, quel que soit le jour.
      endDate: DateTime(y, m, 0),
      rentCents: 60000,
    ),
  ];
  RentPayment paid(String lot, int d, {int? cents, bool sent = true}) =>
      RentPayment(
        id: 'paiement-$lot',
        leaseId: 'bail-$lot',
        propertyId: lot,
        year: y,
        month: m,
        rentCents: rents[lot]!.$1,
        chargesCents: rents[lot]!.$2,
        paidCents: cents ?? rents[lot]!.$1 + rents[lot]!.$2,
        paymentDate: DateTime(y, m, d),
        receiptNumber: '$y-$m-$lot',
        sentAt: sent ? DateTime(y, m, d, 9) : null,
      );
  final checklist = InspectionList(
    id: '1a',
    content: suggestedContent(lots[0]),
  );
  final entryContent = contentFor(
    kind: InspectionKind.entree,
    lot: lots[0],
    list: checklist,
  )!;
  final data = <Entity>[
    checklist,
    Inspection(
      id: Inspection.idFor('bail-1a', InspectionKind.entree),
      leaseId: 'bail-1a',
      propertyId: '1a',
      date: DateTime(y - 2, 3, 1),
      place: 'Lyon',
      content: entryContent.map(
        (i) => i.observed(
          condition: ItemCondition.bon,
          value: i.value,
          note: i.label == 'Murs' ? 'Trous rebouchés' : '',
        ),
      ),
    ),
    sci,
    own,
    ...buildings,
    ...lots,
    ...tenants,
    ...leases,
    paid('1a', 2),
    paid('2b', 4),
    paid('mb', 1),
    paid('p4', 5),
    paid('1b', 3, sent: false),
    paid('t3', 6, cents: 50000, sent: false),
    WorkProject(
      id: 'chantier',
      buildingId: 'lilas',
      name: 'Ravalement Lilas',
      status: WorkProjectStatus.enCours,
    ),
    WorkTask(
      id: 'peinture',
      projectId: 'chantier',
      name: 'Peinture cage d’escalier',
      startDate: day(-20),
      endDate: day(-4),
      progress: 80,
    ),
    WorkExpense(
      id: 'facture',
      projectId: 'chantier',
      label: 'Plomberie',
      kind: ExpenseKind.facture,
      status: ExpenseStatus.aPayer,
      amountCents: 124000,
      dueDate: day(6),
    ),
    WorkTask(
      id: 'facade',
      projectId: 'chantier',
      name: 'Façade sur rue',
      trade: 'Maçonnerie',
      contactId: 'macon',
      startDate: day(-10),
      endDate: day(25),
      progress: 30,
      budgetCents: 1450000,
    ),
    WorkTask(id: 'reception', projectId: 'chantier', name: 'Réception'),
    WorkExpense(
      id: 'devis',
      projectId: 'chantier',
      taskId: 'facade',
      contactId: 'macon',
      label: 'Ravalement de la façade sur rue',
      status: ExpenseStatus.accepte,
      amountCents: 1540000,
    ),
    WorkProject(
      id: 'toiture',
      buildingId: 'bellevue',
      name: 'Réfection de la toiture',
      status: WorkProjectStatus.termine,
      budgetCents: 1200000,
    ),
    Contact(
      id: 'macon',
      name: 'Inès Garnier',
      company: 'Façades du Forez',
      trades: 'maçonnerie, façade',
      phone: '04 00 00 00 01',
      email: 'contact@exemple.fr',
      rating: 4,
    ),
    Contact(
      id: 'notaire',
      name: 'Maître Lambert',
      role: ContactRole.notaire,
      phone: '04 00 00 00 02',
    ),
    Loan(
      id: 'pret',
      label: 'Prêt 12 rue des Lilas',
      bank: 'Banque du Forez',
      companyId: 'sci',
      buildingId: 'lilas',
      principalCents: 38000000,
      annualRatePct: 1.65,
      insuranceRatePct: 0.2,
      startDate: DateTime(y - 4, 6, 5),
    ),
    Charge(
      id: 'taxe',
      buildingId: 'lilas',
      category: ChargeCategory.taxeFonciere,
      amountCents: 312000,
      date: DateTime(y, 1, 15),
    ),
    Charge(
      id: 'assurance',
      buildingId: 'lilas',
      category: ChargeCategory.assurance,
      amountCents: 68400,
      date: DateTime(y - 1, 2, 1),
    ),
    Expense(
      id: 'syndic',
      companyId: 'sci',
      supplier: 'Syndic du Parc',
      label: 'Appel de fonds',
      invoiceDate: day(-40),
      paymentDate: day(-35),
      totalCents: 31500,
      payer: PayerKind.entite,
      state: ExpenseState.validee,
      noReceiptReason: 'Exemple',
      lines: [
        const ExpenseLine(
          category: ExpenseCategory.syndicCourant,
          buildingId: 'lilas',
          amountCents: 30000,
          recoverableCents: 12000,
        ),
        const ExpenseLine(
          category: ExpenseCategory.syndicAlur,
          buildingId: 'lilas',
          amountCents: 1500,
        ),
      ],
    ),
    Expense(
      id: 'repartie',
      companyId: 'sci',
      supplier: 'Cabinet comptable',
      invoiceDate: day(-12),
      paymentDate: day(-12),
      totalCents: 48000,
      lines: [const ExpenseLine(general: true, amountCents: 48000)],
    ),
    for (final (i, d) in [-6, -5].indexed)
      Expense(
        id: 'ticket$i',
        companyId: 'sci',
        supplier: 'Bricolage du Rhône',
        invoiceDate: day(d),
        paymentDate: day(d),
        totalCents: 2004,
        lines: [
          const ExpenseLine(
            category: ExpenseCategory.petitEquipement,
            buildingId: 'lilas',
            amountCents: 2004,
          ),
        ],
      ),
    RecurringExpense(
      id: 'internet',
      companyId: 'sci',
      supplier: 'Opérateur internet',
      amountCents: 2999,
      startDate: day(-45),
      line: const ExpenseLine(
        category: ExpenseCategory.internet,
        buildingId: 'lilas',
      ),
      payer: PayerKind.entite,
    ),
    SearchMandate(
      id: 'recherche',
      name: 'Immeuble de rapport',
      objective: '4 à 6 lots, cash-flow positif',
      cities: 'Saint-Étienne, Roanne',
      budgetMaxCents: 35000000,
      minYieldPct: 9,
    ),
    Opportunity(
      id: 'gare',
      buildingId: 'projet-gare',
      title: 'Immeuble 5 lots, rue de la Gare',
      searchId: 'recherche',
      status: OpportunityStatus.offre,
      city: 'Saint-Étienne',
      askingPriceCents: 29500000,
      offerPriceCents: 27000000,
      surface: 260,
      lotCount: 5,
      currentRentCents: 225000,
      dpe: 'D',
      rating: 4,
      contactName: 'Agence du Forez',
      visits: [Visit(date: day(-12), notes: 'Toiture saine, cage à refaire.')],
    ),
    // Carnet, grille de visite et chiffrage du projet de la gare.
    ProjectNote(
      id: 'note-rappel',
      buildingId: 'projet-gare',
      kind: NoteKind.aFaire,
      text: 'Rappeler l’agence pour la date de réfection du toit',
      dueDate: day(-1),
    ),
    ProjectNote(
      id: 'note-devis',
      buildingId: 'projet-gare',
      kind: NoteKind.aFaire,
      text: 'Demander un devis d’électricité pour le rez-de-chaussée',
      dueDate: day(5),
    ),
    ProjectNote(
      id: 'note-appel',
      buildingId: 'projet-gare',
      kind: NoteKind.appel,
      date: day(-6),
      text:
          'Le vendeur est pressé : succession. L’agent pense qu’une offre à '
          '270 000 € passerait si elle est rapide.\n'
          'Deux locataires partent au printemps.',
    ),
    ProjectNote(
      id: 'note-idee',
      buildingId: 'projet-gare',
      kind: NoteKind.idee,
      date: day(-9),
      pinned: true,
      text: 'Diviser le grand T4 du premier étage en deux T2 meublés.',
    ),
    ProjectNote(
      id: 'note-generale',
      date: day(-15),
      text: 'Secteur Bellevue : les T2 se louent en quelques jours.',
    ),
    // Notes et tâches des autres fiches (onglet Tâches et notes).
    ProjectNote(
      id: 'tache-immeuble',
      buildingId: 'lilas',
      kind: NoteKind.aFaire,
      text: 'Demander le relevé des compteurs communs au syndic',
      dueDate: day(20),
    ),
    ProjectNote(
      id: 'tache-chantier',
      buildingId: 'lilas',
      subject: NoteSubject.chantier,
      subjectId: 'chantier',
      kind: NoteKind.aFaire,
      text: 'Choisir la couleur de la cage d’escalier',
      dueDate: day(3),
    ),
    ProjectNote(
      id: 'tache-locataire',
      subject: NoteSubject.locataire,
      subjectId: 'Lopes',
      kind: NoteKind.aFaire,
      text: 'Réclamer l’attestation d’assurance habitation',
    ),
    ProjectNote(
      id: 'tache-faite',
      buildingId: 'lilas',
      subject: NoteSubject.lot,
      subjectId: '1a',
      kind: NoteKind.aFaire,
      date: day(-8),
      doneDate: day(-2),
      text: 'Faire réparer la fenêtre de la cuisine',
    ),
    ProjectNote(
      id: 'note-lot',
      buildingId: 'lilas',
      subject: NoteSubject.lot,
      subjectId: '1a',
      date: day(-4),
      text: 'Chaudière révisée. Joint de douche à surveiller.',
    ),
    ProjectNote(
      id: 'note-pret',
      buildingId: 'lilas',
      subject: NoteSubject.emprunt,
      subjectId: 'pret',
      kind: NoteKind.appel,
      date: day(-11),
      text: 'La banque accepte de revoir l’assurance à la date anniversaire.',
    ),
    VisitSheet(
      id: 'projet-gare',
      answers: const {
        'toiture': VisitAnswer(
          state: CheckState.moyen,
          note: 'Tuiles poreuses',
        ),
        'facade': VisitAnswer(state: CheckState.bon),
        'electricite': VisitAnswer(
          state: CheckState.aReprendre,
          note: 'Pas de terre au rez-de-chaussée',
        ),
        'secteur': VisitAnswer(state: CheckState.bon),
      },
      documents: const {
        'dpe': DocumentState.recu,
        'taxe': DocumentState.demande,
      },
    ),
    WorkProject(
      id: 'chantier-gare',
      buildingId: 'projet-gare',
      name: 'Remise en état des logements',
      contingencyPct: 10,
    ),
    WorkTask(
      id: 'gare-elec',
      projectId: 'chantier-gare',
      name: 'Rénovation complète (surface)',
      trade: 'Électricité',
      quantity: 95,
      unit: 'm²',
      unitPriceCents: 12000,
      budgetCents: 1140000,
      notes: 'Rez-de-chaussée et premier étage',
    ),
    WorkTask(
      id: 'gare-sdb',
      projectId: 'chantier-gare',
      name: 'Salle de bains complète',
      trade: 'Plomberie',
      quantity: 2,
      unit: 'u',
      unitPriceCents: 750000,
      budgetCents: 1500000,
    ),
    WorkTask(
      id: 'gare-peinture',
      projectId: 'chantier-gare',
      name: 'Murs et plafonds (surface peinte)',
      trade: 'Peinture',
      quantity: 380,
      unit: 'm²',
      unitPriceCents: 3200,
      budgetCents: 1216000,
    ),
    Opportunity(
      id: 'halles',
      buildingId: 'projet-halles',
      title: 'T3 près des Halles',
      status: OpportunityStatus.visite,
      city: 'Saint-Étienne',
      askingPriceCents: 9800000,
      surface: 64,
      lotCount: 1,
      rating: 3,
    ),
    Opportunity(
      id: 'mairie',
      buildingId: 'projet-mairie',
      title: 'Deux studios, place de la Mairie',
      searchId: 'recherche',
      city: 'Roanne',
      askingPriceCents: 7600000,
      lotCount: 2,
    ),
    Opportunity(
      id: 'verger',
      buildingId: 'projet-verger',
      title: 'Maison à diviser, le Verger',
      status: OpportunityStatus.visite,
      city: 'Montbrison',
      askingPriceCents: 21000000,
      surface: 180,
    ),
    Opportunity(
      id: 'moulin',
      buildingId: 'projet-moulin',
      title: 'Maison du Moulin',
      status: OpportunityStatus.analyse,
      city: 'Feurs',
      askingPriceCents: 16500000,
      surface: 140,
      onHoldSince: DateTime(2026, 11, 3),
      onHoldReason:
          'Le propriétaire ne vendra pas avant sa retraite, '
          'dans trois ou quatre ans',
    ),
    Simulation(
      id: 'simulation',
      name: 'Scénario de base',
      opportunityId: 'gare',
      buildingId: 'projet-gare',
      inputs: const RentabilityInputs(
        priceCents: 27000000,
        worksCents: 4500000,
        downPaymentCents: 4000000,
        monthlyRentCents: 265000,
        propertyTaxCents: 280000,
        insuranceCents: 60000,
      ),
    ),
    Simulation(
      id: 'simulation-meuble',
      name: 'Deux T2 meublés',
      opportunityId: 'gare',
      buildingId: 'projet-gare',
      workProjectIds: const ['chantier-gare'],
      rentLines: const [
        RentLine(label: 'T2 meublé A', surface: 42, rentCents: 56000),
        RentLine(label: 'T2 meublé B', surface: 40, rentCents: 54000),
        RentLine(label: 'Trois autres logements', rentCents: 180000),
      ],
      inputs: const RentabilityInputs(
        priceCents: 27000000,
        worksCents: 4500000,
        furnitureCents: 800000,
        downPaymentCents: 4000000,
        monthlyRentCents: 290000,
        propertyTaxCents: 280000,
        insuranceCents: 60000,
        regime: TaxRegime.lmnpReel,
      ),
      updatedAt: day(-2),
    ),
    Simulation(
      id: 'simulation-halles',
      name: 'Prix affiché',
      opportunityId: 'halles',
      buildingId: 'projet-halles',
      inputs: const RentabilityInputs(
        priceCents: 9800000,
        agencyFeesCents: 500000,
        worksCents: 2000000,
        bankFeesCents: 150000,
        downPaymentCents: 1500000,
        monthlyRentCents: 80000,
        regime: TaxRegime.sciIs,
        resalePriceCents: 16000000,
        resaleAtFirstTax: true,
        propertyTaxCents: 90000,
        insuranceCents: 15000,
        constructionMonths: 14,
        constructionMonthlyCents: 18000,
        maxLoanCents: 11000000,
        resaleFeesPct: 5,
        prepaymentPenaltyPct: 3,
        landSaleNetCents: 1200000,
      ),
    ),
    Acquisition(
      id: 'achat-gare',
      buildingId: 'projet-gare',
      priceCents: 27000000,
      notary: 'Maître Lambert',
      steps: [
        AcquisitionStep(
          kind: AcquisitionStepKind.compromis,
          plannedDate: day(20),
        ),
      ],
    ),
    Acquisition(
      id: 'achat',
      buildingId: 'clos',
      steps: [
        AcquisitionStep(kind: AcquisitionStepKind.acte, plannedDate: day(16)),
      ],
    ),
  ];
  final start = DateTime(y);
  data.addAll([
    AccountingBook(
      id: 'sci',
      regime: BookRegime.sciIs,
      treasury: TreasuryMode.banque512,
      startDate: start,
      openingDone: true,
      capitalPaidUp: true,
      partners: const [
        Partner(name: 'Alex Morel', shares: 60),
        Partner(name: 'Dominique Morel', shares: 40),
      ],
      opening: const [
        OpeningLine(
          id: 'terrain',
          account: '211500',
          label: 'Terrain',
          debitCents: 8000000,
          buildingId: 'lilas',
        ),
        OpeningLine(
          id: 'murs',
          account: '213100',
          label: 'Bâtiment',
          debitCents: 34000000,
          buildingId: 'lilas',
        ),
        OpeningLine(
          id: 'capital',
          account: '101000',
          label: 'Capital',
          creditCents: 9952000,
        ),
        OpeningLine(
          id: 'emprunt',
          account: '164000',
          creditCents: 32000000,
          loanId: 'pret',
        ),
        OpeningLine(
          id: 'honoraires',
          account: '408100',
          label: 'Honoraires du comptable',
          creditCents: 48000,
        ),
      ],
    ),
    AccountingBook(
      id: Company.personalId,
      startDate: start,
      ownerName: 'Alex Morel',
      openingDone: true,
      deferred: [TaxStock(year: y - 1, cents: 90000)],
      deficits: [TaxStock(year: y - 2, cents: 120000)],
      opening: const [
        OpeningLine(
          id: 'perso-terrain',
          account: '211500',
          label: 'Terrain Bellevue',
          debitCents: 1500000,
          buildingId: 'bellevue',
        ),
        OpeningLine(
          id: 'perso-murs',
          account: '213100',
          label: 'Murs Bellevue',
          debitCents: 9000000,
          buildingId: 'bellevue',
        ),
        OpeningLine(
          id: 'perso-capital',
          account: '101000',
          label: 'Capital',
          creditCents: 10500000,
        ),
      ],
    ),
    for (final (id, account, label, cents) in const [
      ('perso-terrain', '211500', 'Terrain Bellevue', 1500000),
      ('perso-murs', '213100', 'Murs Bellevue', 9000000),
    ])
      FixedAsset(
        id: 'immo-$id',
        companyId: Company.personalId,
        buildingId: 'bellevue',
        account: account,
        label: label,
        valueCents: cents,
        acquiredOn: start,
        inServiceOn: start,
        years: account == '213100' ? 30 : 0,
        openingLineId: id,
      ),
    for (final (id, account, label, cents, place) in const [
      ('loyers', '706100', 'Loyers de l’année', -780000, 'bellevue'),
      ('entretien', '615200', 'Entretien', 410000, 'bellevue'),
      ('compta', '622600', 'Honoraires du comptable', 48000, null),
    ])
      JournalEntry(
        id: 'perso-$id',
        companyId: Company.personalId,
        fiscalYear: y,
        journal: JournalCode.od,
        date: start,
        label: label,
        origin: EntryOrigin.manuelle,
        originId: 'perso-$id',
        lines: [
          EntryLine.signed(account, cents, buildingId: place),
          EntryLine.signed('108000', -cents, buildingId: place),
        ],
      ),
    FixedAsset(
      id: 'immo-terrain',
      companyId: 'sci',
      buildingId: 'lilas',
      account: '211500',
      label: 'Terrain',
      valueCents: 8000000,
      acquiredOn: DateTime(y - 2, 4),
      inServiceOn: DateTime(y - 2, 4),
      openingLineId: 'terrain',
    ),
    FixedAsset(
      id: 'immo-murs',
      companyId: 'sci',
      buildingId: 'lilas',
      account: '213100',
      label: 'Gros œuvre',
      valueCents: 30000000,
      acquiredOn: DateTime(y - 2, 4),
      inServiceOn: DateTime(y - 2, 4),
      years: 50,
      openingLineId: 'murs',
    ),
    FiscalClosing(
      companyId: 'sci',
      year: y,
      partnerRate: 300,
      partnerMaxRate: 400,
      taxAdjustments: const [
        TaxAdjustment(label: 'Majoration de retard', cents: 4500),
      ],
    ),
    Expense(
      id: 'chantier',
      companyId: 'sci',
      supplier: 'Toitures Martin',
      label: 'Réfection de la toiture',
      invoiceDate: start,
      paymentDate: start,
      totalCents: 1240000,
      payer: PayerKind.entite,
      noReceiptReason: 'Exemple',
      state: ExpenseState.validee,
      lines: const [
        ExpenseLine(
          category: ExpenseCategory.chantierEnCours,
          buildingId: 'lilas',
          amountCents: 1240000,
        ),
      ],
    ),
    for (final (i, (d, cents, label)) in [
      (DateTime(y, 1, 5), -182333, 'PRLV BANQUE DU FOREZ ECHEANCE PRET'),
      (day(-35), -31500, 'PRLV SEPA SYNDIC DU PARC'),
      (day(-15), -8990, 'CARTE QUINCAILLERIE DU CENTRE LYON'),
      (day(-1), 250000, 'VIR INST DOMINIQUE MOREL'),
    ].indexed)
      BankLine(
        id: 'ligne$i',
        companyId: 'sci',
        account: 'Compte bancaire',
        date: d,
        amountCents: cents,
        label: label,
      ),
    LoanOperation(
      id: LoanOperation.monthId('pret', DateTime(y, 1, 5)),
      loanId: 'pret',
      date: DateTime(y, 1, 5),
      principalCents: 132000,
      interestCents: 44000,
      insuranceCents: 6333,
    ),
    JournalEntry(
      id: JournalEntry.slotId('sci', y, 1),
      companyId: 'sci',
      fiscalYear: y,
      number: 1,
      journal: JournalCode.od,
      date: start,
      label: 'Frais de tenue de compte',
      origin: EntryOrigin.manuelle,
      originId: 'frais',
      lines: const [
        EntryLine(account: '627000', debitCents: 1200),
        EntryLine(account: '512000', creditCents: 1200),
      ],
    ),
    JournalEntry(
      id: 'avance',
      companyId: Company.personalId,
      fiscalYear: y,
      journal: JournalCode.bq,
      date: start,
      label: "Remboursement d'une avance",
      origin: EntryOrigin.manuelle,
      originId: 'avance',
      lines: const [
        EntryLine(
          account: '467000',
          debitCents: 12000,
          auxId: 'camille roy',
          auxLabel: 'Camille Roy',
        ),
        EntryLine(account: '108000', creditCents: 12000),
      ],
    ),
  ]);
  for (final e in data) {
    final type = allEntityTypes.firstWhere((t) => t.store == _store(e));
    await container.read(repositoryProvider(type)).save(e);
  }
}

String _store(Entity e) => switch (e) {
  Company() => companyType.store,
  Building() => buildingType.store,
  Property() => propertyType.store,
  Tenant() => tenantType.store,
  Lease() => leaseType.store,
  InspectionList() => inspectionListType.store,
  Inspection() => inspectionType.store,
  RentPayment() => paymentType.store,
  WorkProject() => workProjectType.store,
  WorkTask() => workTaskType.store,
  WorkExpense() => workExpenseType.store,
  Acquisition() => acquisitionType.store,
  Contact() => contactType.store,
  Loan() => loanType.store,
  Charge() => chargeType.store,
  Expense() => expenseType.store,
  RecurringExpense() => recurringExpenseType.store,
  SearchMandate() => searchMandateType.store,
  Opportunity() => opportunityType.store,
  Simulation() => simulationType.store,
  ProjectNote() => projectNoteType.store,
  VisitSheet() => visitSheetType.store,
  AccountingBook() => accountingBookType.store,
  LoanOperation() => loanOperationType.store,
  FixedAsset() => fixedAssetType.store,
  FiscalClosing() => fiscalClosingType.store,
  BankLine() => bankLineType.store,
  JournalEntry(:final isValidated) =>
    isValidated ? journalEntryType.store : manualEntryType.store,
  _ => throw ArgumentError('$e'),
};
