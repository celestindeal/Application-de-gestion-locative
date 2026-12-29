import 'dart:convert';

import 'package:gestion_locative/data/entity.dart';
import 'package:gestion_locative/data/entity_type.dart';
import 'package:gestion_locative/domain/finance/rentability.dart';
import 'package:gestion_locative/modules/acquisition/models/acquisition.dart';
import 'package:gestion_locative/modules/annuaire/models/contact.dart';
import 'package:gestion_locative/modules/charges/models/charge.dart';
import 'package:gestion_locative/modules/comptabilite/models/accounting_book.dart';
import 'package:gestion_locative/modules/comptabilite/models/bank_line.dart';
import 'package:gestion_locative/modules/comptabilite/models/fiscal_closing.dart';
import 'package:gestion_locative/modules/comptabilite/models/fixed_asset.dart';
import 'package:gestion_locative/modules/comptabilite/models/journal_entry.dart';
import 'package:gestion_locative/modules/depenses/models/expense.dart';
import 'package:gestion_locative/modules/depenses/models/expense_category.dart';
import 'package:gestion_locative/modules/depenses/models/receipt.dart';
import 'package:gestion_locative/modules/depenses/models/recurring_expense.dart';
import 'package:gestion_locative/modules/entities.dart';
import 'package:gestion_locative/modules/financement/models/loan.dart';
import 'package:gestion_locative/modules/financement/models/loan_operation.dart';
import 'package:gestion_locative/modules/location/models/inspection.dart';
import 'package:gestion_locative/modules/location/models/lease.dart';
import 'package:gestion_locative/modules/location/models/lease_contract.dart';
import 'package:gestion_locative/modules/location/models/rent_payment.dart';
import 'package:gestion_locative/modules/location/models/tenant.dart';
import 'package:gestion_locative/modules/patrimoine/models/building.dart';
import 'package:gestion_locative/modules/patrimoine/models/lease_info.dart';
import 'package:gestion_locative/modules/patrimoine/models/property.dart';
import 'package:gestion_locative/modules/prospection/models/opportunity.dart';
import 'package:gestion_locative/modules/prospection/models/purchase_offer.dart';
import 'package:gestion_locative/modules/prospection/models/search_mandate.dart';
import 'package:gestion_locative/modules/prospection/models/simulation.dart';
import 'package:gestion_locative/modules/prospection/models/visit_sheet.dart';
import 'package:gestion_locative/modules/societes/models/company.dart';
import 'package:gestion_locative/modules/taches/models/project_note.dart';
import 'package:gestion_locative/modules/travaux/models/work_expense.dart';
import 'package:gestion_locative/modules/travaux/models/work_project.dart';
import 'package:gestion_locative/modules/travaux/models/work_task.dart';

// Décrit chaque champ de chaque élément de l'app pour le connecteur Claude
// (« donnees » dans app_model.json). Une valeur du mauvais genre écrite par le
// connecteur bloquerait la synchronisation de tous les appareils : le genre
// n'est donc pas écrit à la main, il est déduit en faisant relire des valeurs
// d'essai par le code de l'app. Un champ non reconnu fait échouer le test.

typedef Json = Map<String, Object?>;

final _at = DateTime(2000);

