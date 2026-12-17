import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/ui/form_fields.dart';
import '../../../core/format.dart';
import '../../../core/ui/widgets.dart';
import '../models/building.dart';
import '../models/lease_info.dart';
import '../models/property.dart';
import '../patrimoine_providers.dart';
import 'furniture_editor.dart';

class LotFormPage extends ConsumerStatefulWidget {
  const LotFormPage({
    super.key,
    this.propertyId,
    this.buildingId,
    this.returnTo,
    this.allowDelete = false,
  });
  final String? propertyId;

  /// Bouton « Supprimer » dans la barre (lots d'un projet : sans bail ni
  /// paiement, ils se suppriment depuis le formulaire).
  final bool allowDelete;

  /// Page où revenir après l'enregistrement (sinon la fiche du lot).
  final String? returnTo;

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
  final _fiscalId = TextEditingController();
  final _buildingPart = TextEditingController();
  final _staircase = TextEditingController();
  final _heatingSplit = TextEditingController();
  final _hotWaterSplit = TextEditingController();
  final _dpeNumber = TextEditingController();
  final _energyMin = TextEditingController();
  final _energyMax = TextEditingController();
  final _energyYear = TextEditingController();
  final _height = TextEditingController();
  DateTime? _dpeDate;
  bool? _electricityOld;
  GasInstallation _gas = GasInstallation.unknown;
  List<FurnitureItem> _furniture = const [];
  String _heating = '';
  String _hotWater = '';
  String _energyClass = '';
  PropertyType _type = PropertyType.appartement;
  bool _furnished = false;
  DateTime? _purchaseDate;
  String? _buildingId;

