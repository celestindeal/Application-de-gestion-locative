import '../../data/repository.dart';
import '../annuaire/models/contact.dart';
import '../charges/models/charge.dart';
import '../patrimoine/models/building.dart';
import '../travaux/models/work_expense.dart';
import '../travaux/models/work_project.dart';
import 'logic/expense_views.dart';
import 'models/expense.dart';
import 'models/expense_category.dart';

/// Paiement d'une facture depuis son chantier : payée aujourd'hui, ou pas.
Expense withPayment(Expense e, {required bool paid, DateTime? today}) {
  if (e.isLocked) return e;
  final d = today ?? DateTime.now();
  final next = paid
      ? e.copyWith(paymentDate: DateTime(d.year, d.month, d.day))
      : e.copyWith(clearPayment: true);
  // Payée, il faut dire avec quoi : elle peut redevenir « à compléter ».
  return next.copyWith(
    state: next.isComplete ? ExpenseState.validee : ExpenseState.aCompleter,
  );
}

/// Détache une facture de son chantier supprimé. Faux si ce n'est pas une
/// dépense (devis, ou ancienne facture pas encore reprise).
Future<bool> detachInvoice(Repository<Expense> expenses, String id) async {
  final e = await expenses.getById(id);
  if (e == null) return false;
  await expenses.save(e.copyWith(clearProject: true));
  return true;
}

/// Une ligne du rapport de reprise : nombre et total avant et après.
class MigrationRow {
  MigrationRow(this.label);
  final String label;
  int countBefore = 0, countAfter = 0;
  int centsBefore = 0, centsAfter = 0;
  bool get isExact => countBefore == countAfter && centsBefore == centsAfter;
}

class MigrationReport {
  const MigrationReport(this.rows);

  /// Par immeuble, année et rubrique (charges) ou par chantier (factures).
  final List<MigrationRow> rows;

  bool get isExact => rows.every((r) => r.isExact);
  int get countBefore => rows.fold(0, (s, r) => s + r.countBefore);
  int get countAfter => rows.fold(0, (s, r) => s + r.countAfter);
  int get centsBefore => rows.fold(0, (s, r) => s + r.centsBefore);
  int get centsAfter => rows.fold(0, (s, r) => s + r.centsAfter);
}

/// Reprise des anciennes charges et des factures de chantier en dépenses.
///
/// Les anciens éléments ne sont ni modifiés ni supprimés : annuler la reprise
/// suffit à revenir en arrière. L'identifiant est conservé, donc la reprise
/// peut être relancée, ou faite sur deux appareils, sans doublon.
class ExpenseMigration {
  const ExpenseMigration({
    required this.expenses,
    required this.charges,
    required this.workExpenses,
    required this.workProjects,
    required this.buildings,
    required this.contacts,
  });
  final Repository<Expense> expenses;
  final Repository<Charge> charges;
  final Repository<WorkExpense> workExpenses;
  final Repository<WorkProject> workProjects;
  final Repository<Building> buildings;
  final Repository<Contact> contacts;

  static bool isMigrated(Expense e) =>
      e.legacyType == 'charge' || e.legacyType == 'facture';

  /// Reprend ce qui ne l'est pas encore, puis compare. Au moindre écart, tout
  /// ce qui vient d'être créé est retiré ; le rapport montre l'écart.
  Future<MigrationReport> run() async {
    final existing = {for (final e in await expenses.getAll()) e.id};
    final owners = {
      for (final b in await buildings.getAll()) b.id: b.companyId,
    };
    final works = {for (final p in await workProjects.getAll()) p.id: p};
    final names = {
      for (final c in await contacts.getAll()) c.id: c.displayName,
    };
    final created = <String>[];

    Future<void> add(Expense e) async {
      if (existing.contains(e.id)) return;
      await expenses.save(e);
      created.add(e.id);
    }

    for (final c in await charges.getAll()) {
      await add(_fromCharge(c, owners[c.buildingId] ?? ''));
    }
    for (final w in await workExpenses.getAll()) {
      if (w.isQuote) continue;
      final p = works[w.projectId];
      await add(
        _fromInvoice(w, p, owners[p?.buildingId] ?? '', names[w.contactId]),
      );
    }
    final result = await report(only: created.toSet());
    if (!result.isExact) {
      for (final id in created) {
        await expenses.delete(id);
      }
    }
    return result;
  }

