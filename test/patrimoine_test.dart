import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/data/entity.dart';
import 'package:gestion_locative/data/entity_type.dart';
import 'package:gestion_locative/data/sembast_repository.dart';
import 'package:gestion_locative/domain/finance/rentability.dart';
import 'package:gestion_locative/data/settings_repository.dart';
import 'package:gestion_locative/data/sync/sync_queue.dart';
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
import 'package:gestion_locative/modules/depenses/models/receipt.dart';
import 'package:gestion_locative/modules/depenses/models/recurring_expense.dart';
import 'package:gestion_locative/modules/entities.dart';
import 'package:gestion_locative/modules/financement/models/loan.dart';
import 'package:gestion_locative/modules/location/models/inspection.dart';
import 'package:gestion_locative/modules/location/models/lease.dart';
import 'package:gestion_locative/modules/location/models/rent_payment.dart';
import 'package:gestion_locative/modules/location/models/tenant.dart';
import 'package:gestion_locative/modules/location/receipts/receipt_service.dart';
import 'package:gestion_locative/modules/parametres/models/landlord_settings.dart';
import 'package:gestion_locative/modules/patrimoine/lot_migration.dart';
import 'package:gestion_locative/modules/patrimoine/models/building.dart';
import 'package:gestion_locative/modules/patrimoine/models/property.dart';
import 'package:gestion_locative/modules/prospection/models/listing.dart';
import 'package:gestion_locative/modules/prospection/models/opportunity.dart';
import 'package:gestion_locative/modules/prospection/models/prospect_settings.dart';
import 'package:gestion_locative/modules/prospection/models/listing_checks.dart';
import 'package:gestion_locative/modules/prospection/models/market_sales.dart';
import 'package:gestion_locative/modules/prospection/models/public_rents.dart';
import 'package:gestion_locative/modules/prospection/models/received_mail.dart';
import 'package:gestion_locative/modules/prospection/models/study_settings.dart';
import 'package:gestion_locative/modules/prospection/models/travel_table.dart';
import 'package:gestion_locative/modules/prospection/models/project_note.dart';
import 'package:gestion_locative/modules/prospection/models/search_mandate.dart';
import 'package:gestion_locative/modules/prospection/models/simulation.dart';
import 'package:gestion_locative/modules/prospection/models/visit_sheet.dart';
import 'package:gestion_locative/modules/prospection/opportunity_contacts.dart';
import 'package:gestion_locative/modules/societes/landlord_migration.dart';
import 'package:gestion_locative/modules/societes/models/company.dart';
import 'package:gestion_locative/modules/travaux/models/work_expense.dart';
import 'package:gestion_locative/modules/travaux/models/work_project.dart';
import 'package:gestion_locative/modules/travaux/models/work_task.dart';
import 'package:gestion_locative/services/gmail_service.dart';
import 'package:sembast/sembast_memory.dart';

