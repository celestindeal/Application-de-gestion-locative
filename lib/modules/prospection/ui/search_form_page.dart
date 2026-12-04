import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../models/search_mandate.dart';
import '../prospection_providers.dart';

/// Création / modification d'une recherche.
class SearchFormPage extends ConsumerStatefulWidget {
  const SearchFormPage({super.key, this.searchId});
  final String? searchId;

  @override
  ConsumerState<SearchFormPage> createState() => _SearchFormPageState();
}

class _SearchFormPageState extends ConsumerState<SearchFormPage> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _objective = TextEditingController();
  final _cities = TextEditingController();
  final _budget = TextEditingController();
  final _yield = TextEditingController();
  final _cashflow = TextEditingController();
  final _criteria = TextEditingController();
  bool _active = true;
  SearchMandate? _existing;
  bool _loading = true;

  bool get _isEdit => widget.searchId != null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_isEdit) {
      final s = await ref
          .read(searchRepositoryProvider)
          .getById(widget.searchId!);
      if (s != null) {
        _existing = s;
        _name.text = s.name;
        _objective.text = s.objective;
        _cities.text = s.cities;
        _budget.text = s.budgetMaxCents == null
            ? ''
            : Money.toInput(s.budgetMaxCents!);
        _yield.text = s.minYieldPct == null ? '' : Pct.toInput(s.minYieldPct!);
        _cashflow.text = s.minCashflowCents == null
            ? ''
            : Money.toInput(s.minCashflowCents!);
        _criteria.text = s.criteria;
        _active = s.active;
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  void dispose() {
    for (final c in [
      _name,
      _objective,
      _cities,
      _budget,
      _yield,
      _cashflow,
      _criteria,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final s = SearchMandate(
      id: _existing?.id ?? const Uuid().v4(),
      name: _name.text.trim(),
      objective: _objective.text.trim(),
      cities: _cities.text.trim(),
      budgetMaxCents: Money.parse(_budget.text),
      minYieldPct: Pct.parse(_yield.text),
      minCashflowCents: Money.parse(_cashflow.text),
      criteria: _criteria.text.trim(),
      active: _active,
      createdAt: _existing?.createdAt,
    );
    await ref.read(searchRepositoryProvider).save(s);
    if (!mounted) return;
    showMessage(context, _isEdit ? 'Recherche mise à jour' : 'Recherche créée');
    context.go('/prospection?onglet=recherches');
  }

  Future<void> _delete() async {
    final ok = await confirmDialog(
      context,
      title: 'Supprimer la recherche ?',
      message: 'Les pistes rattachées sont conservées.',
      confirmLabel: 'Supprimer',
      destructive: true,
    );
    if (!ok) return;
    await ref.read(searchRepositoryProvider).delete(widget.searchId!);
    if (!mounted) return;
    context.go('/prospection?onglet=recherches');
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      title: _isEdit ? 'Modifier la recherche' : 'Nouvelle recherche',
      breadcrumbs: const [('Prospection', '/prospection?onglet=recherches')],
      maxWidth: AppTokens.formWidth,
      actions: [
        if (_isEdit)
          IconButton(
            tooltip: 'Supprimer',
            onPressed: _delete,
            icon: const Icon(Icons.delete_outline),
          ),
        FilledButton(
          onPressed: _loading ? null : _save,
          child: const Text('Enregistrer'),
        ),
      ],
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Form(
              key: _form,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  AppTextField(
                    controller: _name,
                    label: 'Nom',
                    hint: 'Ex. Immeuble de rapport Lyon',
                    required: true,
                  ),
                  AppTextField(
                    controller: _objective,
                    label: 'Objectif',
                    hint: 'Ex. 4 à 6 lots, cash-flow positif, SCI à l\'IS',
                    maxLines: 2,
                  ),
                  AppTextField(
                    controller: _cities,
                    label: 'Secteurs',
                    hint: 'Villes, quartiers',
                  ),
                  FieldRow(
                    children: [
                      MoneyField(controller: _budget, label: 'Budget maximum'),
                      AppTextField(
                        controller: _yield,
                        label: 'Rendement brut visé',
                        suffixText: '%',
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                      MoneyField(
                        controller: _cashflow,
                        label: 'Cash-flow mensuel visé',
                      ),
                    ],
                  ),
                  AppTextField(
                    controller: _criteria,
                    label: 'Critères',
                    hint: 'DPE, travaux acceptés, stationnement…',
                    maxLines: 4,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Recherche en cours'),
                    value: _active,
                    onChanged: (v) => setState(() => _active = v),
                  ),
                ],
              ),
            ),
    );
  }
}
