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
  final _electricityYear = TextEditingController();
  final _gasYear = TextEditingController();
  DateTime? _dpeDate;
  bool? _electricityOld;

  /// Installation de gaz : null = non renseigné.
  bool? _hasGas;

  /// Âge déclaré de l'installation de gaz si l'année est inconnue.
  bool? _gasOld;
  Set<DwellingEquipment> _equipmentItems = {};

  /// Choix de la liste des modalités de répartition ('' = aucun,
  /// [_otherSplit] = texte libre dans le contrôleur).
  String _heatingSplitChoice = '';
  String _hotWaterSplitChoice = '';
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
        final (hc, ht) = _splitChoice(li.heatingSplit, heatingSplitOptions);
        _heatingSplitChoice = hc;
        _heatingSplit.text = ht;
        final (wc, wt) = _splitChoice(li.hotWaterSplit, hotWaterSplitOptions);
        _hotWaterSplitChoice = wc;
        _hotWaterSplit.text = wt;
        _equipmentItems = {...li.equipmentItems};
        _electricityYear.text =
            li.electricityInstallationYear?.toString() ?? '';
        _gasYear.text = li.gasInstallationYear?.toString() ?? '';
        _hasGas = li.hasGas;
        _gasOld = switch (li.gas) {
          GasInstallation.old => true,
          GasInstallation.recent => false,
          _ => null,
        };
        _dpeNumber.text = li.dpeNumber;
        _energyMin.text = li.energyCostMinEuros?.toString() ?? '';
        _energyMax.text = li.energyCostMaxEuros?.toString() ?? '';
        _energyYear.text = li.energyPriceYear?.toString() ?? '';
        _height.text = li.ceilingHeight?.toString().replaceAll('.', ',') ?? '';
        _dpeDate = li.dpeDate;
        _electricityOld = li.electricityOver15Years;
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
    // Rubriques du bail où le contrat type admet « Néant » : proposé par
    // défaut, à remplacer quand il y a quelque chose.
    for (final c in [_otherParts, _privateAnnexes, _commonAreas, _itAccess]) {
      if (c.text.trim().isEmpty) c.text = 'Néant';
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
      _electricityYear,
      _gasYear,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  static const _otherSplit = 'autre';

  /// Valeur enregistrée → (choix de la liste, texte libre).
  static (String, String) _splitChoice(String value, List<String> options) {
    final v = value.trim();
    if (v.isEmpty) return ('', '');
    return options.contains(v) ? (v, '') : (_otherSplit, v);
  }

  String _splitValue(String choice, TextEditingController custom) =>
      choice == _otherSplit ? custom.text.trim() : choice;

  GasInstallation get _gas => switch (_hasGas) {
    null => GasInstallation.unknown,
    false => GasInstallation.none,
    true => switch (_gasOld) {
      true => GasInstallation.old,
      false => GasInstallation.recent,
      null => GasInstallation.present,
    },
  };

  /// Modalités de répartition : liste de choix, ou « Autre » en texte libre.
  List<Widget> _splitFields({
    required String label,
    required List<String> options,
    required String choice,
    required ValueChanged<String> onChanged,
    required TextEditingController custom,
  }) => [
    AppDropdown<String>(
      label: label,
      value: choice,
      items: {
        '': '—',
        for (final o in options) o: o,
        _otherSplit: 'Autre (préciser)',
      },
      onChanged: (v) => onChanged(v ?? ''),
    ),
    if (choice == _otherSplit)
      AppTextField(
        controller: custom,
        label: 'Modalités de répartition (autre)',
        hint: 'Décrivez précisément la clé de répartition',
        maxLines: 2,
        validator: (v) => (v ?? '').trim().length < customSplitMinLength
            ? '$customSplitMinLength caractères au moins'
            : null,
      ),
  ];

  String? _yearValidator(String? v) {
    final t = (v ?? '').trim();
    if (t.isEmpty) return null;
    final y = int.tryParse(t);
    return y == null || y < 1850 || y > DateTime.now().year
        ? 'Année invalide'
        : null;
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
        heatingSplit: _heating == 'collectif'
            ? _splitValue(_heatingSplitChoice, _heatingSplit)
            : '',
        hotWaterSplit: _hotWater == 'collective'
            ? _splitValue(_hotWaterSplitChoice, _hotWaterSplit)
            : '',
        dpeDate: _dpeDate,
        dpeNumber: _dpeNumber.text.trim(),
        energyCostMinEuros: int.tryParse(_energyMin.text.trim()),
        energyCostMaxEuros: int.tryParse(_energyMax.text.trim()),
        energyPriceYear: int.tryParse(_energyYear.text.trim()),
        ceilingHeight: double.tryParse(
          _height.text.replaceAll(',', '.').trim(),
        ),
        electricityOver15Years: _electricityOld,
        electricityInstallationYear: int.tryParse(_electricityYear.text.trim()),
        gas: _gas,
        gasInstallationYear: _hasGas == true
            ? int.tryParse(_gasYear.text.trim())
            : null,
        equipmentItems: [
          for (final e in DwellingEquipment.values)
            if (_equipmentItems.contains(e)) e,
        ],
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
                        AppTextField(
                          controller: _floor,
                          label: 'Étage',
                          hint: 'Ex. 2, RDC — facultatif',
                        ),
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
                        '« Néant » est proposé là où la loi l’admet (pas de '
                        'cave, pas de balcon…) : remplacez-le s’il y a '
                        'quelque chose. Bâtiment, escalier, étage et porte '
                        'sont facultatifs : laissez vide s’il n’y en a pas.',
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
                          hint: 'Ex. B — facultatif',
                        ),
                        AppTextField(
                          controller: _staircase,
                          label: 'Escalier',
                          hint: 'Facultatif',
                        ),
                        AppTextField(
                          controller: _door,
                          label: 'N° de porte',
                          hint: 'Ex. 102, gauche — facultatif',
                        ),
                      ],
                    ),
                    AppTextField(
                      controller: _otherParts,
                      label: 'Autres parties du logement',
                      hint: 'Ex. balcon, terrasse, grenier',
                    ),
                    _EquipmentChips(
                      selected: _equipmentItems,
                      onChanged: (s) => setState(() => _equipmentItems = s),
                    ),
                    AppTextField(
                      controller: _equipment,
                      label: 'Autres éléments d’équipement (facultatif)',
                      hint: 'Ex. hotte, sèche-serviettes, cellier',
                      maxLines: 2,
                      validator: (v) =>
                          RegExp(
                            r'^\s*n[ée]ant\.?\s*$',
                            caseSensitive: false,
                          ).hasMatch(v ?? '')
                          ? '« Néant » n’est pas accepté : il y a toujours '
                                'une cuisine et des sanitaires'
                          : null,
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
                      ..._splitFields(
                        label:
                            'Chauffage collectif : répartition de la '
                            'consommation',
                        options: heatingSplitOptions,
                        choice: _heatingSplitChoice,
                        onChanged: (v) =>
                            setState(() => _heatingSplitChoice = v),
                        custom: _heatingSplit,
                      ),
                    if (_hotWater == 'collective')
                      ..._splitFields(
                        label:
                            'Eau chaude collective : répartition de la '
                            'consommation',
                        options: hotWaterSplitOptions,
                        choice: _hotWaterSplitChoice,
                        onChanged: (v) =>
                            setState(() => _hotWaterSplitChoice = v),
                        custom: _hotWaterSplit,
                      ),
                    FieldRow(
                      children: [
                        AppTextField(
                          controller: _privateAnnexes,
                          label: 'Locaux privatifs (cave, parking…)',
                          hint: 'Ex. cave n° 12, place de parking n° 4',
                        ),
                        AppTextField(
                          controller: _commonAreas,
                          label: 'Parties communes',
                          hint: 'Ex. local vélos, ascenseur, jardin',
                        ),
                      ],
                    ),
                    AppTextField(
                      controller: _itAccess,
                      label: 'Internet / TV',
                      hint: 'Ex. raccordement fibre, prise TV',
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
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        'Tout figure sur la première page du DPE : classe '
                        'énergie, date, numéro ADEME et estimation des coûts '
                        'annuels d’énergie (fourchette et année des prix).',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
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
                          hint: '13 caractères, ex. 2369E0123456X',
                        ),
                      ],
                    ),
                    FieldRow(
                      children: [
                        AppTextField(
                          controller: _energyMin,
                          label: 'Dépenses d’énergie : minimum',
                          hint: 'Ex. 750',
                          suffixText: '€/an',
                          keyboardType: TextInputType.number,
                        ),
                        AppTextField(
                          controller: _energyMax,
                          label: 'maximum',
                          hint: 'Ex. 1 050',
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
                    Padding(
                      padding: const EdgeInsets.only(top: 4, bottom: 4),
                      child: Text(
                        'Un diagnostic gaz ou électricité n’est annexé au bail '
                        'que si l’installation a plus de 15 ans.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    FieldRow(
                      children: [
                        AppTextField(
                          controller: _electricityYear,
                          label: 'Installation électrique : année',
                          hint: 'Ex. 1998',
                          keyboardType: TextInputType.number,
                          validator: _yearValidator,
                          onChanged: (_) => setState(() {}),
                        ),
                        if (_electricityYear.text.trim().isEmpty)
                          AppDropdown<bool?>(
                            label: 'Sinon, son âge',
                            value: _electricityOld,
                            items: const {
                              null: 'Non renseigné',
                              false: 'Moins de 15 ans',
                              true: 'Plus de 15 ans',
                            },
                            onChanged: (v) =>
                                setState(() => _electricityOld = v),
                          ),
                      ],
                    ),
                    FieldRow(
                      children: [
                        AppDropdown<bool?>(
                          label: 'Installation intérieure de gaz',
                          value: _hasGas,
                          items: const {
                            null: 'Non renseigné',
                            false: 'Non',
                            true: 'Oui',
                          },
                          onChanged: (v) => setState(() => _hasGas = v),
                        ),
                        if (_hasGas == true)
                          AppTextField(
                            controller: _gasYear,
                            label: 'Gaz : année d’installation',
                            hint: 'Ex. 2005',
                            keyboardType: TextInputType.number,
                            validator: _yearValidator,
                            onChanged: (_) => setState(() {}),
                          ),
                        if (_hasGas == true && _gasYear.text.trim().isEmpty)
                          AppDropdown<bool?>(
                            label: 'Sinon, son âge',
                            value: _gasOld,
                            items: const {
                              null: 'Non renseigné',
                              false: 'Moins de 15 ans',
                              true: 'Plus de 15 ans',
                            },
                            onChanged: (v) => setState(() => _gasOld = v),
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

/// Éléments d'équipement du logement, à cocher par groupe (cuisine,
/// sanitaires, autres).
class _EquipmentChips extends StatelessWidget {
  const _EquipmentChips({required this.selected, required this.onChanged});
  final Set<DwellingEquipment> selected;
  final ValueChanged<Set<DwellingEquipment>> onChanged;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Éléments d’équipement du logement (au moins une cuisine et des '
            'sanitaires)',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          for (final g in EquipmentGroup.values) ...[
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 4),
              child: Text(g.label, style: small),
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final e in DwellingEquipment.values.where(
                  (e) => e.group == g,
                ))
                  FilterChip(
                    label: Text(e.label),
                    selected: selected.contains(e),
                    onSelected: (on) => onChanged(
                      on ? {...selected, e} : ({...selected}..remove(e)),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
