import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../societes/models/company.dart';
import '../../societes/societes_providers.dart';
import '../models/building.dart';
import '../models/lease_info.dart';
import '../patrimoine_providers.dart';
import 'building_style.dart';

class BuildingFormPage extends ConsumerStatefulWidget {
  const BuildingFormPage({super.key, this.buildingId, this.returnTo});
  final String? buildingId;

  /// Page où revenir après l'enregistrement (sinon la fiche immeuble).
  final String? returnTo;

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
  final _permitRef = TextEditingController();
  final List<(TextEditingController, TextEditingController)> _coLandlords = [];
  bool? _collective;
  String _period = '';
  bool? _tenseZone;
  bool? _rentControl;
  RentalPermit _permit = RentalPermit.unknown;
  bool _easement = false;
  bool _noiseZone = false;
  DateTime? _erpDate;
  bool _mandate = false;
  BuildingStatus _status = BuildingStatus.location;
  bool _coOwnership = false;
  DateTime? _purchaseDate;
  String? _companyId;
  List<Company> _companies = const [];
  Building? _existing;
  bool _loading = true;

  bool get _isEdit => widget.buildingId != null;

  /// Immeuble d'un projet en cours : étape pilotée par la piste, société
  /// choisie au passage en acquis (peut rester « à définir »).
  bool get _project => _existing?.isProject ?? false;

