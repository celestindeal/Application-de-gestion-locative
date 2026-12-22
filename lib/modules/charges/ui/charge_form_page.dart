import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../prospection/prospection_providers.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/models/property.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../charges_providers.dart';
import '../models/charge.dart';

/// Saisie d'une charge (copropriété, taxe foncière, impôts…).
/// [returnTo] : écran où revenir après l'enregistrement.
class ChargeFormPage extends ConsumerStatefulWidget {
  const ChargeFormPage({
    super.key,
    this.chargeId,
    this.buildingId,
    this.propertyId,
    this.returnTo,
  });
  final String? chargeId;
  final String? buildingId;
  final String? propertyId;
  final String? returnTo;

  @override
  ConsumerState<ChargeFormPage> createState() => _ChargeFormPageState();
}

class _ChargeFormPageState extends ConsumerState<ChargeFormPage> {
  final _form = GlobalKey<FormState>();
  final _label = TextEditingController();
  final _amount = TextEditingController();
  final _notes = TextEditingController();
  ChargeCategory _category = ChargeCategory.copropriete;
  DateTime _date = DateUtils.dateOnly(DateTime.now());
  String? _buildingId;
  String? _propertyId;
  List<Building> _buildings = const [];

  /// Immeubles proposés : sans les projets abandonnés (sauf celui choisi).
  Iterable<Building> get _choices {
    final abandoned = ref.watch(abandonedBuildingIdsProvider);
    return _buildings.where(
      (b) => b.id == _buildingId || !abandoned.contains(b.id),
    );
  }

  List<Property> _lots = const [];
  Charge? _existing;
  bool _loading = true;

  bool get _isEdit => widget.chargeId != null;

  @override
  void initState() {
    super.initState();
    _buildingId = widget.buildingId;
    _propertyId = widget.propertyId;
    _load();
  }

  Future<void> _load() async {
    _buildings = await ref.read(buildingRepositoryProvider).getAll()
      ..sort((a, b) => a.name.compareTo(b.name));
    _lots = await ref.read(propertyRepositoryProvider).getAll()
      ..sort((a, b) => a.name.compareTo(b.name));
    if (_isEdit) {
      final c = await ref
          .read(chargeRepositoryProvider)
          .getById(widget.chargeId!);
      if (c != null) {
        _existing = c;
        _buildingId = c.buildingId;
        _propertyId = c.propertyId;
        _category = c.category;
        _label.text = c.label;
        _amount.text = Money.toInput(c.amountCents);
        _date = c.date;
        _notes.text = c.notes;
      }
    }
    if (!_buildings.any((b) => b.id == _buildingId)) {
      _buildingId = _buildings.length == 1 ? _buildings.first.id : null;
    }
    if (!_lotsOf(_buildingId).any((l) => l.id == _propertyId)) {
      _propertyId = null;
    }
    if (mounted) setState(() => _loading = false);
  }

  List<Property> _lotsOf(String? buildingId) =>
      _lots.where((l) => l.buildingId == buildingId).toList();

  @override
  void dispose() {
    for (final c in [_label, _amount, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  void _back() => context.go(widget.returnTo ?? '/charges');

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_buildingId == null) {
      showMessage(context, 'Choisissez un immeuble.', error: true);
      return;
    }
    final c = Charge(
      id: _existing?.id ?? const Uuid().v4(),
      buildingId: _buildingId!,
      propertyId: _propertyId,
      category: _category,
      label: _label.text.trim(),
      amountCents: Money.parse(_amount.text) ?? 0,
      date: _date,
      notes: _notes.text.trim(),
      createdAt: _existing?.createdAt,
    );
    await ref.read(chargeRepositoryProvider).save(c);
    if (!mounted) return;
    showMessage(context, 'Charge enregistrée');
    _back();
  }

  Future<void> _delete() async {
    final ok = await confirmDialog(
      context,
      title: 'Supprimer ?',
      message: '« ${_existing?.title} » sera supprimée.',
      confirmLabel: 'Supprimer',
      destructive: true,
    );
    if (!ok) return;
    await ref.read(chargeRepositoryProvider).delete(widget.chargeId!);
    if (mounted) _back();
  }

  @override
  Widget build(BuildContext context) {
    final lots = _lotsOf(_buildingId);
    return PageScaffold(
      title: _isEdit ? 'Charge' : 'Nouvelle charge',
      breadcrumbs: const [('Charges', '/charges')],
      actions: [
        if (_isEdit)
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
                      AppDropdown<String?>(
                        label: 'Immeuble',
                        required: true,
                        value: _buildingId,
                        items: {
                          if (_buildingId == null) null: '—',
                          for (final b in _choices) b.id: b.name,
                        },
                        onChanged: (v) => setState(() {
                          _buildingId = v;
                          _propertyId = null;
                        }),
                      ),
                      AppDropdown<String?>(
                        key: ValueKey(_buildingId),
                        label: 'Lot concerné',
                        value: _propertyId,
                        items: {
                          null: "Tout l'immeuble",
                          for (final l in lots) l.id: l.name,
                        },
                        onChanged: (v) => setState(() => _propertyId = v),
                      ),
                    ],
                  ),
                  FieldRow(
                    children: [
                      AppDropdown<ChargeCategory>(
                        label: 'Nature',
                        value: _category,
                        items: {
                          for (final c in ChargeCategory.values) c: c.label,
                        },
                        onChanged: (v) => setState(() => _category = v!),
                      ),
                      MoneyField(
                        controller: _amount,
                        label: 'Montant payé',
                        required: true,
                      ),
                    ],
                  ),
                  FieldRow(
                    children: [
                      DateField(
                        label: 'Date de paiement',
                        value: _date,
                        onChanged: (d) => setState(() => _date = d ?? _date),
                      ),
                      AppTextField(
                        controller: _label,
                        label: 'Précision',
                        hint: 'Ex. Appel de fonds T1',
                      ),
                    ],
                  ),
                  AppTextField(controller: _notes, label: 'Notes', maxLines: 3),
                  AppHint(
                    "Une charge de tout l'immeuble est répartie entre les "
                    'lots au prorata des surfaces. Les travaux se saisissent '
                    'dans les chantiers (factures).',
                  ),
                ],
              ),
            ),
    );
  }
}
