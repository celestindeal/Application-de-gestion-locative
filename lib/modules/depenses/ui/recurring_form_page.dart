import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../../data/providers.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../../societes/models/company.dart';
import '../../societes/societes_providers.dart';
import '../depenses_providers.dart';
import '../models/expense.dart';
import '../models/expense_category.dart';
import '../logic/recurring_due.dart';
import '../models/recurring_expense.dart';
import 'expenses_page.dart';

/// Modèle de dépense récurrente.
class RecurringFormPage extends ConsumerStatefulWidget {
  const RecurringFormPage({super.key, this.modelId});
  final String? modelId;

  @override
  ConsumerState<RecurringFormPage> createState() => _RecurringFormPageState();
}

class _RecurringFormPageState extends ConsumerState<RecurringFormPage> {
  static const _back = '/depenses?onglet=recurrentes';
  static const _general = 'general';

  final _form = GlobalKey<FormState>();
  final _supplier = TextEditingController();
  final _amount = TextEditingController();
  final _payerName = TextEditingController();
  final _noReceipt = TextEditingController();
  RecurringExpense? _existing;
  String? _companyId;
  String? _place;
  ExpenseCategory? _category;
  PayerKind? _payer;
  int _months = 1;
  DateTime _start = DateUtils.dateOnly(DateTime.now());
  DateTime? _end;
  bool _automatic = true;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final companies = await ref.read(companyRepositoryProvider).getAll();
    final r = widget.modelId == null
        ? null
        : await ref.read(recurringRepositoryProvider).getById(widget.modelId!);
    if (r != null) {
      _existing = r;
      _supplier.text = r.supplier;
      _amount.text = Money.toInput(r.amountCents);
      _payerName.text = r.payerName;
      _noReceipt.text = r.noReceiptReason;
      _automatic = r.automatic;
      _companyId = r.companyId;
      _place = r.line.general ? _general : r.line.buildingId;
      _category = r.line.category;
      _payer = r.payer;
      _months = r.everyMonths;
      _start = r.startDate;
      _end = r.endDate;
    } else {
      _companyId =
          ref.read(scopeProvider) ??
          (companies.length == 1 ? companies.single.id : null);
    }
    if (!companies.any((c) => c.id == _companyId)) _companyId = null;
    if (mounted) setState(() => _loading = false);
  }

  @override
  void dispose() {
    _supplier.dispose();
    _amount.dispose();
    _payerName.dispose();
    _noReceipt.dispose();
    super.dispose();
  }

  RecurringExpense _build() => RecurringExpense(
    id: _existing?.id ?? const Uuid().v4(),
    companyId: _companyId ?? '',
    supplier: _supplier.text.trim(),
    amountCents: Money.parse(_amount.text) ?? 0,
    everyMonths: _months,
    startDate: _start,
    endDate: _end,
    line: ExpenseLine(
      category: _category,
      general: _place == _general,
      buildingId: _place == _general ? null : _place,
      propertyId: _place == _existing?.line.buildingId
          ? _existing?.line.propertyId
          : null,
    ),
    payer: _payer,
    payerName: _payer == PayerKind.personne ? _payerName.text.trim() : '',
    skipped: _existing?.skipped ?? const [],
    automatic: _automatic,
    noReceiptReason: _noReceipt.text.trim(),
    createdAt: _existing?.createdAt,
  );

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    await ref.read(recurringRepositoryProvider).save(_build());
    // Sans serveur, tout de suite ; sinon après l'échange qui suit.
    unawaited(ref.read(syncServiceProvider).syncNow());
    if (!mounted) return;
    showMessage(context, 'Dépense récurrente enregistrée');
    context.go(_back);
  }

  Future<void> _delete() async {
    final ok = await confirmDialog(
      context,
      title: 'Supprimer cette dépense récurrente ?',
      message:
          'Plus aucune échéance ne sera ajoutée. Les dépenses déjà '
          'enregistrées restent.',
      confirmLabel: 'Supprimer',
      destructive: true,
    );
    if (!ok) return;
    await ref.read(recurringRepositoryProvider).delete(_existing!.id);
    if (mounted) context.go(_back);
  }

  /// Ce qui va se passer en enregistrant.
  List<Widget> _summary(RecurringExpense r) {
    final due = dueOccurrences(
      [r],
      ref.watch(expensesProvider).value ?? const [],
      today: DateUtils.dateOnly(DateTime.now()),
    );
    final late = due.where((d) => d.hold.isEmpty).length;
    final held = due.length - late;
    final lacks = r
        .expenseFor(r.startDate)
        .missing
        .where((m) => r.amountCents > 0 || !m.contains('montant'))
        .toList();
    return [
      if (_automatic && late > 0)
        AppHint(
          late == 1
              ? 'Une dépense sera ajoutée dès maintenant.'
              : '$late échéances sont arrivées : elles seront ajoutées dès '
                    'maintenant.',
        ),
      if (_automatic && held > 0)
        AppHint(
          '$held échéance(s) ressemblent à une dépense déjà saisie : elles '
          'attendront votre avis dans « À vérifier ».',
        ),
      if (_existing != null)
        const AppHint(
          'Les dépenses déjà enregistrées ne changent pas, seulement les '
          'suivantes.',
        ),
      if (_automatic && lacks.isNotEmpty)
        AppIssue(
          'Il manque ${lacks.join(', ')} : chaque dépense ira dans '
          '« À compléter ».',
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final companies = ref.watch(companiesProvider).value ?? const <Company>[];
    final buildings =
        (ref.watch(portfolioBuildingsProvider).value ?? const <Building>[])
            .where((b) => _companyId == null || b.companyId == _companyId)
            .toList();
    final places = <String?, String>{
      null: 'À préciser',
      _general: "Général (frais de l'entité)",
      for (final b in buildings) b.id: b.name,
    };
    final draft = _loading ? null : _build();
    return PageScaffold(
      title: 'Dépense récurrente',
      breadcrumbs: const [('Dépenses', _back)],
      actions: [
        if (_existing != null)
          IconButton(
            tooltip: 'Supprimer',
            onPressed: _delete,
            icon: const Icon(AppIcons.delete),
          ),
        FilledButton(
          onPressed: _loading ? null : _save,
          child: const Text('Enregistrer'),
        ),
      ],
      body: _loading
          ? const AppLoading()
          : Form(
              key: _form,
              child: PageContent(
                top: AppSpace.s,
                maxWidth: AppTokens.formWidth,
                children: [
                  FieldRow(
                    children: [
                      AppTextField(
                        controller: _supplier,
                        label: 'Fournisseur',
                        required: true,
                        onChanged: (_) => setState(() {}),
                      ),
                      MoneyField(
                        controller: _amount,
                        label: 'Montant',
                        required: true,
                      ),
                    ],
                  ),
                  AppDropdown<int>(
                    label: 'Périodicité',
                    value: _months,
                    items: {
                      ...recurringPeriods,
                      if (!recurringPeriods.containsKey(_months))
                        _months: 'Tous les $_months mois',
                    },
                    onChanged: (v) => setState(() => _months = v!),
                  ),
                  FieldRow(
                    children: [
                      DateField(
                        label: 'Premier paiement',
                        value: _start,
                        onChanged: (d) => setState(() => _start = d ?? _start),
                      ),
                      DateField(
                        label: 'Jusqu’au (vide : sans fin)',
                        value: _end,
                        clearable: true,
                        onChanged: (d) => setState(() => _end = d),
                      ),
                    ],
                  ),
                  AppDropdown<String?>(
                    label: 'Entité',
                    value: _companyId,
                    required: true,
                    validator: (v) => v == null ? 'Champ obligatoire' : null,
                    items: {
                      null: 'À préciser',
                      for (final c in companies) c.id: c.name,
                    },
                    onChanged: (v) => setState(() {
                      _companyId = v;
                      if (_place != _general) _place = null;
                    }),
                  ),
                  FieldRow(
                    children: [
                      AppDropdown<String?>(
                        key: ValueKey((_companyId, buildings.length)),
                        label: 'Bien',
                        value: places.containsKey(_place) ? _place : null,
                        items: places,
                        onChanged: (v) => setState(() => _place = v),
                      ),
                      AppDropdown<ExpenseCategory?>(
                        label: 'Catégorie',
                        value: _category,
                        items: {
                          null: 'À préciser',
                          for (final c in ExpenseCategory.values) c: c.label,
                        },
                        onChanged: (v) => setState(() => _category = v),
                      ),
                    ],
                  ),
                  FieldRow(
                    children: [
                      AppDropdown<PayerKind?>(
                        label: 'Payé avec',
                        value: _payer,
                        items: {
                          null: 'À préciser',
                          for (final p in PayerKind.values) p: p.label,
                        },
                        onChanged: (v) => setState(() => _payer = v),
                      ),
                      if (_payer == PayerKind.personne)
                        AppTextField(
                          controller: _payerName,
                          label: 'Compte de',
                          onChanged: (_) => setState(() {}),
                        ),
                    ],
                  ),
                  AppTextField(
                    controller: _noReceipt,
                    label: 'Où est le justificatif ?',
                    helper:
                        'Repris chaque fois. Exemple : avis d’échéance annuel, '
                        'classé avec le contrat.',
                    onChanged: (_) => setState(() {}),
                  ),
                  AppCheck(
                    title: 'Enregistrer automatiquement',
                    subtitle:
                        'Décochez pour confirmer chaque échéance, si le '
                        'montant peut changer.',
                    value: _automatic,
                    onChanged: (v) => setState(() => _automatic = v),
                  ),
                  if (draft != null) ..._summary(draft),
                ],
              ),
            ),
    );
  }
}
