import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/ui/ui.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../../patrimoine/ui/building_style.dart';
import '../models/company.dart';
import '../societes_providers.dart';

/// Création / fiche d'une société.
class CompanyFormPage extends ConsumerStatefulWidget {
  const CompanyFormPage({super.key, this.companyId});
  final String? companyId;

  @override
  ConsumerState<CompanyFormPage> createState() => _CompanyFormPageState();
}

class _CompanyFormPageState extends ConsumerState<CompanyFormPage> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _siren = TextEditingController();
  final _address = TextEditingController();
  final _postalCode = TextEditingController();
  final _city = TextEditingController();
  final _manager = TextEditingController();
  final _email = TextEditingController();
  final _notes = TextEditingController();
  CompanyKind _kind = CompanyKind.sciIr;
  int _fiscalYearEndMonth = 12;
  Company? _existing;
  bool _loading = true;

  bool get _isEdit => widget.companyId != null;

  static const _months = [
    'janvier',
    'février',
    'mars',
    'avril',
    'mai',
    'juin',
    'juillet',
    'août',
    'septembre',
    'octobre',
    'novembre',
    'décembre',
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_isEdit) {
      final c = await ref
          .read(companyRepositoryProvider)
          .getById(widget.companyId!);
      if (c != null) {
        _existing = c;
        _name.text = c.name;
        _siren.text = c.siren;
        _address.text = c.address;
        _postalCode.text = c.postalCode;
        _city.text = c.city;
        _manager.text = c.managerName;
        _email.text = c.email;
        _notes.text = c.notes;
        _kind = c.kind;
        _fiscalYearEndMonth = c.fiscalYearEndMonth;
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  void dispose() {
    for (final c in [
      _name,
      _siren,
      _address,
      _postalCode,
      _city,
      _manager,
      _email,
      _notes,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final company = Company(
      id: _existing?.id ?? const Uuid().v4(),
      name: _name.text.trim(),
      kind: _kind,
      siren: _siren.text.trim(),
      address: _address.text.trim(),
      postalCode: _postalCode.text.trim(),
      city: _city.text.trim(),
      managerName: _manager.text.trim(),
      email: _email.text.trim(),
      fiscalYearEndMonth: _fiscalYearEndMonth,
      notes: _notes.text.trim(),
      createdAt: _existing?.createdAt,
    );
    await ref.read(companyRepositoryProvider).save(company);
    if (!mounted) return;
    showMessage(context, _isEdit ? 'Société mise à jour' : 'Société ajoutée');
    context.go('/societes');
  }

  Future<void> _delete(List<Building> owned) async {
    if (owned.isNotEmpty) {
      showMessage(
        context,
        'Cette société détient des immeubles : rattachez-les à une autre '
        "société d'abord.",
        error: true,
      );
      return;
    }
    final ok = await confirmDialog(
      context,
      title: 'Supprimer « ${_existing!.name} » ?',
      message: 'Cette action est définitive.',
      confirmLabel: 'Supprimer',
      destructive: true,
    );
    if (!ok) return;
    await ref.read(companyRepositoryProvider).delete(_existing!.id);
    if (ref.read(scopeProvider) == _existing!.id) {
      ref.read(scopeProvider.notifier).select(null);
    }
    if (mounted) context.go('/societes');
  }

  @override
  Widget build(BuildContext context) {
    final owned = _isEdit
        ? (ref.watch(buildingsProvider).value ?? const <Building>[])
              .where((b) => b.companyId == widget.companyId)
              .toList()
        : const <Building>[];
    final personal = _kind == CompanyKind.personal;

    return PageScaffold(
      title: _isEdit ? (_existing?.name ?? 'Société') : 'Nouvelle société',
      breadcrumbs: const [('Sociétés', '/societes')],
      maxWidth: AppTokens.formWidth,
      actions: [
        if (_isEdit && _existing != null)
          IconButton(
            tooltip: 'Supprimer',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _delete(owned),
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
                  FieldRow(
                    children: [
                      AppTextField(
                        controller: _name,
                        label: personal ? 'Libellé' : 'Raison sociale',
                        hint: 'Ex. SCI Les Tilleuls',
                        required: true,
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: DropdownButtonFormField<CompanyKind>(
                          initialValue: _kind,
                          decoration: const InputDecoration(
                            labelText: 'Forme',
                            border: OutlineInputBorder(),
                          ),
                          items: [
                            for (final k in CompanyKind.values)
                              DropdownMenuItem(value: k, child: Text(k.label)),
                          ],
                          onChanged: (v) => setState(() => _kind = v ?? _kind),
                        ),
                      ),
                    ],
                  ),
                  if (personal)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'En nom propre, le bailleur des quittances est la '
                        'personne renseignée dans Paramètres.',
                      ),
                    )
                  else ...[
                    FieldRow(
                      children: [
                        AppTextField(
                          controller: _siren,
                          label: 'SIREN',
                          keyboardType: TextInputType.number,
                        ),
                        AppTextField(
                          controller: _manager,
                          label: 'Gérant',
                          hint: 'Signataire des quittances',
                        ),
                      ],
                    ),
                    const SectionTitle('Siège social'),
                    AppTextField(controller: _address, label: 'Adresse'),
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
                    FieldRow(
                      children: [
                        AppTextField(
                          controller: _email,
                          label: 'E-mail',
                          keyboardType: TextInputType.emailAddress,
                          validator: emailValidator,
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: DropdownButtonFormField<int>(
                            initialValue: _fiscalYearEndMonth,
                            decoration: const InputDecoration(
                              labelText: "Clôture de l'exercice",
                              border: OutlineInputBorder(),
                            ),
                            items: [
                              for (var m = 1; m <= 12; m++)
                                DropdownMenuItem(
                                  value: m,
                                  child: Text('Fin ${_months[m - 1]}'),
                                ),
                            ],
                            onChanged: (v) =>
                                setState(() => _fiscalYearEndMonth = v ?? 12),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SectionTitle('Notes'),
                  AppTextField(controller: _notes, label: 'Notes', maxLines: 3),
                  if (_isEdit) ...[
                    const SizedBox(height: 16),
                    SectionCard(
                      title: 'Immeubles (${owned.length})',
                      padding: const EdgeInsets.only(bottom: 8),
                      child: owned.isEmpty
                          ? const Padding(
                              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                              child: Text('Aucun immeuble rattaché.'),
                            )
                          : Column(
                              children: [
                                for (final b in owned)
                                  ListTile(
                                    leading: Icon(
                                      Icons.domain,
                                      color: b.status.color,
                                    ),
                                    title: Text(b.name),
                                    subtitle: Text(b.status.label),
                                    trailing: const Icon(Icons.chevron_right),
                                    onTap: () =>
                                        context.go('/patrimoine/${b.id}'),
                                  ),
                              ],
                            ),
                    ),
                  ],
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