  /// Étapes proposées pour un immeuble du patrimoine (les projets se
  /// créent depuis Prospection).
  List<BuildingStatus> get _statusChoices => [
    for (final s in BuildingStatus.values)
      if (!s.isProject || s == _existing?.status) s,
  ];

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
        final li = b.leaseInfo;
        _collective = li.collective;
        _period = constructionPeriods.contains(li.constructionPeriod)
            ? li.constructionPeriod
            : '';
        _tenseZone = li.tenseZone;
        _rentControl = li.rentControl;
        _permit = li.rentalPermit;
        _permitRef.text = li.rentalPermitRef;
        _easement = li.mainResidenceEasement;
        _noiseZone = li.noiseZone;
        _erpDate = li.erpDate;
        _mandate = li.coLandlordsMandate;
        for (final c in li.coLandlords) {
          _coLandlords.add((
            TextEditingController(text: c.name),
            TextEditingController(text: c.address),
          ));
        }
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
      _permitRef,
      for (final (a, b) in _coLandlords) ...[a, b],
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    var companyId = _companyId;
    if (companyId == null && !_project) {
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
      companyId: companyId ?? '',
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
      leaseInfo: BuildingLeaseInfo(
        collective: _collective,
        constructionPeriod: _period,
        tenseZone: _tenseZone,
        rentControl: _rentControl,
        rentalPermit: _permit,
        rentalPermitRef: _permitRef.text.trim(),
        mainResidenceEasement: _easement,
        noiseZone: _noiseZone,
        erpDate: _erpDate,
        coLandlords: [
          for (final (n, a) in _coLandlords)
            if (n.text.trim().isNotEmpty)
              CoLandlord(name: n.text.trim(), address: a.text.trim()),
        ],
        coLandlordsMandate: _mandate,
      ),
      createdAt: _existing?.createdAt,
    );
    await ref.read(buildingRepositoryProvider).save(building);
    if (!mounted) return;
    showMessage(context, _isEdit ? 'Immeuble mis à jour' : 'Immeuble ajouté');
    context.go(widget.returnTo ?? buildingPath(building));
  }

  List<Widget> _leaseSection(BuildContext context) {
    const yesNo = {null: 'Non renseigné', true: 'Oui', false: 'Non'};
    final personal =
        _companyId == null ||
        _companyId == Company.personalId ||
        _companies.any((c) => c.id == _companyId && c.isPersonal);
    return [
      const SectionTitle('Pour les contrats de bail'),
      FieldRow(
        children: [
          AppDropdown<bool?>(
            label: "Type d'habitat",
            value: _collective,
            items: const {
              null: 'Non renseigné',
              true: 'Immeuble collectif',
              false: 'Habitat individuel',
            },
            onChanged: (v) => setState(() => _collective = v),
          ),
          AppDropdown<String>(
            label: 'Période de construction (si année inconnue)',
            value: _period,
            items: {'': '—', for (final p in constructionPeriods) p: p},
            onChanged: (v) => setState(() => _period = v ?? ''),
          ),
        ],
      ),
      FieldRow(
        children: [
          AppDropdown<bool?>(
            label: 'Commune en zone tendue',
            value: _tenseZone,
            items: yesNo,
            onChanged: (v) => setState(() => _tenseZone = v),
          ),
          AppDropdown<bool?>(
            label: 'Encadrement des loyers',
            value: _rentControl,
            items: yesNo,
            onChanged: (v) => setState(() => _rentControl = v),
          ),
        ],
      ),
      AppHint(
        'Zone tendue : à vérifier sur le simulateur de service-public.fr '
        '(« Le logement est-il situé en zone tendue ? »). L’encadrement '
        'des loyers ne concerne que quelques villes (Paris, Lille, Lyon, '
        'Montpellier, Bordeaux…).',
      ),
      FieldRow(
        children: [
          AppDropdown<RentalPermit>(
            label: 'Permis de louer (commune)',
            value: _permit,
            items: {for (final r in RentalPermit.values) r: r.label},
            onChanged: (v) =>
                setState(() => _permit = v ?? RentalPermit.unknown),
          ),
          if (_permit == RentalPermit.declaration ||
              _permit == RentalPermit.authorization)
            AppTextField(
              controller: _permitRef,
              label: 'N° d’autorisation / de récépissé',
            ),
        ],
      ),
      AppHint(
        'Permis de louer : demandez à la mairie si une déclaration ou une '
        'autorisation préalable de mise en location est exigée ; sinon, '
        'choisissez « Aucune formalité ». État des risques (ERP) : gratuit sur '
        'errial.georisques.gouv.fr, à refaire s’il a plus de 6 mois à la '
        'signature.',
      ),
      DateField(
        label: 'Date de l’état des risques (ERP)',
        value: _erpDate,
        clearable: true,
        onChanged: (d) => setState(() => _erpDate = d),
      ),
      AppSwitch(
        title: 'Servitude de résidence principale',
        subtitle:
            'Art. L. 151-14-1 du code de l’urbanisme : instaurée par la '
            'commune pour certaines constructions neuves.',
        value: _easement,
        onChanged: (v) => setState(() => _easement = v),
      ),
      AppSwitch(
        title: 'Zone de bruit d’un aérodrome',
        value: _noiseZone,
        onChanged: (v) => setState(() => _noiseZone = v),
      ),
      if (personal) ...[
        const SectionTitle('Autres propriétaires (nom propre)'),
        AppHint(
          'Couple, indivision : tous les propriétaires sont bailleurs et '
          'signent le bail, sauf mandat écrit donné à l’un d’eux. La '
          'personne des Paramètres est toujours bailleur.',
        ),
        for (final (n, a) in _coLandlords)
          Row(
            children: [
              Expanded(
                child: FieldRow(
                  children: [
                    AppTextField(
                      controller: n,
                      label: 'Civilité, prénom et nom',
                    ),
                    AppTextField(controller: a, label: 'Domicile'),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Retirer',
                icon: const Icon(AppIcons.close),
                onPressed: () =>
                    setState(() => _coLandlords.removeWhere((e) => e.$1 == n)),
              ),
            ],
          ),
        TextButton.icon(
          onPressed: () => setState(
            () => _coLandlords.add((
              TextEditingController(),
              TextEditingController(),
            )),
          ),
          icon: const Icon(AppIcons.addPerson),
          label: const Text('Ajouter un propriétaire'),
        ),
        if (_coLandlords.isNotEmpty)
          AppSwitch(
            title: 'Mandat écrit des autres propriétaires',
            subtitle: 'Seule la personne des Paramètres signe.',
            value: _mandate,
            onChanged: (v) => setState(() => _mandate = v),
          ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      title: _isEdit ? "Modifier l'immeuble" : 'Nouvel immeuble',
      breadcrumbs: _project
          ? [
              ('Prospection', '/prospection'),
              (_existing!.name, buildingPath(_existing!)),
            ]
          : const [('Immeubles & lots', '/patrimoine')],
      actions: [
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
                  AppTextField(
                    controller: _name,
                    label: "Nom de l'immeuble",
                    hint: 'Ex. 12 rue Victor Hugo',
                    required: true,
                  ),
                  FieldRow(
                    children: [
                      AppDropdown<String?>(
                        label: _project
                            ? 'Société acquéreuse envisagée'
                            : 'Propriétaire',
                        value: _companyId,
                        items: {
                          if (_project) '': 'À définir à l’achat',
                          if (_companies.isEmpty && !_project)
                            null: 'Nom propre',
                          for (final c in _companies)
                            c.id: '${c.name} (${c.kind.label})',
                        },
                        onChanged: (v) => setState(() => _companyId = v),
                      ),
                      if (!_project)
                        AppDropdown<BuildingStatus>(
                          label: 'Étape',
                          value: _status,
                          items: {for (final s in _statusChoices) s: s.label},
                          onChanged: (v) =>
                              setState(() => _status = v ?? _status),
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
                      FieldAligned(
                        child: AppSwitch(
                          title: 'En copropriété',
                          value: _coOwnership,
                          onChanged: (v) => setState(() => _coOwnership = v),
                        ),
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
                  ..._leaseSection(context),
                  AppTextField(controller: _notes, label: 'Notes', maxLines: 4),
                ],
              ),
            ),
    );
  }
}
