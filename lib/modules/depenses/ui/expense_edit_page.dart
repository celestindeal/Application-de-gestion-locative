import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/platform/file_io.dart';
import '../../../core/ui/ui.dart';
import '../../../data/providers.dart';
import '../../annuaire/annuaire_providers.dart';
import '../../comptabilite/comptabilite_providers.dart';
import '../../comptabilite/logic/bank_match.dart';
import '../../comptabilite/models/bank_line.dart';
import '../../location/location_providers.dart';
import '../../location/models/lease.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/models/property.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../../societes/models/company.dart';
import '../../societes/societes_providers.dart';
import '../../travaux/travaux_providers.dart';
import '../depenses_providers.dart';
import '../logic/capital_assistant.dart';
import '../logic/duplicates.dart';
import '../logic/facturx.dart';
import '../logic/receipt_text.dart';
import '../logic/text_match.dart';
import '../models/expense.dart';
import '../models/expense_category.dart';
import '../models/receipt.dart';
import 'expense_dialogs.dart';

const _maxFileSize = 20 * 1024 * 1024;

/// Où va une ligne : un immeuble entier, un lot, ou l'entité elle-même.
typedef _Place = ({String? buildingId, String? propertyId, bool general});

const _noPlace = (buildingId: null, propertyId: null, general: false);

class _LineDraft {
  _LineDraft(this.source)
    : category = source.category,
      place = (
        buildingId: source.buildingId,
        propertyId: source.propertyId,
        general: source.general,
      ),
      decision = source.decision,
      from = source.periodStart,
      to = source.periodEnd {
    if (source.amountCents != 0) amount.text = _signed(source.amountCents);
    if (source.recoverableCents != 0) {
      recoverable.text = Money.toInput(source.recoverableCents);
    }
  }
  final ExpenseLine source;
  final amount = TextEditingController();
  final recoverable = TextEditingController();
  ExpenseCategory? category;
  _Place place;
  CapitalDecision? decision;
  DateTime? from;
  DateTime? to;

  static String _signed(int c) =>
      c < 0 ? '-${Money.toInput(-c)}' : Money.toInput(c);

  ExpenseLine build(int cents) => ExpenseLine(
    category: category,
    buildingId: place.buildingId,
    propertyId: place.propertyId,
    general: place.general,
    amountCents: cents,
    recoverableCents: Money.parse(recoverable.text) ?? 0,
    periodStart: from,
    periodEnd: to,
    decision: decision,
  );

  void dispose() {
    amount.dispose();
    recoverable.dispose();
  }
}

/// Saisie d'une dépense : le minimum d'abord, le reste replié. Tout peut
/// rester incomplet : la dépense attend alors dans « À compléter ».
class ExpenseEditPage extends ConsumerStatefulWidget {
  const ExpenseEditPage({
    super.key,
    this.expenseId,
    this.buildingId,
    this.propertyId,
    this.workProjectId,
    this.quoteId,
    this.bankLineId,
    this.returnTo,
  });
  final String? expenseId;
  final String? buildingId;
  final String? propertyId;
  final String? workProjectId;
  final String? quoteId;

  /// Ligne de relevé que cette dépense explique.
  final String? bankLineId;
  final String? returnTo;

  @override
  ConsumerState<ExpenseEditPage> createState() => _ExpenseEditPageState();
}

class _ExpenseEditPageState extends ConsumerState<ExpenseEditPage> {
  final _form = GlobalKey<FormState>();
  final _supplierFocus = FocusNode();
  final _total = TextEditingController();
  final _supplier = TextEditingController();
  final _payerName = TextEditingController();
  final _label = TextEditingController();
  final _number = TextEditingController();
  final _notes = TextEditingController();
  final _noReceipt = TextEditingController();
  List<_LineDraft> _lines = [];
  List<Receipt> _receipts = [];

  /// Fichiers choisis, enregistrés avec la dépense.
  final _newFiles = <String, Uint8List>{};
  String _companyId = '';
  DateTime _invoiceDate = DateUtils.dateOnly(DateTime.now());
  DateTime? _paymentDate = DateUtils.dateOnly(DateTime.now());
  DateTime? _dueDate;
  PayerKind? _payer;
  String? _workProjectId;
  String? _taskId;
  String? _quoteId;
  String? _contactId;
  Expense? _existing;
  BankLine? _bankLine;
  bool _loading = true;
  bool _notFound = false;
  bool _details = false;
  bool _saving = false;

  /// Lecture d'un document en cours, et ce qu'elle a donné.
  bool _reading = false;
  String _read = '';