/// Élément neuf de chaque type, avec les valeurs par défaut de l'app.
final Map<EntityType, Entity> blankEntities = {
  companyType: Company(id: '', name: '', createdAt: _at),
  buildingType: Building(
    id: '',
    name: '',
    companyId: '',
    status: BuildingStatus.prospection,
    createdAt: _at,
  ),
  propertyType: Property(id: '', name: '', createdAt: _at),
  tenantType: Tenant(id: '', lastName: '', createdAt: _at),
  leaseType: Lease(
    id: '',
    propertyId: '',
    tenantIds: const [],
    startDate: _at,
    rentCents: 0,
    createdAt: _at,
  ),
  paymentType: RentPayment(
    id: '',
    leaseId: '',
    propertyId: '',
    year: 2000,
    month: 1,
    rentCents: 0,
    chargesCents: 0,
    paidCents: 0,
    paymentDate: _at,
    receiptNumber: '',
    createdAt: _at,
  ),
  searchMandateType: SearchMandate(id: '', name: '', createdAt: _at),
  opportunityType: Opportunity(id: '', title: '', createdAt: _at),
  simulationType: Simulation(id: '', name: '', createdAt: _at, updatedAt: _at),
  loanType: Loan(id: '', label: '', startDate: _at, createdAt: _at),
  acquisitionType: Acquisition(id: '', buildingId: '', createdAt: _at),
  contactType: Contact(id: '', name: '', createdAt: _at),
  workProjectType: WorkProject(
    id: '',
    buildingId: '',
    name: '',
    createdAt: _at,
  ),
  workTaskType: WorkTask(id: '', projectId: '', name: '', createdAt: _at),
  workExpenseType: WorkExpense(
    id: '',
    projectId: '',
    label: '',
    date: _at,
    createdAt: _at,
  ),
  chargeType: Charge(id: '', buildingId: '', date: _at, createdAt: _at),
  expenseType: Expense(
    id: '',
    invoiceDate: _at,
    lines: const [],
    createdAt: _at,
  ),
  receiptType: Receipt(
    id: '',
    fileName: '',
    mimeType: '',
    sha256: '',
    createdAt: _at,
  ),
  recurringExpenseType: RecurringExpense(
    id: '',
    startDate: _at,
    createdAt: _at,
  ),
  checkDismissalType: CheckDismissal(id: '', reason: '', createdAt: _at),
  accountingBookType: AccountingBook(id: '', startDate: _at, createdAt: _at),
  journalEntryType: _entry,
  manualEntryType: _entry,
  loanOperationType: LoanOperation(
    id: '',
    loanId: '',
    date: _at,
    createdAt: _at,
  ),
  fixedAssetType: FixedAsset(
    id: '',
    companyId: '',
    account: '',
    label: '',
    acquiredOn: _at,
    createdAt: _at,
  ),
  fiscalClosingType: FiscalClosing(companyId: '', year: 2000, createdAt: _at),
  bankLineType: BankLine(
    id: '',
    companyId: '',
    account: '',
    date: _at,
    amountCents: 0,
    createdAt: _at,
  ),
  inspectionListType: InspectionList(id: '', createdAt: _at),
  inspectionType: Inspection(
    id: '',
    leaseId: '',
    propertyId: '',
    date: _at,
    createdAt: _at,
  ),
  projectNoteType: ProjectNote(id: '', createdAt: _at),
  visitSheetType: VisitSheet(id: '', updatedAt: _at),
};

final _entry = JournalEntry(
  id: '',
  companyId: '',
  fiscalYear: 2000,
  journal: JournalCode.od,
  date: _at,
  lines: const [],
  origin: EntryOrigin.manuelle,
  createdAt: _at,
);

