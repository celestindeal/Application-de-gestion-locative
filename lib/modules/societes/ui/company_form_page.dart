import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../dossiers/report_export.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../../patrimoine/ui/building_style.dart';
import '../models/company.dart';
import '../../taches/models/project_note.dart';
import '../../taches/ui/notes_section.dart';
import '../societes_providers.dart';

/// Création / fiche d'une société.
class CompanyFormPage extends ConsumerStatefulWidget {
  const CompanyFormPage({super.key, this.companyId, this.returnTo});
  final String? companyId;

  /// Page où revenir après l'enregistrement (sinon la liste).
  final String? returnTo;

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
  final _capital = TextEditingController();
  final _rcsCity = TextEditingController();
  final _managerTitle = TextEditingController(text: 'gérant');
  final _managerAuthority = TextEditingController();
  final _phone = TextEditingController();
  bool? _family;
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
        _capital.text = c.capitalCents == null
            ? ''
            : Money.toInput(c.capitalCents!);
        _rcsCity.text = c.rcsCity;
        _managerTitle.text = c.managerTitle;
        _managerAuthority.text = c.managerAuthority;
        _phone.text = c.phone;
        _family = c.familyCompany;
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
      _capital,
      _rcsCity,
      _managerTitle,
      _managerAuthority,
      _phone,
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
      capitalCents: Money.parse(_capital.text),
      rcsCity: _rcsCity.text.trim(),
      managerTitle: _managerTitle.text.trim(),
      managerAuthority: _managerAuthority.text.trim(),
      familyCompany: _family,
      phone: _phone.text.trim(),
      createdAt: _existing?.createdAt,
    );
    await ref.read(companyRepositoryProvider).save(company);
    if (!mounted) return;
    showMessage(context, _isEdit ? 'Société mise à jour' : 'Société ajoutée');
    context.go(widget.returnTo ?? '/societes');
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
      actions: [
        if (_isEdit && _existing != null)
          ReportExportButton.company(_existing!.id),
        if (_isEdit && _existing != null)
          IconButton(
            tooltip: 'Supprimer',
            icon: const Icon(AppIcons.delete),
            onPressed: () => _delete(owned),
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
                        controller: _name,
                        label: personal ? 'Libellé' : 'Raison sociale',
                        hint: personal
                            ? 'Ex. Nom propre'
                            : 'Ex. SCI Les Tilleuls',
                        required: true,
                      ),
                      AppDropdown<CompanyKind>(
                        label: 'Forme',
                        value: _kind,
                        items: {for (final k in CompanyKind.values) k: k.label},
                        onChanged: (v) => setState(() => _kind = v ?? _kind),
                      ),
                    ],
                  ),
                  if (personal) ...[
                    const SectionTitle('Propriétaire (bailleur en nom propre)'),
                    AppHint(
                      'Ces coordonnées figurent sur les quittances et les '
                      'baux des immeubles détenus en nom propre.',
                    ),
                    AppTextField(
                      controller: _manager,
                      label: 'Nom et prénom',
                      hint: 'Ex. M. Jean Dupont',
                      required: true,
                    ),
                    AppTextField(controller: _address, label: 'Domicile'),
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
                        AppTextField(
                          controller: _phone,
                          label: 'Téléphone portable (facultatif)',
                          keyboardType: TextInputType.phone,
                        ),
                      ],
                    ),
                  ] else ...[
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
                        AppDropdown<int>(
                          label: "Clôture de l'exercice",
                          value: _fiscalYearEndMonth,
                          items: {
                            for (var m = 1; m <= 12; m++)
                              m: 'Fin ${_months[m - 1]}',
                          },
                          onChanged: (v) =>
                              setState(() => _fiscalYearEndMonth = v ?? 12),
                        ),
                      ],
                    ),
                    const SectionTitle('Pour les contrats de bail'),
                    FieldRow(
                      children: [
                        MoneyField(
                          controller: _capital,
                          label: 'Capital social',
                        ),
                        AppTextField(
                          controller: _rcsCity,
                          label: 'Ville du RCS (greffe)',
                        ),
                        AppTextField(
                          controller: _phone,
                          label: 'Téléphone portable (facultatif)',
                          keyboardType: TextInputType.phone,
                        ),
                      ],
                    ),
                    FieldRow(
                      children: [
                        AppTextField(
                          controller: _managerTitle,
                          label: 'Qualité du représentant',
                          hint: 'gérant, cogérant…',
                        ),
                        AppTextField(
                          controller: _managerAuthority,
                          label: 'Pouvoirs tenus de',
                          hint: 'Ex. l’article 15 des statuts',
                        ),
                      ],
                    ),
                    if (_kind == CompanyKind.sciIr ||
                        _kind == CompanyKind.sciIs) ...[
                      AppDropdown<bool?>(
                        label: 'SCI familiale',
                        value: _family,
                        items: const {
                          null: 'Non renseigné',
                          true: 'Oui : associés tous parents ou alliés',
                          false: 'Non',
                        },
                        onChanged: (v) => setState(() => _family = v),
                      ),
                      AppHint(
                        'Familiale seulement si tous les associés sont '
                        'parents ou alliés jusqu’au 4e degré inclus. '
                        'Concubins et partenaires de PACS ne sont ni '
                        'parents ni alliés : une SCI entre eux n’est pas '
                        'familiale.',
                      ),
                      if (_family == false)
                        AppNotice(
                          'SCI non familiale : bail vide de 6 ans '
                          'minimum, pas de congé pour reprise, et pas de '
                          'caution personne physique (sauf locataire '
                          'étudiant non boursier). Visale reste possible.',
                          tone: AppTone.warn,
                        ),
                    ],
                  ],
                  AppTextField(controller: _notes, label: 'Notes', maxLines: 3),
                  if (_isEdit) ...[
                    const SizedBox(height: AppSpace.xl),
                    NotesSection(
                      NoteTarget.of(NoteSubject.societe, widget.companyId!),
                    ),
                    const SizedBox(height: AppSpace.xl),
                    AppSection(
                      title: 'Immeubles (${owned.length})',
                      child: owned.isEmpty
                          ? const AppHint('Aucun immeuble rattaché.')
                          : Column(
                              children: [
                                for (final (i, b) in owned.indexed)
                                  AppListRow(
                                    first: i == 0,
                                    icon: AppIcons.building,
                                    title: b.name,
                                    trailing: StatusText(
                                      b.status.label,
                                      tone: b.status.tone,
                                    ),
                                    onTap: () =>
                                        context.go('/patrimoine/${b.id}'),
                                  ),
                              ],
                            ),
                    ),
                  ],
                ],
              ),
            ),
    );
  }
}
