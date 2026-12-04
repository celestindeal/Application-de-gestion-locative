import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/ui/ui.dart';
import '../annuaire_providers.dart';
import '../models/contact.dart';

/// Création / modification d'un contact.
class ContactFormPage extends ConsumerStatefulWidget {
  const ContactFormPage({super.key, this.contactId});
  final String? contactId;

  @override
  ConsumerState<ContactFormPage> createState() => _ContactFormPageState();
}

class _ContactFormPageState extends ConsumerState<ContactFormPage> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _company = TextEditingController();
  final _trades = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _address = TextEditingController();
  final _notes = TextEditingController();
  ContactRole _role = ContactRole.artisan;
  int _rating = 0;
  Contact? _existing;
  bool _loading = true;

  bool get _isEdit => widget.contactId != null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_isEdit) {
      final c = await ref
          .read(contactRepositoryProvider)
          .getById(widget.contactId!);
      if (c != null) {
        _existing = c;
        _name.text = c.name;
        _company.text = c.company;
        _trades.text = c.trades;
        _phone.text = c.phone;
        _email.text = c.email;
        _address.text = c.address;
        _notes.text = c.notes;
        _role = c.role;
        _rating = c.rating;
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  void dispose() {
    for (final c in [
      _name,
      _company,
      _trades,
      _phone,
      _email,
      _address,
      _notes,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_name.text.trim().isEmpty && _company.text.trim().isEmpty) {
      showMessage(context, 'Indiquez un nom ou une entreprise', error: true);
      return;
    }
    final c = Contact(
      id: _existing?.id ?? const Uuid().v4(),
      name: _name.text.trim(),
      company: _company.text.trim(),
      role: _role,
      trades: _trades.text.trim(),
      phone: _phone.text.trim(),
      email: _email.text.trim(),
      address: _address.text.trim(),
      rating: _rating,
      notes: _notes.text.trim(),
      createdAt: _existing?.createdAt,
    );
    await ref.read(contactRepositoryProvider).save(c);
    if (!mounted) return;
    showMessage(context, _isEdit ? 'Contact mis à jour' : 'Contact ajouté');
    context.go('/annuaire');
  }

  Future<void> _delete() async {
    final ok = await confirmDialog(
      context,
      title: 'Supprimer le contact ?',
      message: '« ${_existing?.displayName} » sera supprimé de l\'annuaire.',
      confirmLabel: 'Supprimer',
      destructive: true,
    );
    if (!ok) return;
    await ref.read(contactRepositoryProvider).delete(widget.contactId!);
    if (mounted) context.go('/annuaire');
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      title: _isEdit ? 'Contact' : 'Nouveau contact',
      breadcrumbs: const [('Annuaire', '/annuaire')],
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
                  FieldRow(
                    children: [
                      AppTextField(controller: _name, label: 'Nom'),
                      AppTextField(
                        controller: _company,
                        label: 'Entreprise / étude / agence',
                      ),
                    ],
                  ),
                  FieldRow(
                    children: [
                      AppDropdown<ContactRole>(
                        label: 'Rôle',
                        value: _role,
                        items: {for (final r in ContactRole.values) r: r.label},
                        onChanged: (v) => setState(() => _role = v ?? _role),
                      ),
                      AppTextField(
                        controller: _trades,
                        label: 'Métiers',
                        hint: 'plomberie, électricité…',
                      ),
                    ],
                  ),
                  FieldRow(
                    children: [
                      AppTextField(
                        controller: _phone,
                        label: 'Téléphone',
                        keyboardType: TextInputType.phone,
                        autofillHints: const [AutofillHints.telephoneNumber],
                      ),
                      AppTextField(
                        controller: _email,
                        label: 'E-mail',
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.email],
                      ),
                    ],
                  ),
                  AppTextField(controller: _address, label: 'Adresse'),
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
                  AppTextField(
                    controller: _notes,
                    label: 'Notes (tarifs, délais, chantiers réalisés…)',
                    maxLines: 4,
                  ),
                ],
              ),
            ),
    );
  }
}