/// Un exemple de ce que contiennent les listes et objets vides ci-dessus.
final Map<String, Object?> _inside = {
  'bien.leaseInfo.equipmentItems': [DwellingEquipment.kitchen.name],
  'bien.leaseInfo.furniture': [const FurnitureItem(label: 'x').toJson()],
  'immeuble.leaseInfo.coLandlords': [const CoLandlord(name: 'x').toJson()],
  'bail.tenantIds': ['x'],
  'bail.contract.providedAnnexes': ['x'],
  'paiement.sentTo': ['x'],
  'piste.visits': [Visit(date: _at).toJson()],
  'piste.offer': PurchaseOffer(
    date: _at,
    priceCents: 1,
    conditions: const ['x'],
  ).toJson(),
  'simulation.rentLines': [const RentLine(label: 'x').toJson()],
  'simulation.workProjectIds': ['x'],
  'emprunt.bankSchedule': [
    ['2000-01-01', 1, 1, 1],
  ],
  'depense.lines': [_line],
  'depense.receiptIds': ['x'],
  'modele_recurrent.line': _line,
  'modele_recurrent.skipped': ['2000-01-01'],
  'comptabilite.opening': [const OpeningLine(id: 'x', account: 'x').toJson()],
  'comptabilite.deferred': [_stock],
  'comptabilite.deficits': [_stock],
  'comptabilite.partners': [const Partner(name: 'x', shares: 1).toJson()],
  'comptabilite.rentTaxExemptions': {'x': 'x'},
  'ecriture.lines': [const EntryLine(account: 'x').toJson()],
  'brouillard.lines': [const EntryLine(account: 'x').toJson()],
  'operation_pret.expenseIds': ['x'],
  'immobilisation.sources': [
    const AssetSource(expenseId: 'x', line: 0, amountCents: 1).toJson(),
  ],
  'exercice.excluded': {'x': 'x'},
  'exercice.extra': [
    const ManualAdjustment(
      id: 'x',
      kind: AdjustmentKind.loyerDu,
      label: 'x',
      account: 'x',
      amountCents: 1,
    ).toJson(),
  ],
  'exercice.loanBalances': {'x': 1},
  'exercice.taxAdjustments': [
    const TaxAdjustment(label: 'x', cents: 1).toJson(),
  ],
  'exercice.allocation': ResultAllocation(date: _at).toJson(),
  'ligne_releve.links': [
    {'kind': BankLinkKind.depense.name, 'id': 'x'},
  ],
  'liste_controle.content': _content,
  'etat_des_lieux.content': _content,
  'note.subjectType': NoteSubject.lot.name,
  'note.subjectId': 'x',
  'note.files': [
    const NoteFile(id: 'x', fileName: 'x', mimeType: 'x').toJson(),
  ],
  'visite.answers': {
    'toiture': const VisitAnswer(state: CheckState.bon).toJson(),
  },
  'visite.documents': {'dpe': DocumentState.recu.name},
};

final _line = {
  ...const ExpenseLine().toJson(),
  'decision': CapitalDecision(
    capitalized: true,
    reason: 'x',
    by: 'x',
    date: _at,
  ).toJson(),
};
const _stock = {'year': 2000, 'cents': 1};
const _item = InspectionItem(key: 'x', label: 'x');
final _content = const InspectionContent(
  rooms: [
    InspectionRoom(key: 'x', name: 'x', items: [_item]),
  ],
  furniture: [_item],
  keys: [_item],
  meters: [_item],
).toJson();

/// Dictionnaires : leurs clés sont des données, pas des champs.
const _tables = {
  'comptabilite.rentTaxExemptions',
  'exercice.excluded',
  'exercice.loanBalances',
  'visite.answers',
  'visite.documents',
};

Map<String, String> _names<T extends Enum>(
  List<T> values,
  String Function(T) label,
) => {for (final v in values) v.name: label(v)};

final _payers = _names(PayerKind.values, (v) => v.label);
final _categories = _names(
  ExpenseCategory.values,
  (v) => '${v.label} (${v.account}, ${v.nature.label.toLowerCase()})',
);
final _journals = _names(JournalCode.values, (v) => v.label);
final _origins = _names(EntryOrigin.values, (v) => v.label);
final _conditions = _names(ItemCondition.values, (v) => v.label);