void main() {
  group('Registre des entités', () {
    test('codes et préfixes serveur uniques, codes historiques intacts', () {
      final codes = allEntityTypes.map((t) => t.sync.code).toList();
      final prefixes = allEntityTypes.map((t) => t.sync.prefix).toList();
      final stores = allEntityTypes.map((t) => t.store).toList();
      expect(codes.toSet().length, codes.length);
      expect(prefixes.toSet().length, prefixes.length);
      expect(stores.toSet().length, stores.length);
      expect(codes, isNot(contains(SyncType.settings.code)));
      // Ne jamais changer : ce sont les valeurs déjà enregistrées.
      expect(propertyType.store, 'properties');
      expect(propertyType.sync.code, 'bien');
      expect(tenantType.sync.code, 'locataire');
      expect(leaseType.sync.code, 'bail');
      expect(paymentType.sync.code, 'paiement');
      for (final t in allEntityTypes) {
        expect(SyncType.fromCode(t.sync.code), same(t.sync));
        // Préfixe d'une lettre (historique) ou chiffre + lettre (nouveau).
        expect(t.sync.prefix, matches(RegExp(r'^([a-z]|[0-9][a-z])$')));
      }
    });

    test('identifiant serveur à préfixe de 2 caractères : 15 caractères', () {
      const uuid = '0e302948-9fb5-4ae6-b930-a096a99e52ad';
      final id = remoteId(buildingType.sync, uuid);
      expect(id, '0b0e3029489fb54');
      expect(id.length, 15);
    });

    test('chaque entité fait l\'aller-retour JSON', () {
      // Une nouvelle entité du registre doit avoir son échantillon ici.
      final samples = <EntityType, Entity>{
        companyType: Company(id: 'c', name: 'SCI', kind: CompanyKind.sciIs),
        buildingType: Building(id: 'b', name: 'Immeuble', companyId: 'c'),
        propertyType: Property(id: 'p', name: 'Lot', buildingId: 'b'),
        tenantType: Tenant(id: 't', lastName: 'Durand'),
        leaseType: Lease(
          depositReceivedOn: DateTime(2025, 2, 3),
          id: 'l',
          propertyId: 'p',
          tenantIds: const ['t'],
          startDate: DateTime(2026),
          rentCents: 50000,
        ),
        inspectionListType: InspectionList(
          id: 'p',
          content: const InspectionContent(
            rooms: [
              InspectionRoom(
                key: 'r',
                name: 'Séjour',
                items: [InspectionItem(key: 'i', label: 'Murs')],
              ),
            ],
            meters: [InspectionItem(key: 'c', label: 'Eau', reference: '12')],
          ),
        ),
        inspectionType: Inspection(
          id: 'edl',
          leaseId: 'l',
          propertyId: 'p',
          kind: InspectionKind.sortie,
          date: DateTime(2026, 6, 30),
          place: 'Lyon',
          observations: 'RAS',
          representative: 'Agence',
          newAddress: '1 rue Neuve',
          entryDate: DateTime(2025),
          content: const InspectionContent(
            furniture: [
              InspectionItem(
                key: 'm',
                label: 'Chaise',
                quantity: 4,
                condition: ItemCondition.usage,
                note: 'Rayée',
              ),
            ],
            keys: [InspectionItem(key: 'k', label: 'Entrée', value: '2')],
          ),
        ),
        paymentType: RentPayment(
          id: 'r',
          leaseId: 'l',
          propertyId: 'p',
          year: 2026,
          month: 1,
          rentCents: 50000,
          chargesCents: 0,
          paidCents: 50000,
          paymentDate: DateTime(2026, 1, 5),
          receiptNumber: '2026-001',
        ),
        searchMandateType: SearchMandate(
          id: 's',
          name: 'Rapport Nantes',
          budgetMaxCents: 30000000,
          minYieldPct: 8,
        ),
        opportunityType: Opportunity(
          id: 'o',
          title: 'Immeuble 4 lots',
          searchId: 's',
          status: OpportunityStatus.visite,
          askingPriceCents: 25000000,
          surface: 180,
          visits: [Visit(date: DateTime(2026, 12, 1), notes: 'Toiture OK')],
          mainSimulationId: 'sim',
        ),
        simulationType: Simulation(
          id: 'sim',
          name: 'Prix affiché',
          opportunityId: 'o',
          inputs: const RentabilityInputs(priceCents: 25000000),
          rentLines: const [
            RentLine(label: 'T2', surface: 41.5, rentCents: 52000),
          ],
          workProjectIds: const ['ch'],
        ),
        projectNoteType: ProjectNote(
          id: 'no',
          buildingId: 'b',
          kind: NoteKind.aFaire,
          text: 'Rappeler l’agence',
          date: DateTime(2026, 12, 2),
          dueDate: DateTime(2026, 12, 9),
          doneDate: DateTime(2026, 12, 8),
          pinned: true,
          files: const [
            NoteFile(id: 'f', fileName: 'toit.jpg', mimeType: 'image/jpeg'),
          ],
        ),
        visitSheetType: VisitSheet(
          id: 'b',
          answers: const {
            'toiture': VisitAnswer(
              state: CheckState.aReprendre,
              note: 'Tuiles cassées',
            ),
          },
          documents: const {'dpe': DocumentState.recu},
        ),
        loanType: Loan(
          bankSchedule: [
            (
              date: DateTime(2026, 1, 5),
              principalCents: 15200,
              interestCents: 12800,
              insuranceCents: 1600,
            ),
          ],
          id: 'pret',
          label: 'Prêt immeuble',
          bank: 'Banque',
          companyId: 'sci',
          buildingId: 'b',
          principalCents: 20000000,
          annualRatePct: 3.6,
          years: 20,
          insuranceRatePct: 0.3,
          startDate: DateTime(2026, 3, 5),
        ),
        workProjectType: WorkProject(
          id: 'ch',
          buildingId: 'b',
          propertyId: 'p',
          name: 'Rénovation T2',
          status: WorkProjectStatus.enCours,
          budgetCents: 3000000,
          contingencyPct: 10,
          startDate: DateTime(2026, 2, 1),
          endDate: DateTime(2026, 4, 30),
        ),
        workTaskType: WorkTask(
          id: 'ta',
          projectId: 'ch',
          name: 'Salle de bains',
          trade: 'Plomberie',
          contactId: 'ct',
          startDate: DateTime(2026, 2, 1),
          endDate: DateTime(2026, 2, 20),
          progress: 40,
          budgetCents: 800000,
          quantity: 1,
          unit: 'u',
          unitPriceCents: 800000,
        ),
        workExpenseType: WorkExpense(
          id: 'dv',
          projectId: 'ch',
          label: 'Devis salle de bains',
          kind: ExpenseKind.devis,
          status: ExpenseStatus.accepte,
          taskId: 'ta',
          contactId: 'ct',
          amountCents: 750000,
          date: DateTime(2026, 1, 20),
        ),
        chargeType: Charge(
          id: 'cg',
          buildingId: 'b1',
          propertyId: 'p1',
          category: ChargeCategory.taxeFonciere,
          label: 'Taxe foncière 2026',
          amountCents: 125000,
          date: DateTime(2026, 10, 15),
          notes: 'Avis reçu en août',
        ),
        expenseType: Expense(
          openingLineId: 'dette',
          id: 'dp',
          companyId: 'c',
          supplier: 'Syndic',
          contactId: 'ct',
          label: 'Appel T1',
          invoiceNumber: 'F1',
          invoiceDate: DateTime(2026, 1, 2),
          paymentDate: DateTime(2026, 1, 5),
          dueDate: DateTime(2026, 1, 31),
          totalCents: 21000,
          payer: PayerKind.personne,
          payerName: 'Alex',
          state: ExpenseState.validee,
          lines: [
            ExpenseLine(
              category: ExpenseCategory.syndicCourant,
              buildingId: 'b1',
              propertyId: 'p1',
              amountCents: 20000,
              recoverableCents: 8000,
              periodStart: DateTime(2026, 1, 1),
              periodEnd: DateTime(2026, 3, 31),
              decision: CapitalDecision(
                capitalized: false,
                reason: 'Réparation',
                by: 'Alex',
                date: DateTime(2026, 1, 5),
              ),
            ),
            const ExpenseLine(general: true, amountCents: 1000),
          ],
          receiptIds: const ['j'],
          noReceiptReason: 'Perdu',
          workProjectId: 'ch',
          taskId: 'ta',
          quoteId: 'dv',
          recurringId: 'mr',
          loanClaim: 'Remboursé',
          expectedFile: 'appel.pdf',
          legacyType: 'journal',
          legacyId: 'x',
          notes: 'Note',
        ),
        receiptType: Receipt(
          id: 'j',
          fileName: 'Syndic - 02-01-2026.pdf',
          mimeType: 'application/pdf',
          sha256: 'abc',
          size: 12,
        ),
        recurringExpenseType: RecurringExpense(
          automatic: true,
          noReceiptReason: 'Avis annuel',
          id: 'mr',
          companyId: 'c',
          supplier: 'Assureur',
          amountCents: 2400,
          everyMonths: 3,
          startDate: DateTime(2026, 1, 5),
          endDate: DateTime(2027, 1, 5),
          line: const ExpenseLine(
            category: ExpenseCategory.assurancePno,
            buildingId: 'b1',
          ),
          payer: PayerKind.entite,
          skipped: const ['2026-04-05'],
        ),
        accountingBookType: AccountingBook(
          id: 'co',
          regime: BookRegime.sciIs,
          treasury: TreasuryMode.banque512,
          startDate: DateTime(2026),
          ownerName: 'Alex',
          acquisitionFees: AcquisitionFees.charges,
          openingDone: true,
          opening: const [
            OpeningLine(
              id: 'dette',
              account: '164000',
              label: 'Prêt',
              creditCents: 100,
              buildingId: 'b',
              loanId: 'x',
            ),
          ],
        ),
        fixedAssetType: FixedAsset(
          id: 'im',
          companyId: 'co',
          buildingId: 'b',
          propertyId: 'p',
          account: '213500',
          label: 'Cuisine',
          valueCents: 500000,
          acquiredOn: DateTime(2026, 2, 1),
          inServiceOn: DateTime(2026, 3, 1),
          years: 10,
          annualCents: 50000,
          partOfPremises: false,
          sources: const [
            AssetSource(expenseId: 'e', line: 1, amountCents: 500000),
          ],
          openingLineId: 'o',
          priorCents: 1000,
          disposedOn: DateTime(2028),
          disposal: DisposalKind.vente,
          salePriceCents: 200000,
          disposalReason: 'Remplacée',
          notes: 'Note',
        ),
        bankLineType: BankLine(
          id: 'bl',
          companyId: 'co',
          account: 'Compte',
          date: DateTime(2026, 3, 4),
          amountCents: -1250,
          label: 'CB',
          balanceCents: 100,
          links: const [(kind: BankLinkKind.depense, id: 'e')],
          ignoredReason: '',
        ),
        fiscalClosingType: FiscalClosing(
          companyId: 'co',
          year: 2026,
          excluded: const {'k': 'Motif'},
          extra: const [
            ManualAdjustment(
              id: 'x',
              kind: AdjustmentKind.chargeAvance,
              label: 'Assurance',
              account: '616100',
              amountCents: 100,
              buildingId: 'b',
            ),
          ],
          loanBalances: const {'l': 5},
          bankCents: 12,
          rulesCheckedOn: DateTime(2027, 1, 3),
        ),
        journalEntryType: JournalEntry(
          id: 'ec',
          companyId: 'co',
          fiscalYear: 2026,
          number: 1,
          journal: JournalCode.ha,
          date: DateTime(2026, 3, 1),
          piece: 'F1',
          label: 'Entretien',
          origin: EntryOrigin.depense,
          originId: 'e',
          note: 'Motif',
          lines: const [
            EntryLine(
              account: '615200',
              debitCents: 100,
              buildingId: 'b',
              propertyId: 'p',
            ),
            EntryLine(
              account: '401000',
              creditCents: 100,
              auxId: 'f',
              auxLabel: 'F',
              letter: 'e',
            ),
          ],
        ),
        manualEntryType: JournalEntry(
          id: 'man',
          companyId: 'co',
          fiscalYear: 2026,
          journal: JournalCode.od,
          date: DateTime(2026, 3, 1),
          label: 'Avance',
          origin: EntryOrigin.manuelle,
          originId: 'man',
          lines: const [
            EntryLine(account: '467000', debitCents: 100),
            EntryLine(account: '108000', creditCents: 100),
          ],
        ),
        loanOperationType: LoanOperation(
          id: 'op',
          loanId: 'x',
          kind: LoanOperationKind.deblocage,
          date: DateTime(2026, 3, 1),
          principalCents: 100000,
          expenseIds: const ['e'],
          notes: 'Appel 1',
        ),
        checkDismissalType: CheckDismissal(id: 'al', reason: 'Exonéré'),
        contactType: Contact(
          id: 'ct',
          name: 'Paul Martin',
          company: 'Martin Plomberie',
          role: ContactRole.artisan,
          trades: 'plomberie, chauffage',
          phone: '06 00 00 00 00',
          rating: 4,
        ),
        acquisitionType: Acquisition(
          id: 'acq',
          buildingId: 'b',
          priceCents: 25000000,
          steps: [
            AcquisitionStep(
              kind: AcquisitionStepKind.compromis,
              doneDate: DateTime(2026, 1, 15),
              notes: 'Chez le notaire',
            ),
          ],
        ),
        studySettingsType: StudySettings(
          rules: [
            CommuneRule(
              city: 'Aigremont',
              zones: 'UA',
              extraUnit: ExtraUnitRule.refuse,
              note: 'n',
              parking: 'p',
              source: 's',
              readAt: DateTime(2026, 12, 25),
              confirmed: true,
            ),
          ],
          values: const {'loanRate': 4.1, 'targetYield': 8},
          withAccounting: false,
          rents: [
            RentReference(
              city: 'Aigremont',
              centsPerSqm: 950,
              house: false,
              minArea: 30,
              date: DateTime(2026, 12, 1),
            ),
          ],
          usablePct: const {'garage': 60},
          dictionary: const {
            'espace:cave': ['cave'],
          },
          priceGridUrl: 'https://example.com/prix',
        ),
        publicRentsType: PublicRents(
          year: 2025,
          communes: const {
            '99001': {'house': 800},
          },
        ),
        marketSalesType: MarketSales(
          cityCode: '99001',
          nearby: const ['99002'],
          sales: [
            MarketSale(
              date: DateTime(2025, 3, 2),
              house: true,
              area: 90,
              priceCents: 15000000,
            ),
          ],
        ),
        receivedMailType: ReceivedMail(
          id: 'mail',
          from: 'Alerte <alerte@example.com>',
          subject: 'Nouvelle annonce',
          text: 'Maison',
          handled: true,
          readerVersion: 1,
          listingIds: ['an'],
          others: 2,
          moreUrl: 'https://www.example.com/recherche',
          receivedAt: DateTime(2026, 12, 25, 10),
        ),
        mailboxStatusType: MailboxStatus(
          error: 'Relevé impossible',
          added: 2,
          checkedAt: DateTime(2026, 12, 25, 10),
        ),
        listingType: Listing(
          id: 'an',
          type: ListingType.maison,
          city: 'Fontbelle',
          prices: [
            PricePoint(date: DateTime(2026, 9), priceCents: 16000000),
            PricePoint(date: DateTime(2026, 11), priceCents: 12900000),
          ],
          livingArea: 98.3,
          coOwnership: false,
          existingUnits: 0,
          condition: ListingCondition.aRenover,
          spaces: const [
            ListingSpace(
              type: 'grange',
              excerpt: 'grange',
              usablePct: 40,
              inLiving: null,
              confirmed: true,
            ),
          ],
          worksClues: const [ListingClue(type: 'fioul', confirmed: true)],
          removedFindings: const ['espace:cave'],
          notSameAs: const ['autre'],
          checks: ListingChecks(
            key: 'insee:99001',
            zones: const [
              PluZone(code: 'UA', label: 'Centre', kind: 'U', url: 'https://a'),
            ],
            risks: const [
              PlaceRisk(key: 'radon', label: 'Radon', status: 'Faible'),
            ],
            risksUrl: 'https://b',
            chosenZone: 'UA',
            verified: true,
            at: DateTime(2026, 12, 25),
          ),
          dismissedAt: DateTime(2026, 12, 25),
          study: const ListingStudy(
            units: {
              'A': [StudyUnit(area: 40, rentCents: 45000)],
            },
            rentCentsPerSqm: 1000,
            extras: [StudyExtra(label: 'Toiture', cents: 100000)],
            withAccounting: false,
            frozen: {'at': '2026-12-25T00:00:00.000'},
          ),
          divisionClues: const [ListingClue(type: 'compteurs', excerpt: 'x')],
          toCheck: const ['Assainissement'],
          sources: [
            ListingSource(
              url: 'https://www.example.com/1',
              firstSeen: DateTime(2026, 9),
              lastSeen: DateTime(2026, 11),
            ),
          ],
          stage: ListingStage.ecartee,
          dismissalReason: DismissalReason.values.first,
          place: const ListingPlace(query: 'q', lon: 2.4, lat: 47, minutes: 12),
          origins: const {'livingArea': ValueOrigin.utilisateur},
        ),
        prospectSettingsType: ProspectSettings(
          originLabel: 'Mairie',
          originLon: 2.4,
          originLat: 47,
          departments: const ['2A', '99'],
          correction: 1.1,
          excluded: const ['99001'],
          included: const ['99002'],
        ),
        travelTableType: TravelTable(
          originLon: 2.4,
          originLat: 47,
          communes: const [
            CommuneTravel(code: '99001', name: 'Fontbelle', lon: 2.4, lat: 47),
          ],
          outlines: const {
            25: [(2.4, 47.1), (2.5, 47.0), (2.3, 46.9)],
          },
        ),
      };
      expect(samples.keys.toSet(), allEntityTypes.toSet());
      for (final e in samples.entries) {
        final json = e.value.toJson();
        expect(e.key.fromJson(json).toJson(), json, reason: e.key.store);
      }
    });
  });

  group('Migration des biens vers les immeubles', () {
    late Database db;
    late SembastRepository<Property> lots;
    late SembastRepository<Building> buildings;
    late SembastRepository<Company> companies;

    setUp(() async {
      db = await newDatabaseFactoryMemory().openDatabase('migration');
      lots = SembastRepository(db, 'properties', Property.fromJson);
      buildings = SembastRepository(db, 'buildings', Building.fromJson);
      companies = SembastRepository(db, 'companies', Company.fromJson);
    });

    Future<int> migrate() => assignLotsToBuildings(
      lots: lots,
      buildings: buildings,
      companies: companies,
    );

    test('un immeuble en nom propre par ancien bien, idempotent', () async {
      await lots.save(
        Property(
          id: 'p1',
          name: 'T2 Centre',
          address: '12 rue Victor Hugo',
          city: 'Nantes',
          purchasePriceCents: 15000000,
        ),
      );
      await lots.save(Property(id: 'p2', name: 'Studio'));

      expect(await migrate(), 2);
      final all = await buildings.getAll();
      expect(all.length, 2);
      final b1 = all.firstWhere((b) => b.name == 'T2 Centre');
      expect(b1.companyId, Company.personalId);
      expect(b1.address, '12 rue Victor Hugo');
      expect(b1.purchasePriceCents, 15000000);
      expect((await lots.getById('p1'))!.buildingId, b1.id);
      final personal = await companies.getById(Company.personalId);
      expect(personal!.isPersonal, isTrue);

      expect(await migrate(), 0);
      expect((await buildings.getAll()).length, 2);
    });

    test('même identifiant d\'immeuble sur tous les appareils', () {
      expect(buildingIdForLegacyLot('p1'), buildingIdForLegacyLot('p1'));
      expect(buildingIdForLegacyLot('p1'), isNot(buildingIdForLegacyLot('p2')));
    });

    test(
      'lot perdu par une ancienne version : rattaché au même immeuble',
      () async {
        await lots.save(Property(id: 'p1', name: 'T2'));
        await migrate();
        final id = (await lots.getById('p1'))!.buildingId;
        // Une ancienne version réenregistre le bien sans buildingId.
        await lots.save(Property(id: 'p1', name: 'T2 modifié'));
        await migrate();
        expect((await lots.getById('p1'))!.buildingId, id);
        expect((await buildings.getAll()).length, 1);
      },
    );

    test('rien à faire sans ancien bien : pas de société créée', () async {
      await lots.save(Property(id: 'p1', name: 'T2', buildingId: 'b'));
      expect(await migrate(), 0);
      expect(await companies.getAll(), isEmpty);
    });
  });

  group('Bailleur des quittances', () {
    late ReceiptService service;
    late SembastRepository<Company> companies;
    const landlord = LandlordSettings(
      name: 'Jean Bailleur',
      address: '1 rue du Port',
      postalCode: '44000',
      city: 'Nantes',
    );

    setUp(() async {
      final db = await newDatabaseFactoryMemory().openDatabase('issuer');
      final settings = SettingsRepository(db);
      await settings.save(landlord);
      companies = SembastRepository(db, 'companies', Company.fromJson);
      final buildings = SembastRepository(db, 'buildings', Building.fromJson);
      await companies.save(
        Company(
          id: 'sci',
          name: 'SCI Les Tilleuls',
          address: '5 place Royale',
          postalCode: '44000',
          city: 'Nantes',
          managerName: 'Jean Bailleur',
        ),
      );
      await companies.save(
        Company(
          id: Company.personalId,
          name: 'Nom propre',
          kind: CompanyKind.personal,
          managerName: 'Marie Perso',
          address: '3 rue du Domicile',
          postalCode: '42000',
          city: 'Saint-Étienne',
        ),
      );
      await buildings.save(Building(id: 'b-sci', name: 'A', companyId: 'sci'));
      await buildings.save(
        Building(id: 'b-perso', name: 'B', companyId: Company.personalId),
      );
      service = ReceiptService(
        payments: SembastRepository(db, 'payments', RentPayment.fromJson),
        properties: SembastRepository(db, 'properties', Property.fromJson),
        tenants: SembastRepository(db, 'tenants', Tenant.fromJson),
        leases: SembastRepository(db, 'leases', Lease.fromJson),
        buildings: buildings,
        companies: companies,
        settings: settings,
        gmail: GmailService(settings),
      );
    });

    test('immeuble d\'une SCI : la société, signée par son gérant', () async {
      final issuer = await service.issuerFor(
        Property(id: 'p', name: 'T2', buildingId: 'b-sci'),
        landlord,
      );
      expect(issuer.name, 'SCI Les Tilleuls');
      expect(issuer.address, '5 place Royale');
      expect(
        issuer.signatory,
        'Je soussigné(e) Jean Bailleur, agissant pour le compte de '
        'SCI Les Tilleuls',
      );
    });

    test(
      'nom propre ou lot sans immeuble : la personne de la fiche Nom propre',
      () async {
        for (final p in [
          Property(id: 'p', name: 'T2', buildingId: 'b-perso'),
          Property(id: 'p', name: 'T2'),
        ]) {
          final issuer = await service.issuerFor(p, landlord);
          expect(issuer.name, 'Marie Perso');
          expect(issuer.address, '3 rue du Domicile');
          expect(issuer.postalCity, '42000 Saint-Étienne');
          expect(issuer.signatory, 'Je soussigné(e) Marie Perso');
        }
      },
    );

    test('sans fiche Nom propre : les anciens Paramètres', () async {
      await companies.delete(Company.personalId);
      final issuer = await service.issuerFor(
        Property(id: 'p', name: 'T2'),
        landlord,
      );
      expect(issuer.name, 'Jean Bailleur');
    });
  });

  group('bailleur des Paramètres vers la fiche Nom propre', () {
    test('recopie une seule fois, sans écraser, garde le Gmail', () async {
      final db = await newDatabaseFactoryMemory().openDatabase('move');
      final settings = SettingsRepository(db);
      final companies = SembastRepository(db, 'companies', Company.fromJson);
      await settings.save(
        const LandlordSettings(
          name: 'Marie Perso',
          address: '3 rue du Domicile',
          postalCode: '42000',
          city: 'Saint-Étienne',
          email: 'gmail@example.fr',
          googleClientId: 'x',
        ),
      );
      await companies.save(
        Company(
          id: Company.personalId,
          name: 'Nom propre',
          kind: CompanyKind.personal,
          city: 'Lyon',
        ),
      );

      expect(
        await moveLandlordToPersonalCompany(
          companies: companies,
          settings: settings,
        ),
        isTrue,
      );
      final me = (await companies.getById(Company.personalId))!;
      expect(me.landlordName, 'Marie Perso');
      expect(me.address, '3 rue du Domicile');
      expect(me.city, 'Lyon'); // déjà renseigné : conservé
      expect(me.email, 'gmail@example.fr');
      final s = await settings.get();
      expect(s.name, isEmpty);
      expect(s.email, 'gmail@example.fr');
      expect(s.googleClientId, 'x');

      expect(
        await moveLandlordToPersonalCompany(
          companies: companies,
          settings: settings,
        ),
        isFalse,
      );
    });

    test('crée la fiche Nom propre si elle n’existe pas', () async {
      final db = await newDatabaseFactoryMemory().openDatabase('move2');
      final settings = SettingsRepository(db);
      final companies = SembastRepository(db, 'companies', Company.fromJson);
      await settings.save(const LandlordSettings(name: 'Marie Perso'));
      await moveLandlordToPersonalCompany(
        companies: companies,
        settings: settings,
      );
      final me = await companies.getById(Company.personalId);
      expect(me?.isPersonal, isTrue);
      expect(me?.landlordName, 'Marie Perso');
    });
  });

  test('fiche Nom propre créée si un immeuble y fait référence', () async {
    final db = await newDatabaseFactoryMemory().openDatabase('ensure');
    final companies = SembastRepository(db, 'companies', Company.fromJson);
    final sci = Building(id: 'a', name: 'A', companyId: 'sci');
    expect(
      await ensurePersonalCompany(companies: companies, buildings: [sci]),
      isFalse,
    );
    final perso = Building(id: 'b', name: 'B', companyId: Company.personalId);
    expect(
      await ensurePersonalCompany(
        companies: companies,
        buildings: [sci, perso],
      ),
      isTrue,
    );
    expect((await companies.getById(Company.personalId))?.isPersonal, isTrue);
    expect(
      await ensurePersonalCompany(companies: companies, buildings: [perso]),
      isFalse,
    );
  });

  test('dupliquer une simulation : mêmes hypothèses, nouvel id', () {
    final sim = Simulation(
      id: 's1',
      name: 'Prix affiché',
      opportunityId: 'o1',
      inputs: const RentabilityInputs(
        priceCents: 20000000,
        agencyFeesCents: 1000000,
        loanYears: 20,
      ),
      notes: 'SCI à l’IS',
    );
    final copy = sim.duplicate(id: 's2');
    expect(copy.id, 's2');
    expect(copy.name, 'Prix affiché (copie)');
    expect(copy.opportunityId, 'o1');
    expect(copy.notes, 'SCI à l’IS');
    expect(copy.inputs.toJson(), sim.inputs.toJson());
  });

  group('contacts des pistes dans l’annuaire', () {
    late SembastRepository<Contact> contacts;
    late SembastRepository<Opportunity> opps;
    var n = 0;

    setUp(() async {
      final db = await newDatabaseFactoryMemory().openDatabase('c${n++}');
      contacts = SembastRepository(db, 'contacts', Contact.fromJson);
      opps = SembastRepository(db, 'opportunities', Opportunity.fromJson);
    });

    test('nouveau contact créé, puis relié sans doublon', () async {
      final o = Opportunity(id: 'o1', title: 'Immeuble Test');
      final id = await linkOpportunityContact(
        contacts: contacts,
        opportunity: o,
        name: 'Julie Agent',
        phone: '06 00 00 00 10',
      );
      expect(id, contactIdForOpportunity('o1'));
      final c = (await contacts.getById(id!))!;
      expect(c.role, ContactRole.agent);
      expect(c.phone, '06 00 00 00 10');

      // Autre piste, même personne : la fiche existante est reprise.
      final id2 = await linkOpportunityContact(
        contacts: contacts,
        opportunity: Opportunity(id: 'o2', title: 'Autre'),
        name: 'julie agent',
        phone: '',
      );
      expect(id2, id);
      expect(await contacts.getAll(), hasLength(1));
    });

    test('fiche choisie : le téléphone est mis à jour', () async {
      await contacts.save(
        Contact(id: 'k', name: 'Paul Vendeur', role: ContactRole.vendeur),
      );
      final id = await linkOpportunityContact(
        contacts: contacts,
        opportunity: Opportunity(id: 'o1', title: 'T'),
        name: 'Paul Vendeur',
        phone: '07 00 00 00 20',
        contactId: 'k',
      );
      expect(id, 'k');
      expect((await contacts.getById('k'))!.phone, '07 00 00 00 20');
    });

    test('pistes existantes reliées une seule fois', () async {
      await opps.save(
        Opportunity(
          id: 'o1',
          title: 'T',
          contactName: 'Julie Agent',
          contactPhone: '06',
        ),
      );
      await opps.save(Opportunity(id: 'o2', title: 'Sans contact'));
      expect(
        await linkAllOpportunityContacts(
          opportunities: opps,
          contacts: contacts,
        ),
        1,
      );
      expect((await opps.getById('o1'))!.contactId, isNotNull);
      expect(
        await linkAllOpportunityContacts(
          opportunities: opps,
          contacts: contacts,
        ),
        0,
      );
      expect(await contacts.getAll(), hasLength(1));
    });
  });
}
