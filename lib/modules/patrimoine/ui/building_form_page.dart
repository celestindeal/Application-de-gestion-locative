import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../societes/models/company.dart';
import '../../societes/societes_providers.dart';
import '../models/building.dart';
import '../patrimoine_providers.dart';

class BuildingFormPage extends ConsumerStatefulWidget {
  const BuildingFormPage({super.key, this.buildingId});
  final String? buildingId;

  @override
  ConsumerState<BuildingFormPage> createState() => _BuildingFormPageState();
}

class _BuildingFormPageState extends ConsumerState<BuildingFormPage> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _address = TextEditingController();
  final _postalCode = TextEditingController();
  final _city = TextEditingController();
  final _year = TextEditingController();
  final _price = TextEditingController();
  final _costs = TextEditingController();
  final _notes = TextEditingController();
  BuildingStatus _status = BuildingStatus.location;
  bool _coOwnership = false;
  DateTime? _purchaseDate;
  String? _companyId;
  List<Company> _companies = const [];
  Building? _existing;
  bool _loading = true;

  bool get _isEdit => widget.buildingId != null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    _companies = await ref.read(companyRepositoryProvider).getAll();
    _companyId =
        ref.read(scopeProvider) ??
        (_companies.any((c) => c.isPersonal)
            ? Company.personalId
            : _companies.firstOrNull?.id);
    if (_isEdit) {
      final b = await ref
          .read(buildingRepositoryProvider)
          .getById(widget.buildingId!);
      if (b != null) {
        _existing = b;
        _name.text = b.name;
        _address.text = b.address;
        _postalCode.text = b.postalCode;
        _city.text = b.city;
        _year.text = b.constructionYear?.toString() ?? '';
        _price.text = b.purchasePriceCents == null
            ? ''
            : Money.toInput(b.purchasePriceCents!);
        _costs.text = b.acquisitionCostsCents == null
            ? ''
            : Money.toInput(b.acquisitionCostsCents!);
        _notes.text = b.notes;
        _status = b.status;
        _coOwnership = b.coOwnership;
        _purchaseDate = b.purchaseDate;
        _companyId = b.companyId;
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  void dispose() {
    for (final c in [
      _name,
      _address,
      _postalCode,
      _city,
      _year,
      _price,
      _costs,
      _notes,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    var companyId = _companyId;
    if (companyId == null) {
      // Aucune société : le patrimoine en nom propre est créé à la volée.
      companyId = Company.personalId;
      await ref
          .read(companyRepositoryProvider)
          .save(
            Company(
              id: Company.personalId,
              name: 'Nom propre',
              kind: CompanyKind.personal,
            ),
          );
    }
    final building = Building(
      id: _existing?.id ?? const Uuid().v4(),
      name: _name.text.trim(),
      companyId: companyId,
      status: _status,
      address: _address.text.trim(),
      postalCode: _postalCode.text.trim(),
      city: _city.text.trim(),
      constructionYear: int.tryParse(_year.text.trim()),
      coOwnership: _coOwnership,
      purchaseDate: _purchaseDate,
      purchasePriceCents: Money.parse(_price.text),
      acquisitionCostsCents: Money.parse(_costs.text),
      notes: _notes.text.trim(),
      createdAt: _existing?.createdAt,
    );
    await ref.read(buildingRepositoryProvider).save(building);
    if (!mounted) return;
    showMessage(context, _isEdit ? 'Immeuble mis à jour' : 'Immeuble ajouté');
    context.go('/patrimoine/${building.id}');
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      title: _isEdit ? "Modifier l'immeuble" : 'Nouvel immeuble',
      breadcrumbs: const [('Patrimoine', '/patrimoine')],
      maxWidth: AppTokens.formWidth,
      actions: [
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
                    label: "Nom de l'immeuble",
                    hint: 'Ex. 12 rue Victor Hugo',
                    required: true,
                  ),
                  FieldRow(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: DropdownButtonFormField<String?>(
                          initialValue: _companyId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Propriétaire',
                            border: OutlineInputBorder(),
                          ),
                          items: [
                            if (_companies.isEmpty)
                              const DropdownMenuItem(
                                value: null,
                                child: Text('Nom propre'),
                              ),
                            for (final c in _companies)
                              DropdownMenuItem(
                                value: c.id,
                                child: Text(
                                  '${c.name} (${c.kind.label})',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (v) => setState(() => _companyId = v),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: DropdownButtonFormField<BuildingStatus>(
                          initialValue: _status,
                          decoration: const InputDecoration(
                            labelText: 'Étape',
                            border: OutlineInputBorder(),
                          ),
                          items: [
                            for (final s in BuildingStatus.values)
                              DropdownMenuItem(value: s, child: Text(s.label)),
                          ],
                          onChanged: (v) =>
                              setState(() => _status = v ?? _status),
                        ),
                      ),
                    ],
                  ),
                  const SectionTitle('Adresse'),
                  AppTextField(
                    controller: _address,
                    label: 'Adresse',
                    autofillHints: const [AutofillHints.streetAddressLine1],
                  ),
                  FieldRow(
                    children: [
                      AppTextField(
                        controller: _postalCode,
                        label: 'Code postal',
                        keyboardType: TextInputType.number,
                      ),
                      AppTextField(controller: _city, label: 'Ville'),
                    ],
                  ),
                  const SectionTitle('Caractéristiques'),
                  FieldRow(
                    children: [
                      AppTextField(
                        controller: _year,
                        label: 'Année de construction',
                        keyboardType: TextInputType.number,
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('En copropriété'),
                        value: _coOwnership,
                        onChanged: (v) => setState(() => _coOwnership = v),
                      ),
                    ],
                  ),
                  const SectionTitle('Acquisition'),
                  FieldRow(
                    children: [
                      DateField(
                        label: "Date d'achat",
                        value: _purchaseDate,
                        clearable: true,
                        onChanged: (d) => setState(() => _purchaseDate = d),
                      ),
                      MoneyField(controller: _price, label: 'Prix net vendeur'),
                      MoneyField(
                        controller: _costs,
                        label: 'Frais (notaire, agence…)',
                      ),
                    ],
                  ),
                  const SectionTitle('Notes'),
                  AppTextField(controller: _notes, label: 'Notes', maxLines: 4),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: _save,
                    icon: const Icon(Icons.check),
                    label: const Text('Enregistrer'),
                  ),
                ],
              ),
            ),
    );
  }
}