/// Champs à choix. `*` : élément d'une liste ou d'un dictionnaire.
final Map<String, Map<String, String>> _choices = {
  'societe.kind': _names(CompanyKind.values, (v) => v.label),
  'immeuble.status': _names(BuildingStatus.values, (v) => v.label),
  'immeuble.leaseInfo.rentalPermit': _names(
    RentalPermit.values,
    (v) => v.label,
  ),
  'bien.type': _names(PropertyType.values, (v) => v.label),
  'bien.leaseInfo.gas': _names(GasInstallation.values, (v) => v.label),
  'bien.leaseInfo.equipmentItems.*': _names(
    DwellingEquipment.values,
    (v) => v.label,
  ),
  'bien.leaseInfo.furniture.*.minimal': _names(
    MinimalFurniture.values,
    (v) => v.label,
  ),
  'bail.contract.guarantee': _names(GuaranteeType.values, (v) => v.label),
  'piste.status': _names(OpportunityStatus.values, (v) => v.label),
  'piste.offer.agencyFeesPayer': _names(AgencyFeesPayer.values, (v) => v.label),
  'piste.offer.financing': _names(OfferFinancing.values, (v) => v.label),
  'simulation.inputs.regime': _names(TaxRegime.values, (v) => v.label),
  'simulation.inputs.loanDeferral': _names(LoanDeferral.values, (v) => v.label),
  'note.kind': _names(NoteKind.values, (v) => v.label),
  'note.subjectType': _names(NoteSubject.values, (v) => v.label),
  'visite.answers.*.state': _names(CheckState.values, (v) => v.label),
  'visite.documents.*': _names(DocumentState.values, (v) => v.label),
  'acquisition.steps.*.kind': _names(
    AcquisitionStepKind.values,
    (v) => v.label,
  ),
  'contact.role': _names(ContactRole.values, (v) => v.label),
  'chantier.status': _names(WorkProjectStatus.values, (v) => v.label),
  'devis_facture.kind': _names(ExpenseKind.values, (v) => v.label),
  'devis_facture.status': _names(ExpenseStatus.values, (v) => v.label),
  'charge.category': _names(ChargeCategory.values, (v) => v.label),
  'depense.payer': _payers,
  'depense.state': _names(ExpenseState.values, (v) => v.label),
  'depense.lines.*.category': _categories,
  'modele_recurrent.payer': _payers,
  'modele_recurrent.line.category': _categories,
  'comptabilite.regime': _names(BookRegime.values, (v) => v.label),
  'comptabilite.treasury': _names(TreasuryMode.values, (v) => v.label),
  'comptabilite.acquisitionFees': _names(
    AcquisitionFees.values,
    (v) => v.label,
  ),
  for (final t in ['ecriture', 'brouillard']) ...{
    '$t.journal': _journals,
    '$t.origin': _origins,
  },
  'operation_pret.kind': _names(LoanOperationKind.values, (v) => v.label),
  'immobilisation.disposal': _names(DisposalKind.values, (v) => v.label),
  'exercice.extra.*.kind': _names(AdjustmentKind.values, (v) => v.label),
  'ligne_releve.links.*.kind': _names(BankLinkKind.values, (v) => v.name),
  'etat_des_lieux.kind': _names(InspectionKind.values, (v) => v.label),
  for (final t in ['liste_controle', 'etat_des_lieux'])
    for (final l in ['rooms.*.items', 'furniture', 'keys', 'meters'])
      '$t.content.$l.*.condition': _conditions,
};

/// Champs qui désignent un autre élément, d'après leur nom.
const _links = {
  'companyId': 'societe',
  'buyerCompanyId': 'societe',
  'buildingId': 'immeuble',
  'propertyId': 'bien',
  'tenantIds': 'locataire',
  'leaseId': 'bail',
  'searchId': 'recherche',
  'opportunityId': 'piste',
  'mainSimulationId': 'simulation',
  'contactId': 'contact',
  'projectId': 'chantier',
  'workProjectId': 'chantier',
  'workProjectIds': 'chantier',
  'taskId': 'tache',
  'quoteId': 'devis_facture',
  'receiptIds': 'justificatif',
  'recurringId': 'modele_recurrent',
  'loanId': 'emprunt',
  'expenseId': 'depense',
  'reversesId': 'ecriture',
  'expenseIds': 'depense',
};