  /// Compare les anciens éléments et leurs dépenses telles qu'enregistrées.
  /// [only] : limite aux éléments cités (ceux qui viennent d'être repris ;
  /// les autres ont pu être corrigés depuis, ce n'est pas un écart).
  Future<MigrationReport> report({required Set<String> only}) async {
    final stored = (await expenses.getAll())
        .where((e) => only.contains(e.id))
        .toList();
    final names = {for (final b in await buildings.getAll()) b.id: b.name};
    final works = {for (final p in await workProjects.getAll()) p.id: p.name};
    final rows = <String, MigrationRow>{};
    MigrationRow row(String label) =>
        rows.putIfAbsent(label, () => MigrationRow(label));
    String chargeKey(Charge c) =>
        '${names[c.buildingId] ?? 'Immeuble supprimé'} · ${c.year} · '
        '${c.category.label}';
    String invoiceKey(WorkExpense w) =>
        'Chantier ${works[w.projectId] ?? 'supprimé'} · ${w.date.year} · '
        '${w.status.label}';

    for (final c in await charges.getAll()) {
      if (!only.contains(c.id)) continue;
      row(chargeKey(c))
        ..countBefore += 1
        ..centsBefore += c.amountCents;
    }
    for (final w in await workExpenses.getAll()) {
      if (w.isQuote || !only.contains(w.id)) continue;
      row(invoiceKey(w))
        ..countBefore += 1
        ..centsBefore += w.amountCents;
    }
    for (final c in chargesView(stored, const [])) {
      row(chargeKey(c))
        ..countAfter += 1
        ..centsAfter += c.amountCents;
    }
    for (final w in workExpensesView(stored, const [])) {
      row(invoiceKey(w))
        ..countAfter += 1
        ..centsAfter += w.amountCents;
    }
    return MigrationReport(
      rows.values.toList()..sort((a, b) => a.label.compareTo(b.label)),
    );
  }

  /// Retour arrière : retire les dépenses reprises, les anciens éléments
  /// réapparaissent.
  Future<int> undo() async {
    final migrated = (await expenses.getAll()).where(isMigrated).toList();
    for (final e in migrated) {
      await expenses.delete(e.id);
    }
    return migrated.length;
  }

  static Expense _fromCharge(Charge c, String companyId) => Expense(
    id: c.id,
    companyId: companyId,
    label: c.label,
    // Une seule date dans l'ancien écran : celle du paiement.
    invoiceDate: c.date,
    paymentDate: c.date,
    totalCents: c.amountCents,
    lines: [
      ExpenseLine(
        category: ExpenseCategory.fromCharge(c.category),
        buildingId: c.buildingId,
        propertyId: c.propertyId,
        amountCents: c.amountCents,
      ),
    ],
    legacyType: 'charge',
    legacyId: c.id,
    notes: c.notes,
    createdAt: c.createdAt,
  );

  static Expense _fromInvoice(
    WorkExpense w,
    WorkProject? p,
    String companyId,
    String? supplier,
  ) => Expense(
    id: w.id,
    companyId: companyId,
    supplier: supplier ?? '',
    contactId: w.contactId,
    label: w.label,
    invoiceNumber: w.reference,
    invoiceDate: w.date,
    // La date de paiement n'était pas saisie : celle de la facture, à vérifier.
    paymentDate: w.status == ExpenseStatus.paye ? w.date : null,
    dueDate: w.dueDate,
    totalCents: w.amountCents,
    lines: [
      ExpenseLine(
        buildingId: p?.buildingId,
        propertyId: p?.propertyId,
        amountCents: w.amountCents,
      ),
    ],
    workProjectId: w.projectId,
    taskId: w.taskId,
    quoteId: w.quoteId,
    legacyType: 'facture',
    legacyId: w.id,
    notes: w.notes,
    createdAt: w.createdAt,
  );
}
