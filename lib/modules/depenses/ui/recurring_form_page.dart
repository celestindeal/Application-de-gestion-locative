import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../../societes/models/company.dart';
import '../../societes/societes_providers.dart';
import '../depenses_providers.dart';
import '../models/expense.dart';
import '../models/expense_category.dart';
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
  RecurringExpense? _existing;
  String? _companyId;
  String? _place;
  ExpenseCategory? _category;
  PayerKind? _payer;
  int _months = 1;
  DateTime _start = DateUtils.dateOnly(DateTime.now());
  DateTime? _end;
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
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    await ref
        .read(recurringRepositoryProvider)
        .save(
          RecurringExpense(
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
            payerName: _payer == PayerKind.personne
                ? _payerName.text.trim()
                : '',
            skipped: _existing?.skipped ?? const [],
            createdAt: _existing?.createdAt,
          ),
        );
    if (!mounted) return;
    showMessage(context, 'Modèle enregistré');
    context.go(_back);
  }

  Future<void> _delete() async {
    final ok = await confirmDialog(
      context,
      title: 'Supprimer ce modèle ?',
      message:
          'Plus aucune échéance ne sera proposée. Les dépenses déjà '
          'confirmées restent.',
      confirmLabel: 'Supprimer',
      destructive: true,
    );
    if (!ok) return;
    await ref.read(recurringRepositoryProvider).delete(_existing!.id);
    if (mounted) context.go(_back);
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
                        label: 'Première échéance',
                        value: _start,
                        onChanged: (d) => setState(() => _start = d ?? _start),
                      ),
                      DateField(
                        label: 'Fin',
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
                        ),
                    ],
                  ),
                ],
              ),
            ),
    );
  }
}