/// Identifiants qui ne désignent pas un élément d'un seul genre.
const _otherIds = {
  'subjectId',
  'originId',
  'auxId',
  'legacyId',
  'openingLineId',
  'fiscalId',
};

/// Ce que le nom du champ ne dit pas.
const _help = {
  'societe.managerName':
      'Gérant ; en nom propre : prénom et nom du propriétaire (le bailleur).',
  'societe.fiscalYearEndMonth': "Mois de clôture de l'exercice, 1 à 12.",
  'societe.familyCompany': 'Société civile entre parents et alliés.',
  'immeuble.companyId': 'Société propriétaire.',
  'immeuble.purchasePriceCents': 'Prix net vendeur.',
  'immeuble.acquisitionCostsCents': 'Notaire, agence, dossier…',
  'immeuble.leaseInfo.constructionPeriod': 'avant 1949, de 1949 à 1974, de 1975 à 1989, de 1989 à 2005 ou depuis 2005.',
  'immeuble.leaseInfo.erpDate': "Date de l'état des risques.",
  'bien.surface': 'Surface habitable en m².',
  'bien.rooms': 'Nombre de pièces principales.',
  'bien.furnished': 'Loué meublé.',
  'bien.heating': 'individuel ou collectif.',
  'bien.hotWater': 'individuelle ou collective.',
  'bien.energyClass': 'A à G.',
  'bien.leaseInfo.fiscalId': 'Identifiant fiscal du logement, 12 chiffres.',
  'locataire.civility': 'M., Mme ou vide.',
  'bail.rentCents': 'Loyer mensuel hors charges.',
  'bail.chargesCents': 'Charges mensuelles.',
  'bail.dueDay': "Jour d'échéance, 1 à 31.",
  'bail.paymentDay': 'Jour habituel de paiement, 1 à 31.',
  'bail.sendReceipts': 'Proposer d’envoyer la quittance par mail.',
  'bail.endDate': "Dernier jour d'occupation ; vide si le bail court.",
  'bail.irlQuarter': 'Ex. « 2e trimestre 2026 ».',
  'bail.chargesFlat': 'Charges au forfait (sinon provisions).',
  'paiement.rentCents': 'Loyer dû. Par défaut : celui du bail, au prorata.',
  'paiement.chargesCents': 'Charges dues. Par défaut : celles du bail.',
  'paiement.paidCents': 'Montant reçu. Par défaut : tout ce qui est dû.',
  'piste.rating': '0 à 5.',
  'piste.onHoldSince': "Mise en attente depuis ce jour, sur décision de l'utilisateur. La reprise se fait dans l'application.",
  'piste.onHoldReason': "Ce qu'on attend.",
  'recherche.minCashflowCents': 'Par mois.',
  'emprunt.annualRatePct': 'Taux nominal annuel, en %.',
  'emprunt.insuranceRatePct': 'En % du capital initial, par an.',
  'emprunt.startDate': 'Date de la première échéance.',
  'emprunt.deferralMonths': 'Différé, en mois.',
  'emprunt.companyId': 'Société emprunteuse ; vide : nom propre.',
  'emprunt.bankSchedule': "Tableau d'amortissement de la banque.",
  'operation_pret.capitalizedCents':
      'Différé total : intérêts ajoutés au capital dû.',
  'depense.label': 'Objet, ex. « Appel T1 ».',
  'depense.totalCents': 'Total TTC, égal à la somme des lignes.',
  'depense.paymentDate': 'Vide : pas encore payée.',
  'depense.payerName': 'Si payé sur un compte personnel : le nom.',
  'depense.noReceiptReason': "Motif d'absence de justificatif. Le fichier se joint dans l'application.",
  'depense.workProjectId': 'Facture de chantier.',
  'depense.openingLineId': 'Dette des soldes de départ que ce paiement règle.',
  'depense.lines.*.general': "Frais de l'entité, sans immeuble.",
  'depense.lines.*.recoverableCents': 'Part récupérable sur le locataire.',
  'depense.lines.*.decision': 'Charge ou immobilisation : choix justifié.',
  'modele_recurrent.automatic':
      "true : l'application l'enregistre seule à chaque échéance.",
  'modele_recurrent.startDate': 'Première échéance ; son jour est repris.',
  'modele_recurrent.skipped': 'Échéances ignorées.',
  'comptabilite.partners.*.shares': 'Nombre de parts.',
  'comptabilite.rentTaxExemptions':
      'Immeuble (identifiant) exonéré de CRL : motif.',
  'exercice.partnerRate': 'En centièmes de pour cent (350 = 3,5 %).',
  'exercice.partnerMaxRate': 'En centièmes de pour cent (350 = 3,5 %).',
  'exercice.loanBalances': 'Capital restant dû par emprunt (identifiant).',
  'exercice.excluded': 'Régularisation écartée : motif.',
  'exercice.allocation':
      "Affectation du résultat décidée par l'assemblée (SCI).",
  'immobilisation.account':
      '211500 terrain, 213100 bâti, 213500 travaux, 218400 mobilier.',
  'immobilisation.inServiceOn': "Début de l'amortissement.",
  'immobilisation.years': "Durée d'amortissement.",
  'immobilisation.annualCents': 'Vide : valeur ÷ durée.',
  'immobilisation.partOfPremises': 'false pour du mobilier.',
  'brouillard.lines': 'Au moins deux lignes, débit égal au crédit.',
  'ligne_releve.amountCents': 'Positif : argent reçu.',
  'ligne_releve.account': 'Nom du compte bancaire.',
  'etat_des_lieux.representative': "Personne mandatée pour l'établir.",
};