  bool get _isEdit => widget.expenseId != null;
  int get _totalCents => Money.parse(_total.text) ?? 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final companies = await ref.read(companyRepositoryProvider).getAll();
    final buildings = await ref.read(buildingRepositoryProvider).getAll();
    var supplier = '';
    var line = ExpenseLine(
      buildingId: widget.buildingId,
      propertyId: widget.propertyId,
    );
    if (_isEdit) {
      final e = await ref
          .read(expenseRepositoryProvider)
          .getById(widget.expenseId!);
      if (e == null) {
        if (mounted) {
          setState(() {
            _loading = false;
            _notFound = true;
          });
        }
        return;
      }
      _existing = e;
      _total.text = e.totalCents == 0 ? '' : Money.toInput(e.totalCents);
      _supplier.text = e.supplier;
      _payerName.text = e.payerName;
      _label.text = e.label;
      _number.text = e.invoiceNumber;
      _notes.text = e.notes;
      _noReceipt.text = e.noReceiptReason;
      _companyId = e.companyId;
      _invoiceDate = e.invoiceDate;
      _paymentDate = e.paymentDate;
      _dueDate = e.dueDate;
      _payer = e.payer;
      _workProjectId = e.workProjectId;
      _taskId = e.taskId;
      _quoteId = e.quoteId;
      _contactId = e.contactId;
      _lines = [for (final l in e.lines) _LineDraft(l)];
      final repo = ref.read(receiptRepositoryProvider);
      for (final id in e.receiptIds) {
        final r = await repo.getById(id);
        if (r != null) _receipts.add(r);
      }
    } else {
      if (widget.workProjectId case final id?) {
        final p = await ref.read(workProjectRepositoryProvider).getById(id);
        if (p != null) {
          _workProjectId = id;
          line = ExpenseLine(
            buildingId: p.buildingId,
            propertyId: p.propertyId,
          );
        }
      }
      if (widget.quoteId case final id?) {
        final q = await ref.read(workExpenseRepositoryProvider).getById(id);
        if (q != null) {
          _quoteId = id;
          _taskId = q.taskId;
          _contactId = q.contactId;
          _label.text = q.label;
          _total.text = Money.toInput(q.amountCents);
          if (q.contactId case final c?) {
            _supplier.text =
                (await ref.read(contactRepositoryProvider).getById(c))
                    ?.displayName ??
                '';
          }
        }
      }
      // Une facture de chantier n'est pas forcément déjà payée.
      if (_workProjectId != null) _paymentDate = null;
      _companyId =
          buildings
              .where((b) => b.id == line.buildingId)
              .firstOrNull
              ?.companyId ??
          ref.read(scopeProvider) ??
          (companies.length == 1 ? companies.single.id : '');
      if (widget.bankLineId case final id?) {
        final b = await ref.read(bankLineRepositoryProvider).getById(id);
        if (b != null) {
          _bankLine = b;
          _companyId = b.companyId;
          _total.text = Money.toInput(b.amountCents.abs());
          _invoiceDate = _paymentDate = b.date;
          _payer = PayerKind.entite;
          final all = await ref.read(expenseRepositoryProvider).getAll();
          supplier = supplierFromLabel(b.label, {
            for (final e in all)
              if (e.supplier.isNotEmpty) e.supplier,
          });
          _supplier.text = supplier;
        }
      }
    }
    if (_lines.isEmpty) _lines = [_LineDraft(line)];
    if (!companies.any((c) => c.id == _companyId)) _companyId = '';
    if (mounted) setState(() => _loading = false);
    if (mounted && supplier.isNotEmpty) _prefill(supplier);
  }

  @override
  void dispose() {
    for (final c in [
      _total,
      _supplier,
      _payerName,
      _label,
      _number,
      _notes,
      _noReceipt,
    ]) {
      c.dispose();
    }
    for (final l in _lines) {
      l.dispose();
    }
    _supplierFocus.dispose();
    super.dispose();
  }

  // ---- Justificatifs -------------------------------------------------------

  Future<void> _addFile() async {
    final file = await FileIO.pickFile();
    if (file == null || !mounted) return;
    if (file.bytes.length > _maxFileSize) {
      showMessage(context, 'Fichier trop lourd (20 Mo au plus)', error: true);
      return;
    }
    final receipt = Receipt(
      id: const Uuid().v4(),
      fileName: file.name,
      mimeType: file.mimeType,
      sha256: sha256.convert(file.bytes).toString(),
      size: file.bytes.length,
    );
    if (_receipts.any((r) => r.sha256 == receipt.sha256)) {
      showMessage(context, 'Ce fichier est déjà joint');
      return;
    }
    final invoice = file.mimeType == 'application/pdf'
        ? readFacturX(file.bytes)
        : null;
    setState(() {
      _receipts.add(receipt);
      _newFiles[receipt.id] = file.bytes;
      if (invoice == null) return;
      // Facture électronique : on ne remplace rien de déjà saisi.
      if (_total.text.isEmpty && invoice.totalCents != null) {
        _total.text = Money.toInput(invoice.totalCents!);
      }
      if (_supplier.text.isEmpty) _supplier.text = invoice.seller;
      if (_number.text.isEmpty) _number.text = invoice.number;
      if (!_isEdit && invoice.date != null) _invoiceDate = invoice.date!;
    });
    if (invoice != null) {
      showMessage(context, 'Facture électronique lue : vérifiez les champs');
    }
  }

  /// Lit le ticket sur l'appareil et propose les champs encore vides.
  Future<void> _readFile(Receipt r) async {
    setState(() => _reading = true);
    try {
      final bytes =
          _newFiles[r.id] ??
          await ref
              .read(fileStoreProvider)
              .read(
                r.id,
                await fileRemoteOf(ref.read(syncConfigRepositoryProvider)),
              );
      final text = await FileIO.readText(bytes, r.mimeType);
      if (!mounted) return;
      final found = readReceipt(
        text,
        known: {
          for (final e in ref.read(expensesProvider).value ?? const <Expense>[])
            if (e.supplier.isNotEmpty) e.supplier,
        },
        today: DateUtils.dateOnly(DateTime.now()),
      );
      final named = _supplier.text.isEmpty && found.supplier.isNotEmpty;
      setState(() {
        _read = found.isEmpty
            ? 'Rien de lisible. Une photo nette et bien éclairée aide.'
            : 'Lu : ${readingSummary(found)}. Vérifiez chaque champ : la '
                  'lecture peut se tromper.';
        if (_total.text.isEmpty && found.totalCents != null) {
          _total.text = Money.toInput(found.totalCents!);
        }
        if (named) _supplier.text = found.supplier;
        if (_number.text.isEmpty) _number.text = found.number;
        // Une date de relevé ou déjà saisie est gardée.
        if (!_isEdit && _bankLine == null && found.date != null) {
          if (_paymentDate == _invoiceDate) _paymentDate = found.date;
          _invoiceDate = found.date!;
        }
      });
      if (named) _prefill(found.supplier);
    } catch (e) {
      if (mounted) {
        showMessage(
          context,
          'Lecture impossible. Vérifiez la connexion, ou saisissez à la main.',
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  void _openFile(Receipt r) {
    final bytes = _newFiles[r.id];
    final content = bytes != null
        ? Future.value(bytes)
        : fileRemoteOf(ref.read(syncConfigRepositoryProvider))
              .then((remote) => ref.read(fileStoreProvider).read(r.id, remote));
    // L'onglet s'ouvre pendant le clic ; une erreur s'affiche ici.
    FileIO.openInNewTab(content, r.mimeType);
    content.then(
      (_) {},
      onError: (Object e) {
        if (mounted) showMessage(context, '$e', error: true);
      },
    );
  }

  // ---- Fournisseur connu ---------------------------------------------------

  /// Reprend catégorie, bien et payeur de la dernière dépense du fournisseur,
  /// sans rien écraser.
  void _prefill(String supplier) {
    final name = normalizeText(supplier);
    final last = (ref.read(expensesProvider).value ?? const <Expense>[])
        .where(
          (e) =>
              e.id != widget.expenseId &&
              !e.isCancelled &&
              normalizeText(e.supplier) == name,
        )
        .firstOrNull;
    if (last == null) return;
    setState(() {
      _contactId ??= last.contactId;
      if (_payer == null) {
        _payer = last.payer;
        _payerName.text = last.payerName;
      }
      if (_companyId.isEmpty) _companyId = last.companyId;
      if (_lines.length == 1 && last.lines.length == 1) {
        final d = _lines.single, l = last.lines.single;
        // Un choix « immobilisation » ne vaut que pour l'objet concerné.
        if (l.decision == null) d.category ??= l.category;
        if (d.place == _noPlace && last.companyId == _companyId) {
          d.place = (
            buildingId: l.buildingId,
            propertyId: l.propertyId,
            general: l.general,
          );
        }
      }
    });
  }

  // ---- Lignes --------------------------------------------------------------

  void _setLines(List<ExpenseLine> lines) => setState(() {
    for (final l in _lines) {
      l.dispose();
    }
    _lines = [for (final l in lines) _LineDraft(l)];
    if (_totalCents == 0) {
      _total.text = Money.toInput(
        lines.fold<int>(0, (s, l) => s + l.amountCents).abs(),
      );
    }
  });

  List<SplitTarget> _targets(
    List<Building> buildings, {
    required bool withLots,
  }) {
    final lots = ref.read(propertiesProvider).value ?? const <Property>[];
    final today = DateTime.now();
    final leases = (ref.read(leasesProvider).value ?? const <Lease>[])
        .where((l) => l.coversMonth(today.year, today.month))
        .toList();
    int rent(Iterable<Property> of) => leases
        .where((l) => of.any((p) => p.id == l.propertyId))
        .fold(0, (s, l) => s + l.rentCents);
    return [
      for (final b in buildings)
        if (lots.where((p) => p.buildingId == b.id).toList()
            case final own) ...[
          (
            buildingId: b.id,
            propertyId: null,
            name: b.name,
            surface: own.every((p) => p.surface != null) && own.isNotEmpty
                ? own.fold<double>(0, (s, p) => s + p.surface!)
                : null,
            rentCents: rent(own),
          ),
          if (withLots && own.length > 1)
            for (final p in own)
              (
                buildingId: b.id,
                propertyId: p.id,
                name: '${b.name} · ${p.name}',
                surface: p.surface,
                rentCents: rent([p]),
              ),
        ],
    ];
  }

  Future<void> _syndic() async {
    final lines = await showSyndicDialog(
      context,
      totalCents: _totalCents,
      place: _lines.first.build(0),
    );
    if (lines != null && lines.isNotEmpty) _setLines(lines);
  }

  Future<void> _tax(List<Building> buildings) async {
    final lines = await showPropertyTaxDialog(
      context,
      totalCents: _totalCents,
      buildings: _targets(buildings, withLots: false),
      year: _invoiceDate.year,
    );
    if (lines != null) _setLines(lines);
  }

  Future<void> _split(List<Building> buildings) async {
    if (_totalCents == 0) {
      showMessage(context, "Saisissez d'abord le montant", error: true);
      return;
    }
    final lines = await showSplitDialog(
      context,
      totalCents: _totalCents,
      category: _lines.first.category,
      targets: _targets(buildings, withLots: true),
    );
    if (lines != null) _setLines(lines);
  }

  Future<void> _decide(_LineDraft line) async {
    final companies = ref.read(companiesProvider).value ?? const <Company>[];
    final result = await showCapitalDialog(
      context,
      date: _invoiceDate,
      author:
          companies.where((c) => c.id == _companyId).firstOrNull?.managerName ??
          '',
      previous: similarDecisions(
        ref.read(expensesProvider).value ?? const [],
        exceptId: widget.expenseId ?? '',
      ),
    );
    if (result == null) return;
    setState(() {
      line.decision = result.$1;
      line.category = result.$2;
    });
  }

  // ---- Enregistrement ------------------------------------------------------

  /// Repasse par la liste : chaque rubrique garde sa dernière page, et le
  /// formulaire déjà enregistré réapparaîtrait à la visite suivante.
  void _back() {
    final router = GoRouter.of(context);
    final target = widget.returnTo;
    router.go('/depenses');
    if (target == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => router.go(target));
  }

  Expense _build() {
    final single = _lines.length == 1;
    final old = _existing;
    final draft = Expense(
      id: old?.id ?? const Uuid().v4(),
      companyId: _companyId,
      supplier: _supplier.text.trim(),
      contactId: _contactId,
      label: _label.text.trim(),
      invoiceNumber: _number.text.trim(),
      invoiceDate: _invoiceDate,
      paymentDate: _paymentDate,
      dueDate: _dueDate,
      totalCents: _totalCents,
      payer: _payer,
      payerName: _payer == PayerKind.personne ? _payerName.text.trim() : '',
      lines: [
        for (final l in _lines)
          l.build(single ? _totalCents : parseSigned(l.amount.text) ?? 0),
      ],
      receiptIds: [for (final r in _receipts) r.id],
      noReceiptReason: _receipts.isEmpty ? _noReceipt.text.trim() : '',
      workProjectId: _workProjectId,
      taskId: _taskId,
      quoteId: _quoteId,
      recurringId: old?.recurringId,
      loanClaim: old?.loanClaim ?? '',
      expectedFile: old?.expectedFile ?? '',
      openingLineId: old?.openingLineId ?? '',
      legacyType: old?.legacyType ?? '',
      legacyId: old?.legacyId ?? '',
      notes: _notes.text.trim(),
      createdAt: old?.createdAt,
    );
    return draft.isComplete
        ? draft.copyWith(state: ExpenseState.validee)
        : draft;
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    final e = _build();
    final known = ref.read(receiptsProvider).value ?? const {};
    final twins = findDuplicates(
      e,
      ref.read(expensesProvider).value ?? const [],
      receipts: {...known, for (final r in _receipts) r.id: r},
    );
    // Déjà signalé à la première saisie : on ne redemande pas à chaque
    // modification sans rapport.
    final old = _existing;
    final changed =
        old == null ||
        old.totalCents != e.totalCents ||
        old.effectiveDate != e.effectiveDate ||
        _newFiles.isNotEmpty;
    if (twins.isNotEmpty && changed) {
      final t = twins.first;
      final ok = await confirmDialog(
        context,
        title: 'Déjà saisie ?',
        message:
            '${t.title}, ${Money.format(t.totalCents)} le '
            '${Dates.day(t.effectiveDate)}, est déjà enregistrée. '
            "Est-ce bien une autre dépense ?",
        confirmLabel: 'Enregistrer quand même',
      );
      if (!ok || !mounted) return;
    }
    setState(() => _saving = true);
    try {
      final files = ref.read(fileStoreProvider);
      final taken = {for (final r in known.values) r.fileName};
      for (final r in _receipts) {
        final bytes = _newFiles[r.id];
        if (bytes == null) continue;
        await files.add(r.id, bytes);
        final name = receiptFileName(
          e.supplier,
          e.invoiceDate,
          r.extension,
          taken: taken,
        );
        taken.add(name);
        await ref
            .read(receiptRepositoryProvider)
            .save(
              Receipt(
                id: r.id,
                fileName: name,
                mimeType: r.mimeType,
                sha256: r.sha256,
                size: r.size,
              ),
            );
      }
      await ref.read(expenseRepositoryProvider).save(e);
      final bank = _bankLine;
      // Montant modifié : la ligne reste à rapprocher.
      if (bank != null && bank.amountCents == -e.totalCents) {
        await ref
            .read(bankLineRepositoryProvider)
            .save(
              bank.copyWith(links: [(kind: BankLinkKind.depense, id: e.id)]),
            );
      }
    } catch (error) {
      if (mounted) {
        setState(() => _saving = false);
        showMessage(context, 'Enregistrement impossible : $error', error: true);
      }
      return;
    }
    if (!mounted) return;
    showMessage(
      context,
      e.isComplete
          ? 'Dépense validée'
          : 'Enregistrée. Il manque ${e.missing.join(', ')}.',
    );
    _back();
  }

  Future<void> _remove() async {
    final e = _existing!;
    // Reprise ou importée : l'effacer ferait revenir l'original.
    final erase = e.state == ExpenseState.aCompleter && e.legacyType.isEmpty;
    final ok = await confirmDialog(
      context,
      title: erase ? 'Supprimer la dépense ?' : 'Annuler la dépense ?',
      message: erase
          ? '« ${e.title} », ${Money.format(e.totalCents)}, sera supprimée.'
          : '« ${e.title} », ${Money.format(e.totalCents)}, ne comptera plus '
                'nulle part. Elle reste visible avec le statut « Annulée ».',
      confirmLabel: erase ? 'Supprimer' : 'Annuler la dépense',
      destructive: true,
    );
    if (!ok) return;
    final repo = ref.read(expenseRepositoryProvider);
    if (erase && e.recurringId != null) {
      // Sinon l'échéance automatique reviendrait.
      final models = ref.read(recurringRepositoryProvider);
      final m = await models.getById(e.recurringId!);
      final date = m
          ?.occurrences(DateUtils.dateOnly(DateTime.now()))
          .where((d) => m.expenseIdFor(d) == e.id)
          .firstOrNull;
      if (m != null) await models.save(m.skip(date ?? e.invoiceDate));
    }
    erase
        ? await repo.delete(e.id)
        : await repo.save(e.copyWith(state: ExpenseState.annulee));
    if (mounted) _back();
  }

  // ---- Affichage -----------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    // Gardés en mémoire pour l'enregistrement et les assistants.
    ref
      ..watch(receiptsProvider)
      ..watch(leasesProvider)
      ..watch(propertiesProvider);
    final expenses = ref.watch(expensesProvider).value ?? const <Expense>[];
    final e = _existing;
    final locked = e != null && (e.isLocked || e.isCancelled);
    return PageScaffold(
      title: _isEdit ? 'Dépense' : 'Nouvelle dépense',
      breadcrumbs: const [('Dépenses', '/depenses')],
      actions: _notFound
          ? const []
          : [
              if (_isEdit && !_loading && !locked)
                IconButton(
                  tooltip: 'Supprimer ou annuler',
                  onPressed: _remove,
                  icon: const Icon(AppIcons.delete),
                ),
              if (!locked)
                FilledButton(
                  onPressed: _loading || _saving ? null : _save,
                  child: const Text('Enregistrer'),
                ),
            ],
      body: _loading
          ? const AppLoading()
          : _notFound
          ? const EmptyState(
              icon: AppIcons.notFound,
              title: "Cette dépense n'existe plus",
            )
          : Form(
              key: _form,
              child: PageContent(
                top: AppSpace.s,
                maxWidth: AppTokens.formWidth,
                children: [
                  if (e != null && e.isCancelled)
                    AppNotice(
                      'Dépense annulée : elle ne compte plus.',
                      action: TextButton(
                        onPressed: () async {
                          final back = e.copyWith(
                            state: ExpenseState.aCompleter,
                          );
                          await ref
                              .read(expenseRepositoryProvider)
                              .save(
                                back.isComplete
                                    ? back.copyWith(state: ExpenseState.validee)
                                    : back,
                              );
                          if (context.mounted) _back();
                        },
                        child: const Text('Rétablir'),
                      ),
                    )
                  else if (e != null && e.isLocked)
                    const AppNotice(
                      'Dépense comptabilisée : verrouillée. Pour la corriger, '
                      'annulez son écriture dans Comptabilité › Écritures.',
                    )
                  else if (e != null && !e.isComplete)
                    AppNotice(
                      'À compléter : ${e.missing.join(', ')}.',
                      tone: AppTone.warn,
                    ),
                  if (!_isEdit && _bankLine == null && _workProjectId == null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () =>
                            context.go('/depenses/recurrentes/nouvelle'),
                        icon: const Icon(AppIcons.sync),
                        label: const Text('Elle revient tous les mois ?'),
                      ),
                    ),
                  ..._receiptFields(context),
                  MoneyFieldLive(
                    controller: _total,
                    label: 'Montant TTC',
                    onChanged: () => setState(() {}),
                  ),
                  _supplierField(expenses),
                  FieldRow(
                    children: [
                      DateField(
                        label: 'Date de la facture',
                        value: _invoiceDate,
                        onChanged: (d) => setState(() {
                          // Identiques tant qu'on ne les distingue pas.
                          if (_paymentDate == _invoiceDate) _paymentDate = d;
                          _invoiceDate = d ?? _invoiceDate;
                        }),
                      ),
                      DateField(
                        label: 'Payée le (vide : pas encore)',
                        value: _paymentDate,
                        clearable: true,
                        onChanged: (d) => setState(() => _paymentDate = d),
                      ),
                    ],
                  ),
                  ..._lineFields(context),
                  ..._payerFields(),
                  ..._detailFields(context),
                ],
              ),
            ),
    );
  }

  List<Widget> _receiptFields(BuildContext context) => [
    AppField(
      label: 'Justificatif',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, r) in _receipts.indexed)
            AppListRow(
              first: i == 0,
              icon: AppIcons.document,
              title: r.fileName,
              onTap: () => _openFile(r),
              trailing: IconButton(
                tooltip: 'Retirer',
                icon: const Icon(AppIcons.close),
                onPressed: () => setState(() {
                  _receipts = [..._receipts]..remove(r);
                  _newFiles.remove(r.id);
                }),
              ),
            ),
          if (_receipts.isNotEmpty) const SizedBox(height: AppSpace.s),
          OutlinedButton.icon(
            onPressed: _addFile,
            icon: const Icon(AppIcons.upload),
            label: Text(
              _receipts.isEmpty ? 'Photo ou PDF' : 'Ajouter un autre fichier',
            ),
          ),
          if (_receipts.isNotEmpty) ...[
            TextButton.icon(
              onPressed: _reading ? null : () => _readFile(_receipts.last),
              icon: const Icon(AppIcons.estimate),
              label: Text(
                _reading ? 'Lecture en cours…' : 'Lire et préremplir',
              ),
            ),
            AppHint(
              _read.isNotEmpty
                  ? _read
                  : 'La lecture se fait sur cet appareil : le document n’est '
                        'envoyé nulle part. La première fois, environ 5 Mo sont '
                        'téléchargés.',
            ),
          ],
          if (_receipts.isEmpty &&
              (_existing?.expectedFile.isNotEmpty ?? false))
            AppHint('Dans le journal : ${_existing!.expectedFile}'),
        ],
      ),
    ),
  ];

  Widget _supplierField(List<Expense> expenses) {
    final names = <String, String>{};
    for (final e in expenses) {
      if (e.supplier.isNotEmpty) {
        names.putIfAbsent(normalizeText(e.supplier), () => e.supplier);
      }
    }
    return Autocomplete<String>(
      textEditingController: _supplier,
      focusNode: _supplierFocus,
      optionsBuilder: (v) {
        final q = normalizeText(v.text);
        if (q.isEmpty) return const [];
        return names.entries
            .where((n) => n.key.contains(q) && n.value != v.text)
            .map((n) => n.value)
            .take(6);
      },
      onSelected: _prefill,
      fieldViewBuilder: (context, controller, focus, submit) => AppField(
        label: 'Fournisseur',
        child: TextFormField(
          controller: controller,
          focusNode: focus,
          onFieldSubmitted: (v) {
            submit();
            _prefill(v);
          },
        ),
      ),
    );
  }

  List<Widget> _lineFields(BuildContext context) {
    final companies = ref.watch(companiesProvider).value ?? const <Company>[];
    final all = ref.watch(buildingsProvider).value ?? const <Building>[];
    final lots = ref.watch(propertiesProvider).value ?? const <Property>[];
    final used = {for (final l in _lines) l.place.buildingId};
    final buildings = [
      for (final b in all)
        if (_companyId.isEmpty ||
            b.companyId == _companyId ||
            used.contains(b.id))
          b,
    ];
    final own = [
      for (final b in buildings)
        if (!b.isProject) b,
    ];
    final places = <_Place, String>{
      _noPlace: 'À préciser',
      (buildingId: null, propertyId: null, general: true):
          "Général (frais de l'entité)",
      for (final b in buildings) ...{
        (buildingId: b.id, propertyId: null, general: false): b.name,
        for (final p in lots.where((p) => p.buildingId == b.id))
          (buildingId: b.id, propertyId: p.id, general: false):
              '${b.name} · ${p.name}',
      },
    };
    final single = _lines.length == 1;
    final sum = _lines.fold<int>(
      0,
      (s, l) => s + (parseSigned(l.amount.text) ?? 0),
    );

    Widget place(_LineDraft l) => AppDropdown<_Place>(
      key: ValueKey(('bien', l, l.place, buildings.length)),
      label: 'Bien',
      value: places.containsKey(l.place) ? l.place : _noPlace,
      items: places,
      onChanged: (v) => setState(() {
        l.place = v!;
        final owner = all
            .where((b) => b.id == v.buildingId)
            .firstOrNull
            ?.companyId;
        if (_companyId.isEmpty && owner != null) _companyId = owner;
      }),
    );
    Widget category(_LineDraft l) => AppDropdown<ExpenseCategory?>(
      key: ValueKey(('catégorie', l, l.category)),
      label: 'Catégorie',
      value: l.category,
      items: {
        null: 'À préciser',
        for (final c in ExpenseCategory.values) c: c.label,
      },
      onChanged: (v) => setState(() {
        l.category = v;
        // La décision valait pour l'ancienne catégorie.
        l.decision = null;
      }),
    );

    return [
      if (companies.length > 1)
        AppDropdown<String>(
          key: ValueKey(('entité', _companyId)),
          label: 'Entité',
          value: _companyId,
          items: {'': 'À préciser', for (final c in companies) c.id: c.name},
          onChanged: (v) => setState(() {
            _companyId = v!;
            for (final l in _lines) {
              final b = all
                  .where((b) => b.id == l.place.buildingId)
                  .firstOrNull;
              if (b != null && b.companyId != v) l.place = _noPlace;
            }
          }),
        ),
      for (final (i, l) in _lines.indexed) ...[
        if (!single)
          SectionTitle(
            'Ligne ${i + 1}',
            trailing: IconButton(
              tooltip: 'Retirer la ligne',
              icon: const Icon(AppIcons.close),
              onPressed: () => setState(() => _lines.removeAt(i).dispose()),
            ),
          ),
        FieldRow(children: [place(l), category(l)]),
        if (!single)
          MoneyFieldLive(
            controller: l.amount,
            label: 'Montant',
            signed: true,
            onChanged: () => setState(() {}),
          ),
        if (_needsDecision(l.category))
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _decide(l),
              icon: const Icon(AppIcons.estimate),
              label: const Text('Charge ou immobilisation ?'),
            ),
          ),
        if (l.decision case final d?)
          AppHint(
            '${d.capitalized ? 'Immobilisation' : 'Charge'} : ${d.reason}'
            '${d.by.isEmpty ? '' : ' (${d.by}, ${Dates.day(d.date)})'}',
          ),
      ],
      if (!single && sum != _totalCents)
        AppNotice(
          'Les lignes font ${Money.format(sum)} pour un total de '
          '${Money.format(_totalCents)}.',
          tone: AppTone.warn,
        ),
      Wrap(
        spacing: AppSpace.s,
        children: [
          TextButton(
            onPressed: () => setState(() {
              if (single) _lines.single.amount.text = _total.text;
              _lines = [
                ..._lines,
                _LineDraft(ExpenseLine(category: _lines.last.category)),
              ];
            }),
            child: const Text('Ajouter une ligne'),
          ),
          if (own.length > 1 || lots.length > 1)
            TextButton(
              onPressed: () => _split(own),
              child: const Text('Répartir par clé'),
            ),
          if (_lines.any((l) => l.category?.name.startsWith('syndic') ?? false))
            TextButton(
              onPressed: _syndic,
              child: const Text('Détailler l’appel du syndic'),
            ),
          if (own.isNotEmpty &&
              _lines.any((l) => l.category == ExpenseCategory.taxeFonciere))
            TextButton(
              onPressed: () => _tax(own),
              child: const Text('Détailler la taxe foncière'),
            ),
        ],
      ),
    ];
  }

  static bool _needsDecision(ExpenseCategory? c) =>
      c == null ||
      const {
        ExpenseCategory.entretien,
        ExpenseCategory.petitEquipement,
        ExpenseCategory.meubles,
        ExpenseCategory.travauxImmobilises,
      }.contains(c);

  List<Widget> _payerFields() => [
    FieldRow(
      children: [
        AppDropdown<PayerKind?>(
          key: ValueKey(('payeur', _payer)),
          label: 'Payé avec',
          value: _payer,
          items: {
            null: 'À préciser',
            for (final p in PayerKind.values) p: p.label,
          },
          onChanged: (v) => setState(() => _payer = v),
        ),
        if (_payer == PayerKind.personne)
          AppTextField(controller: _payerName, label: 'Compte de'),
      ],
    ),
  ];

  List<Widget> _detailFields(BuildContext context) {
    final projects = ref.watch(workProjectsProvider).value ?? const [];
    final multi = _lines.length > 1;
    return [
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => setState(() => _details = !_details),
          icon: Icon(_details ? AppIcons.close : AppIcons.options),
          label: Text(_details ? 'Masquer les détails' : 'Plus de détails'),
        ),
      ),
      if (_details) ...[
        FieldRow(
          children: [
            AppTextField(controller: _label, label: 'Objet'),
            AppTextField(controller: _number, label: 'N° de facture'),
          ],
        ),
        FieldRow(
          children: [
            AppDropdown<String?>(
              label: 'Chantier',
              value: projects.any((p) => p.id == _workProjectId)
                  ? _workProjectId
                  : null,
              items: {null: '—', for (final p in projects) p.id: p.name},
              onChanged: (v) => setState(() {
                if (v != _workProjectId) _taskId = _quoteId = null;
                _workProjectId = v;
              }),
            ),
            DateField(
              label: 'À payer avant le',
              value: _dueDate,
              clearable: true,
              onChanged: (d) => setState(() => _dueDate = d),
            ),
          ],
        ),
        for (final (i, l) in _lines.indexed) ...[
          MoneyField(
            controller: l.recoverable,
            label:
                'Part récupérable sur le locataire'
                '${multi ? ' (ligne ${i + 1})' : ''}',
          ),
          FieldRow(
            children: [
              DateField(
                label: 'Période du',
                value: l.from,
                clearable: true,
                onChanged: (d) => setState(() => l.from = d),
              ),
              DateField(
                label: 'au',
                value: l.to,
                clearable: true,
                onChanged: (d) => setState(() => l.to = d),
              ),
            ],
          ),
        ],
        if (_receipts.isEmpty)
          AppTextField(
            controller: _noReceipt,
            label: 'Pas de justificatif : pourquoi ?',
          ),
        AppTextField(controller: _notes, label: 'Notes', maxLines: 3),
        const SectionTitle('Détail comptable'),
        for (final l in _lines)
          InfoRow(
            l.category?.label ?? 'À préciser',
            l.category == null ? '—' : _account(l.category!),
          ),
      ],
    ];
  }

  String _account(ExpenseCategory c) {
    final companies = ref.read(companiesProvider).value ?? const <Company>[];
    final personal =
        companies.where((x) => x.id == _companyId).firstOrNull?.isPersonal ??
        true;
    return [
      personal ? c.account : c.accountSci ?? c.account,
      c.nature.label,
      ?c.toConfirm,
    ].join(' · ');
  }
}
