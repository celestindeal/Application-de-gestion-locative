import 'comptabilite/models/accounting_book.dart';
import 'comptabilite/models/bank_line.dart';
import 'comptabilite/models/fiscal_closing.dart';
import 'comptabilite/models/fixed_asset.dart';
import 'comptabilite/models/journal_entry.dart';
import 'financement/models/loan_operation.dart';
import '../data/entity_type.dart';
import 'acquisition/models/acquisition.dart';
import 'annuaire/models/contact.dart';
import 'charges/models/charge.dart';
import 'depenses/models/expense.dart';
import 'depenses/models/receipt.dart';
import 'depenses/models/recurring_expense.dart';
import 'financement/models/loan.dart';
import 'location/models/inspection.dart';
import 'location/models/lease.dart';
import 'location/models/rent_payment.dart';
import 'location/models/tenant.dart';
import 'patrimoine/models/building.dart';
import 'patrimoine/models/property.dart';
import 'prospection/models/listing.dart';
import 'prospection/models/market_sales.dart';
import 'prospection/models/opportunity.dart';
import 'prospection/models/project_note.dart';
import 'prospection/models/prospect_settings.dart';
import 'prospection/models/search_mandate.dart';
import 'prospection/models/simulation.dart';
import 'prospection/models/public_rents.dart';
import 'prospection/models/received_mail.dart';
import 'prospection/models/study_settings.dart';
import 'prospection/models/travel_table.dart';
import 'prospection/models/visit_sheet.dart';
import 'societes/models/company.dart';
import 'travaux/models/work_expense.dart';
import 'travaux/models/work_project.dart';
import 'travaux/models/work_task.dart';

/// Toutes les entités persistées de l'application.
///
/// Ajouter une entité ici suffit pour qu'elle soit stockée sur l'appareil,
/// synchronisée avec le serveur et incluse dans la sauvegarde JSON
/// (voir `test/registry_test.dart`).
const allEntityTypes = <EntityType>[
  companyType,
  buildingType,
  propertyType,
  tenantType,
  leaseType,
  paymentType,
  searchMandateType,
  opportunityType,
  simulationType,
  loanType,
  acquisitionType,
  contactType,
  workProjectType,
  workTaskType,
  workExpenseType,
  chargeType,
  expenseType,
  receiptType,
  recurringExpenseType,
  checkDismissalType,
  accountingBookType,
  journalEntryType,
  manualEntryType,
  loanOperationType,
  fixedAssetType,
  fiscalClosingType,
  bankLineType,
  inspectionListType,
  inspectionType,
  projectNoteType,
  visitSheetType,
  listingType,
  prospectSettingsType,
  travelTableType,
  studySettingsType,
  publicRentsType,
  marketSalesType,
  receivedMailType,
  mailboxStatusType,
];