const _lost = Object();

/// Description des champs d'un type, déduite du code de l'app.
Json describeFields(EntityType type) {
  final code = type.sync.code;
  final sample = _copy(blankEntities[type]!.toJson()) as Json;
  // Un identifiant neutre : un vide pourrait cacher une autre valeur vide.
  sample['id'] = 'x';
  for (final e in _inside.entries) {
    final path = e.key.split('.');
    if (path.first == code) _write(sample, path.skip(1).toList(), e.value);
  }

  Object? reread(List<Object> path, Object? value) {
    final json = _copy(sample) as Json;
    _write(json, path, value);
    try {
      return _read(jsonDecode(jsonEncode(type.fromJson(json).toJson())), path);
    } catch (_) {
      return _lost;
    }
  }

  // Ligne d'une liste (ou objet absent d'un élément neuf) écrite sans ce
  // champ : la valeur que l'app lui donne, sinon il est obligatoire.
  Json defaults(List<Object> path, String kind) {
    if (path.length < 2 || path.last is int) return const {};
    if (path.last == 'kind' || kind == 'date' && reread(path, null) != null) {
      return const {'requis': true};
    }
    final json = _copy(sample) as Json;
    (_read(json, path.sublist(0, path.length - 1)) as Map).remove(path.last);
    try {
      final back = jsonDecode(jsonEncode(type.fromJson(json).toJson()));
      return {'defaut': _read(back, path)};
    } catch (_) {
      return const {'requis': true};
    }
  }

  Json describe(List<Object> path, Object? value) {
    final name = [code, ...path.map((p) => p is int ? '*' : p)].join('.');
    final key = path.lastWhere((p) => p is String && p != 'x') as String;
    final help = _help[name];
    Json done(Json spec) => {
      ...spec,
      if (path.last is String && reread(path, null) == null) 'vide': true,
      ...defaults(path, spec['type'] as String),
      'aide': ?help,
    };

    if (name == 'emprunt.bankSchedule.*') {
      // Quatre valeurs dans l'ordre, sans nom.
      return {
        'type': 'ligne',
        'champs': {
          'date': {'type': 'date'},
          for (final k in ['principal', 'interest', 'insurance'])
            '${k}Cents': {'type': 'montant'},
        },
      };
    }
    // Une date rangée comme un texte.
    if (name == 'modele_recurrent.skipped.*') return {'type': 'date'};
    if (value is List) {
      if (value.isEmpty) throw StateError('$name : exemple manquant');
      return done({
        'type': 'liste',
        'de': describe([...path, 0], value.first),
      });
    }
    if (value is Map) {
      if (_tables.contains(name)) {
        final k = value.keys.single as String;
        final inside = describe([...path, k], value[k]);
        return done({'type': 'table', 'de': inside});
      }
      return done({
        'type': 'objet',
        'champs': {
          for (final e in value.entries)
            e.key as String: describe([...path, e.key as String], e.value),
        },
      });
    }
    final choices =
        _choices[name] ??
        _choices[name.replaceFirst(RegExp(r'\.(toiture|dpe)(?=\.|$)'), '.*')];
    if (choices != null) {
      for (final c in choices.keys) {
        if (reread(path, c) == _lost) throw StateError('$name : $c refusé');
      }
      return done({'type': 'choix', 'choix': choices});
    }
    if (reread(path, 'zzz') == 'zzz') {
      final target = _links[key];
      if (target != null) return done({'type': 'lien', 'vers': target});
      if (RegExp(r'Ids?$').hasMatch(key) && !_otherIds.contains(key)) {
        throw StateError('$name : quel élément désigne-t-il ?');
      }
      return done({'type': 'texte'});
    }
    if (reread(path, '2001-02-03') == '2001-02-03') {
      return done({'type': 'date'});
    }
    if ('${reread(path, '2001-02-03')}'.startsWith('2001-02-03T')) {
      return done({'type': 'instant'});
    }
    if (reread(path, true) == true && reread(path, false) == false) {
      return done({'type': 'booleen'});
    }
    if (reread(path, 1.5) == 1.5) return done({'type': 'nombre'});
    if (reread(path, 7) == 7) {
      final money =
          RegExp(r'(Cents|^cents)$').hasMatch(key) || key == 'loanBalances';
      return done({'type': money ? 'montant' : 'entier'});
    }
    throw StateError('$name : genre inconnu (choix à déclarer ?)');
  }

  final fields = {
    for (final e in sample.entries)
      if (e.key != 'id' && !(e.key == 'data' && code != 'exercice'))
        e.key: describe([e.key], e.value),
  };
  return fields;
}

