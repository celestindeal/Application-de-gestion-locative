import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/ui/form_fields.dart';
import '../../../core/format.dart';
import '../../../core/ui/widgets.dart';
import '../models/building.dart';
import '../models/property.dart';
import '../patrimoine_providers.dart';

class LotFormPage extends ConsumerStatefulWidget {
  const LotFormPage({super.key, this.propertyId, this.buildingId});
  final String? propertyId;

  /// Immeuble proposé à la création (depuis la fiche immeuble).
  final String? buildingId;

  @override
  ConsumerState<LotFormPage> createState() => _LotFormPageState();
}

class _LotFormPageState extends ConsumerState<LotFormPage> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _address = TextEditingController();
  final _postalCode = TextEditingController();
  final _city = TextEditingController();
  final _surface = TextEditingController();
  final _rooms = TextEditingController();
  final _floor = TextEditingController();
  final _purchasePrice = TextEditingController();
  final _notes = TextEditingController();
  final _door = TextEditingController();
  final _otherParts = TextEditingController();
  final _equipment = TextEditingController();
  final _privateAnnexes = TextEditingController();
  final _commonAreas = TextEditingController();
  final _itAccess = TextEditingController();
  String _heating = '';
  String _hotWater = '';
  String _energyClass = '';
  PropertyType _type = PropertyType.appartement;
  bool _furnished = false;
  DateTime? _purchaseDate;
  String? _buildingId;
  List<Building> _buildings = const [];
  Property? _existing;
  bool _loading = true;

  bool get _isEdit => widget.propertyId != null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    _buildings = await ref.read(buildingRepositoryProvider).getAll()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    _buildingId = widget.buildingId;
    if (_isEdit) {
      final p = await ref
          .read(propertyRepositoryProvider)
          .getById(widget.propertyId!);
      if (p != null) {
        _existing = p;
        _name.text = p.name;
        _address.text = p.address;
        _postalCode.text = p.postalCode;
        _city.text = p.city;
        _surface.text = p.surface?.toString().replaceAll('.', ',') ?? '';
        _rooms.text = p.rooms?.toString() ?? '';
        _floor.text = p.floor;
        _purchasePrice.text = p.purchasePriceCents == null
            ? ''
            : Money.toInput(p.purchasePriceCents!);
        _notes.text = p.notes;
        _door.text = p.door;
        _otherParts.text = p.otherParts;
        _equipment.text = p.equipment;
        _privateAnnexes.text = p.privateAnnexes;
        _commonAreas.text = p.commonAreas;
        _itAccess.text = p.itAccess;
        _heating = p.heating;
        _hotWater = p.hotWater;
        _energyClass = p.energyClass;
        _type = p.type;
        _furnished = p.furnished;
        _purchaseDate = p.purchaseDate;
        _buildingId = p.buildingId;
      }
    } else {
      // Nouveau lot : adresse de l'immeuble proposée.
      final b = _buildings.where((b) => b.id == _buildingId).firstOrNull;
      if (b != null) {
        _address.text = b.address;
        _postalCode.text = b.postalCode;
        _city.text = b.city;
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
      _surface,
      _rooms,
      _floor,
      _purchasePrice,
      _notes,
      _door,
      _otherParts,
      _equipment,
      _privateAnnexes,
      _commonAreas,
      _itAccess,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final property = Property(
      id: _existing?.id ?? const Uuid().v4(),
      name: _name.text.trim(),
      buildingId: _buildingId,
      type: _type,
      address: _address.text.trim(),
      postalCode: _postalCode.text.trim(),
      city: _city.text.trim(),
      surface: double.tryParse(_surface.text.replaceAll(',', '.').trim()),
      rooms: int.tryParse(_rooms.text.trim()),
      floor: _floor.text.trim(),
      furnished: _furnished,
      purchaseDate: _purchaseDate,
      purchasePriceCents: Money.parse(_purchasePrice.text),
      notes: _notes.text.trim(),
      door: _door.text.trim(),
      otherParts: _otherParts.text.trim(),
      equipment: _equipment.text.trim(),
      privateAnnexes: _privateAnnexes.text.trim(),
      commonAreas: _commonAreas.text.trim(),
      itAccess: _itAccess.text.trim(),
      heating: _heating,
      hotWater: _hotWater,
      energyClass: _energyClass,
      createdAt: _existing?.createdAt,
    );
    await ref.read(propertyRepositoryProvider).save(property);
    if (!mounted) return;
    showMessage(context, _isEdit ? 'Lot mis à jour' : 'Lot ajouté');
    context.go('/lots/${property.id}');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? 'Modifier le lot' : 'Nouveau lot'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(
              onPressed: _loading ? null : _save,
              child: const Text('Enregistrer'),
            ),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : PageBody(
              child: Form(
                key: _form,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    AppTextField(
                      controller: _name,
                      label: 'Nom du lot',
                      hint: 'Ex. T2 2e étage gauche',
                      required: true,
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: DropdownButtonFormField<String>(
                        initialValue: _buildingId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Immeuble *',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) =>
                            v == null ? 'Choisissez un immeuble' : null,
                        items: [
                          for (final b in _buildings)
                            DropdownMenuItem(value: b.id, child: Text(b.name)),
                        ],
                        onChanged: (v) => setState(() => _buildingId = v),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: DropdownButtonFormField<PropertyType>(
                        initialValue: _type,
                        decoration: const InputDecoration(
                          labelText: 'Type',
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          for (final t in PropertyType.values)
                            DropdownMenuItem(value: t, child: Text(t.label)),
                        ],
                        onChanged: (v) => setState(() => _type = v ?? _type),
                      ),
                    ),
                    const SectionTitle('Adresse'),
                    AppTextField(
                      controller: _address,
                      label: 'Adresse',
                      hint: 'Numéro, rue, bâtiment, appartement…',
                      required: true,
                      autofillHints: const [AutofillHints.streetAddressLine1],
                    ),
                    FieldRow(
                      children: [
                        AppTextField(
                          controller: _postalCode,
                          label: 'Code postal',
                          required: true,
                          keyboardType: TextInputType.number,
                        ),
                        AppTextField(
                          controller: _city,
                          label: 'Ville',
                          required: true,
                        ),
                      ],
                    ),
                    const SectionTitle('Caractéristiques'),
                    FieldRow(
                      children: [
                        AppTextField(
                          controller: _surface,
                          label: 'Surface',
                          suffixText: 'm²',
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                        ),
                        AppTextField(
                          controller: _rooms,
                          label: 'Nombre de pièces',
                          keyboardType: TextInputType.number,
                        ),
                        AppTextField(controller: _floor, label: 'Étage'),
                      ],
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Location meublée'),
                      value: _furnished,
                      onChanged: (v) => setState(() => _furnished = v),
                    ),
                    const SectionTitle('Description pour le bail (facultatif)'),
                    FieldRow(
                      children: [
                        AppTextField(
                          controller: _door,
                          label: 'N° de porte / lot',
                        ),
                        AppDropdown<String>(
                          label: 'Classe énergie (DPE)',
                          value: _energyClass,
                          items: {
                            '': '—',
                            for (final c in 'ABCDEFG'.split('')) c: c,
                          },
                          onChanged: (v) =>
                              setState(() => _energyClass = v ?? ''),
                        ),
                      ],
                    ),
                    FieldRow(
                      children: [
                        AppDropdown<String>(
                          label: 'Chauffage',
                          value: _heating,
                          items: const {
                            '': '—',
                            'individuel': 'Individuel',
                            'collectif': 'Collectif',
                          },
                          onChanged: (v) => setState(() => _heating = v ?? ''),
                        ),
                        AppDropdown<String>(
                          label: 'Eau chaude',
                          value: _hotWater,
                          items: const {
                            '': '—',
                            'individuelle': 'Individuelle',
                            'collective': 'Collective',
                          },
                          onChanged: (v) => setState(() => _hotWater = v ?? ''),
                        ),
                      ],
                    ),
                    AppTextField(
                      controller: _otherParts,
                      label: 'Autres parties du logement',
                      hint: 'Ex. balcon, terrasse, grenier',
                    ),
                    AppTextField(
                      controller: _equipment,
                      label: 'Équipements',
                      hint:
                          'Ex. cuisine équipée (plaques, four, hotte), douche',
                      maxLines: 2,
                    ),
                    FieldRow(
                      children: [
                        AppTextField(
                          controller: _privateAnnexes,
                          label: 'Locaux privatifs (cave, parking…)',
                        ),
                        AppTextField(
                          controller: _commonAreas,
                          label: 'Parties communes (local vélos…)',
                        ),
                      ],
                    ),
                    AppTextField(
                      controller: _itAccess,
                      label: 'Internet / TV',
                      hint: 'Ex. fibre optique',
                    ),
                    const SectionTitle('Acquisition (facultatif)'),
                    FieldRow(
                      children: [
                        DateField(
                          label: "Date d'achat",
                          value: _purchaseDate,
                          clearable: true,
                          onChanged: (d) => setState(() => _purchaseDate = d),
                        ),
                        MoneyField(
                          controller: _purchasePrice,
                          label: "Prix d'achat (frais inclus)",
                        ),
                      ],
                    ),
                    const SectionTitle('Notes'),
                    AppTextField(
                      controller: _notes,
                      label: 'Notes',
                      maxLines: 4,
                    ),
                    const SizedBox(height: 24),
                    FilledButton.icon(
                      onPressed: _save,
                      icon: const Icon(Icons.check),
                      label: const Text('Enregistrer'),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