  /// Lot d'un projet (piste en cours) : l'adresse peut attendre.
  bool get _inProject =>
      _buildings.where((b) => b.id == _buildingId).firstOrNull?.isProject ??
      false;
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
        final li = p.leaseInfo;
        _fiscalId.text = li.fiscalId;
        _buildingPart.text = li.buildingPart;
        _staircase.text = li.staircase;
        _heatingSplit.text = li.heatingSplit;
        _hotWaterSplit.text = li.hotWaterSplit;
        _dpeNumber.text = li.dpeNumber;
        _energyMin.text = li.energyCostMinEuros?.toString() ?? '';
        _energyMax.text = li.energyCostMaxEuros?.toString() ?? '';
        _energyYear.text = li.energyPriceYear?.toString() ?? '';
        _height.text = li.ceilingHeight?.toString().replaceAll('.', ',') ?? '';
        _dpeDate = li.dpeDate;
        _electricityOld = li.electricityOver15Years;
        _gas = li.gas;
        _furniture = li.furniture;
        String keep(String v, Set<String> allowed) =>
            allowed.contains(v) ? v : '';
        _heating = keep(p.heating, {'individuel', 'collectif'});
        _hotWater = keep(p.hotWater, {'individuelle', 'collective'});
        _energyClass = keep(p.energyClass, {...'ABCDEFG'.split('')});
        _type = p.type;
        _furnished = p.furnished;
        _purchaseDate = p.purchaseDate;
        _buildingId = p.buildingId;
      }
    }
    // Adresse vide (nouveau lot, ou lot d'un projet créé sans adresse) :
    // celle de l'immeuble est proposée.
    if (_address.text.isEmpty &&
        _postalCode.text.isEmpty &&
        _city.text.isEmpty) {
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
      _fiscalId,
      _buildingPart,
      _staircase,
      _heatingSplit,
      _hotWaterSplit,
      _dpeNumber,
      _energyMin,
      _energyMax,
      _energyYear,
      _height,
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
      leaseInfo: DwellingInfo(
        fiscalId: _fiscalId.text.replaceAll(' ', ''),
        buildingPart: _buildingPart.text.trim(),
        staircase: _staircase.text.trim(),
        heatingSplit: _heatingSplit.text.trim(),
        hotWaterSplit: _hotWaterSplit.text.trim(),
        dpeDate: _dpeDate,
        dpeNumber: _dpeNumber.text.trim(),
        energyCostMinEuros: int.tryParse(_energyMin.text.trim()),
        energyCostMaxEuros: int.tryParse(_energyMax.text.trim()),
        energyPriceYear: int.tryParse(_energyYear.text.trim()),
        ceilingHeight: double.tryParse(
          _height.text.replaceAll(',', '.').trim(),
        ),
        electricityOver15Years: _electricityOld,
        gas: _gas,
        furniture: _furniture,
      ),
      createdAt: _existing?.createdAt,
    );
    await ref.read(propertyRepositoryProvider).save(property);
    if (!mounted) return;
    showMessage(context, _isEdit ? 'Lot mis à jour' : 'Lot ajouté');
    context.go(widget.returnTo ?? '/lots/${property.id}');
  }

  Future<void> _delete() async {
    final p = _existing;
    if (p == null) return;
    final ok = await confirmDialog(
      context,
      title: 'Supprimer « ${p.name} » ?',
      message: 'Cette action est définitive.',
      confirmLabel: 'Supprimer',
      destructive: true,
    );
    if (!ok) return;
    await ref.read(propertyRepositoryProvider).delete(p.id);
    if (!mounted) return;
    showMessage(context, 'Lot supprimé');
    context.go(widget.returnTo ?? '/patrimoine');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? 'Modifier le lot' : 'Nouveau lot'),
        actions: [
          if (widget.allowDelete && _existing != null)
            IconButton(
              tooltip: 'Supprimer',
              onPressed: _delete,
              icon: const Icon(Icons.delete_outline),
            ),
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
                      required: !_inProject,
                      autofillHints: const [AutofillHints.streetAddressLine1],
                    ),
                    FieldRow(
                      children: [
                        AppTextField(
                          controller: _postalCode,
                          label: 'Code postal',
                          required: !_inProject,
                          keyboardType: TextInputType.number,
                        ),
                        AppTextField(
                          controller: _city,
                          label: 'Ville',
                          required: !_inProject,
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
                    const SectionTitle('Pour le contrat de bail'),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        'Ces informations sont exigées par le contrat type. '
                        "S'il n'y a rien (pas de cave, pas de balcon…), "
                        'écrivez « Néant ».',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    AppTextField(
                      controller: _fiscalId,
                      label: 'Identifiant fiscal du logement (12 chiffres)',
                      hint:
                          'impots.gouv › Gérer mes biens immobiliers, ou avis '
                          'de taxe foncière',
                      keyboardType: TextInputType.number,
                      validator: (v) {
                        final t = (v ?? '').replaceAll(' ', '');
                        return t.isEmpty || RegExp(r'^\d{12}$').hasMatch(t)
                            ? null
                            : '12 chiffres attendus';
                      },
                    ),
                    FieldRow(
                      children: [
                        AppTextField(
                          controller: _buildingPart,
                          label: 'Bâtiment',
                        ),
                        AppTextField(controller: _staircase, label: 'Escalier'),
                        AppTextField(controller: _door, label: 'N° de porte'),
                      ],
                    ),
                    AppTextField(
                      controller: _otherParts,
                      label: 'Autres parties du logement',
                      hint: 'Ex. balcon, terrasse, grenier — ou Néant',
                    ),
                    AppTextField(
                      controller: _equipment,
                      label: 'Éléments d’équipement du logement',
                      hint:
                          'Ex. cuisine équipée (plaques, four, hotte), salle '
                          'd’eau avec douche, WC',
                      maxLines: 2,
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
                    if (_heating == 'collectif')
                      AppTextField(
                        controller: _heatingSplit,
                        label:
                            'Chauffage collectif : répartition de la '
                            'consommation',
                        hint:
                            'Ex. au tantième de copropriété, compteurs '
                            'individuels…',
                      ),
                    if (_hotWater == 'collective')
                      AppTextField(
                        controller: _hotWaterSplit,
                        label:
                            'Eau chaude collective : répartition de la '
                            'consommation',
                        hint: 'Ex. compteur d’eau chaude individuel',
                      ),
                    FieldRow(
                      children: [
                        AppTextField(
                          controller: _privateAnnexes,
                          label: 'Locaux privatifs (cave, parking…)',
                          hint: 'Ex. cave n° 12 — ou Néant',
                        ),
                        AppTextField(
                          controller: _commonAreas,
                          label: 'Parties communes',
                          hint: 'Ex. local vélos, ascenseur — ou Néant',
                        ),
                      ],
                    ),
                    AppTextField(
                      controller: _itAccess,
                      label: 'Internet / TV',
                      hint: 'Ex. raccordement fibre, prise TV — ou Néant',
                    ),
                    AppTextField(
                      controller: _height,
                      label: 'Hauteur sous plafond (contrôle de décence)',
                      suffixText: 'm',
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                    ),
                    const SectionTitle('Diagnostics'),
                    FieldRow(
                      children: [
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
                        DateField(
                          label: 'Date du DPE',
                          value: _dpeDate,
                          clearable: true,
                          onChanged: (d) => setState(() => _dpeDate = d),
                        ),
                        AppTextField(
                          controller: _dpeNumber,
                          label: 'N° ADEME du DPE',
                        ),
                      ],
                    ),
                    FieldRow(
                      children: [
                        AppTextField(
                          controller: _energyMin,
                          label: 'Dépenses d’énergie : minimum',
                          suffixText: '€/an',
                          keyboardType: TextInputType.number,
                        ),
                        AppTextField(
                          controller: _energyMax,
                          label: 'maximum',
                          suffixText: '€/an',
                          keyboardType: TextInputType.number,
                        ),
                        AppTextField(
                          controller: _energyYear,
                          label: 'Prix de l’énergie de l’année',
                          hint: 'Ex. 2025 (indiqué sur le DPE)',
                          keyboardType: TextInputType.number,
                        ),
                      ],
                    ),
                    FieldRow(
                      children: [
                        AppDropdown<bool?>(
                          label: 'Installation électrique',
                          value: _electricityOld,
                          items: const {
                            null: 'Non renseigné',
                            false: 'Moins de 15 ans',
                            true: 'Plus de 15 ans',
                          },
                          onChanged: (v) => setState(() => _electricityOld = v),
                        ),
                        AppDropdown<GasInstallation>(
                          label: 'Gaz',
                          value: _gas,
                          items: {
                            for (final g in GasInstallation.values) g: g.label,
                          },
                          onChanged: (v) => setState(
                            () => _gas = v ?? GasInstallation.unknown,
                          ),
                        ),
                      ],
                    ),
                    if (_furnished) ...[
                      const SectionTitle('Inventaire du mobilier (meublé)'),
                      FurnitureEditor(
                        initial: _furniture,
                        onChanged: (f) => _furniture = f,
                      ),
                    ],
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