/// Tous les champs décrits, avec leur nom complet, pour vérifier qu'une aide,
/// un choix ou un exemple ne porte pas sur un champ disparu.
Set<String> unusedDeclarations(Map<String, Json> described) {
  final known = <String>{};
  void walk(String name, Json spec) {
    known.add(name);
    if (spec['de'] case final Json inside) walk('$name.*', inside);
    if (spec['champs'] case final Json fields) {
      fields.forEach((k, v) => walk('$name.$k', v as Json));
    }
  }

  described.forEach(
    (code, fields) => fields.forEach((k, v) => walk('$code.$k', v as Json)),
  );
  return {
    ..._help.keys,
    ..._choices.keys,
    ..._tables,
    ..._inside.keys,
  }.difference(known);
}

Object? _copy(Object? json) => jsonDecode(jsonEncode(json));

Object? _read(Object? json, List<Object> path) {
  var at = json;
  for (final p in path) {
    at = p is int ? (at as List)[p] : (at as Map)[p];
  }
  return at;
}

void _write(Object? json, List<Object> path, Object? value) {
  final parent = _read(json, path.sublist(0, path.length - 1));
  final last = path.last;
  if (last is int) {
    (parent as List)[last] = value;
  } else {
    (parent as Map)[last] = value;
  }
}

/// Types que la description couvre : tous ceux de l'app.
bool get describesEverything =>
    blankEntities.keys.toSet().containsAll(allEntityTypes);
