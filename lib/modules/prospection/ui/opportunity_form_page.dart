import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../annuaire/annuaire_providers.dart';
import '../../annuaire/models/contact.dart';
import '../../annuaire/ui/contact_picker.dart';
import '../models/opportunity.dart';
import '../opportunity_contacts.dart';
import '../models/search_mandate.dart';
import '../project_service.dart';
import '../prospection_providers.dart';

/// Création / modification d'une piste.
class OpportunityFormPage extends ConsumerStatefulWidget {
  const OpportunityFormPage({super.key, this.opportunityId, this.searchId});
  final String? opportunityId;

  /// Recherche pré-sélectionnée (création depuis un filtre).
  final String? searchId;

  @override
  ConsumerState<OpportunityFormPage> createState() =>
      _OpportunityFormPageState();
}

class _OpportunityFormPageState extends ConsumerState<OpportunityFormPage> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _url = TextEditingController();
  final _address = TextEditingController();
  final _postalCode = TextEditingController();
  final _city = TextEditingController();
  final _asking = TextEditingController();
  final _offer = TextEditingController();
  final _surface = TextEditingController();
  final _lots = TextEditingController();
  final _rent = TextEditingController();
  final _dpe = TextEditingController();
  final _contactName = TextEditingController();
  final _contactPhone = TextEditingController();
  final _notes = TextEditingController();
  OpportunityStatus _status = OpportunityStatus.repere;

  /// Fiche annuaire liée au contact (null : nouvelle fiche à l'enregistrement).
  String? _contactId;
  String _linkedName = '';
  ContactRole _contactRole = ContactRole.agent;
  String? _searchId;
  int _rating = 0;
  List<SearchMandate> _searches = const [];
  Opportunity? _existing;
  bool _loading = true;

  bool get _isEdit => widget.opportunityId != null;

  List<TextEditingController> get _controllers => [
    _title,
    _url,
    _address,
    _postalCode,
    _city,
    _asking,
    _offer,
    _surface,
    _lots,
    _rent,
    _dpe,
    _contactName,
    _contactPhone,
    _notes,
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    _searches = await ref.read(searchRepositoryProvider).getAll();
    _searchId = widget.searchId;
    if (_isEdit) {
      final o = await ref
          .read(opportunityRepositoryProvider)
          .getById(widget.opportunityId!);
      if (o != null) {
        _existing = o;
        _title.text = o.title;
        _url.text = o.url;
        _address.text = o.address;
        _postalCode.text = o.postalCode;
        _city.text = o.city;
        _asking.text = _money(o.askingPriceCents);
        _offer.text = _money(o.offerPriceCents);
        _surface.text = o.surface == null ? '' : Pct.toInput(o.surface!);
        _lots.text = o.lotCount?.toString() ?? '';
        _rent.text = _money(o.currentRentCents);
        _dpe.text = o.dpe;
        _contactName.text = o.contactName;
        _contactPhone.text = o.contactPhone;
        _contactId = o.contactId;
        _linkedName = o.contactName;
        final linked = o.contactId == null
            ? null
            : await ref.read(contactRepositoryProvider).getById(o.contactId!);
        if (linked != null) _contactRole = linked.role;
        _notes.text = o.notes;
        _status = o.status;
        _searchId = o.searchId;
        _rating = o.rating;
      }
    }
    if (_searchId != null && !_searches.any((s) => s.id == _searchId)) {
      _searchId = null;
    }
    if (mounted) setState(() => _loading = false);
  }

  static String _money(int? c) => c == null ? '' : Money.toInput(c);

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final e = _existing;
    final o = Opportunity(
      id: e?.id ?? const Uuid().v4(),
      title: _title.text.trim(),
      searchId: _searchId,
      status: _status,
      url: _url.text.trim(),
      address: _address.text.trim(),
      postalCode: _postalCode.text.trim(),
      city: _city.text.trim(),
      askingPriceCents: Money.parse(_asking.text),
      offerPriceCents: Money.parse(_offer.text),
      surface: Pct.parse(_surface.text),
      lotCount: int.tryParse(_lots.text.trim()),
      currentRentCents: Money.parse(_rent.text),
      dpe: _dpe.text.trim().toUpperCase(),
      contactName: _contactName.text.trim(),
      contactPhone: _contactPhone.text.trim(),
      contactId: _contactId,
      rating: _rating,
      visits: e?.visits ?? const [],
      notes: _notes.text.trim(),
      buildingId: e?.buildingId,
      offer: e?.offer,
      statusChangedAt: e == null || e.status != _status
          ? DateTime.now()
          : e.statusChangedAt,
      createdAt: e?.createdAt,
    );
    // Le contact rejoint l'annuaire (fiche choisie, homonyme ou nouvelle).
    final contactId = await linkOpportunityContact(
      contacts: ref.read(contactRepositoryProvider),
      opportunity: o,
      name: o.contactName,
      phone: o.contactPhone,
      contactId: _contactId,
      role: _contactRole,
    );
    final store = ref.read(projectStoreProvider);
    var saved = o.copyWith(contactId: contactId);
    if (saved.buildingId == null) {
      // Nouvelle piste : son projet (immeuble hors patrimoine + lots).
      saved = await store.createProject(saved);
    } else if (saved.status == OpportunityStatus.acquis) {
      await ref.read(opportunityRepositoryProvider).save(saved);
    } else {
      // Enregistre et met le projet à jour (immeuble, suivi d'achat).
      await store.setStatus(saved, saved.status);
    }
    if (!mounted) return;
    showMessage(
      context,
      _isEdit ? 'Piste mise à jour' : 'Projet créé avec ses lots',
    );
    context.go('/prospection/projets/${saved.buildingId}');
  }

  Future<void> _pickContact() async {
    final all = await ref.read(contactRepositoryProvider).getAll()
      ..sort(
        (a, b) =>
            a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()),
      );
    if (!mounted) return;
    final c = await pickContact(context, all);
    if (c == null || !mounted) return;
    setState(() {
      _contactId = c.id;
      _linkedName = c.name.trim().isEmpty ? c.displayName : c.name;
      _contactName.text = _linkedName;
      _contactPhone.text = c.phone;
      _contactRole = c.role;
    });
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      title: _isEdit ? 'Modifier la piste' : 'Nouvelle piste',
      breadcrumbs: const [('Prospection', '/prospection')],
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
                    controller: _title,
                    label: 'Titre',
                    hint: 'Ex. Immeuble 5 lots centre-ville',
                    required: true,
                  ),
                  FieldRow(
                    children: [
                      AppDropdown<OpportunityStatus>(
                        label: 'Étape',
                        value: _status,
                        // « Acquis » : par « Passer en acquis » (société,
                        // acte, prix), pas depuis ce formulaire.
                        items: {
                          for (final s in OpportunityStatus.values)
                            if (s != OpportunityStatus.acquis ||
                                _status == OpportunityStatus.acquis)
                              s: s.label,
                        },
                        onChanged: _status == OpportunityStatus.acquis
                            ? (_) {}
                            : (v) => setState(() => _status = v!),
                      ),
                      AppDropdown<String?>(
                        label: 'Recherche',
                        value: _searchId,
                        items: {
                          null: 'Aucune',
                          for (final s in _searches) s.id: s.name,
                        },
                        onChanged: (v) => setState(() => _searchId = v),
                      ),
                    ],
                  ),
                  AppTextField(
                    controller: _url,
                    label: "Lien de l'annonce",
                    keyboardType: TextInputType.url,
                  ),
                  const SectionTitle('Localisation'),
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
                  const SectionTitle('Prix et caractéristiques'),
                  FieldRow(
                    children: [
                      MoneyField(controller: _asking, label: 'Prix affiché'),
                      MoneyField(controller: _offer, label: 'Mon offre'),
                    ],
                  ),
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
                        controller: _lots,
                        label: _isEdit
                            ? 'Nombre de lots (annonce)'
                            : 'Nombre de lots à créer',
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                      ),
                      AppTextField(
                        controller: _dpe,
                        label: 'DPE',
                        hint: 'A à G',
                      ),
                    ],
                  ),
                  MoneyField(
                    controller: _rent,
                    label: 'Loyers actuels (par mois, HC)',
                  ),
                  if (!_isEdit)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        'La piste devient un projet : un immeuble et ses lots '
                        'sont créés (hors patrimoine), à compléter dans '
                        'l’onglet Lots.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  const SectionTitle('Contact'),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: _pickContact,
                      icon: const Icon(Icons.contacts_outlined),
                      label: const Text('Choisir dans l’annuaire'),
                    ),
                  ),
                  const SizedBox(height: 6),
                  FieldRow(
                    children: [
                      AppTextField(
                        controller: _contactName,
                        label: 'Agent / vendeur',
                        onChanged: (v) {
                          // Autre personne saisie : plus liée à la fiche.
                          if (_contactId != null &&
                              v.trim().toLowerCase() !=
                                  _linkedName.trim().toLowerCase()) {
                            setState(() => _contactId = null);
                          } else {
                            setState(() {});
                          }
                        },
                      ),
                      AppTextField(
                        controller: _contactPhone,
                        label: 'Téléphone',
                        keyboardType: TextInputType.phone,
                      ),
                    ],
                  ),
                  if (_contactName.text.trim().isNotEmpty) ...[
                    if (_contactId == null)
                      AppDropdown<ContactRole>(
                        label: 'Rôle dans l’annuaire',
                        value: _contactRole,
                        items: const {
                          ContactRole.agent: 'Agent immobilier',
                          ContactRole.vendeur: 'Vendeur',
                          ContactRole.notaire: 'Notaire',
                          ContactRole.autre: 'Autre',
                        },
                        onChanged: (v) =>
                            setState(() => _contactRole = v ?? _contactRole),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        _contactId != null
                            ? 'Relié à la fiche « $_linkedName » de '
                                  'l’annuaire.'
                            : 'Ce contact sera ajouté à l’annuaire à '
                                  'l’enregistrement (ou relié à la fiche du '
                                  'même nom).',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                  const SectionTitle('Appréciation'),
                  Row(
                    children: [
                      for (var k = 1; k <= 5; k++)
                        IconButton(
                          tooltip: '$k / 5',
                          onPressed: () =>
                              setState(() => _rating = _rating == k ? 0 : k),
                          icon: Icon(
                            k <= _rating ? Icons.star : Icons.star_border,
                            color: Colors.amber.shade700,
                          ),
                        ),
                    ],
                  ),
                  AppTextField(controller: _notes, label: 'Notes', maxLines: 5),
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
