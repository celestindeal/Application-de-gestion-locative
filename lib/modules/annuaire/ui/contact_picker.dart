import 'package:flutter/material.dart';

import '../models/contact.dart';

/// Choix d'un contact de l'annuaire (recherche par nom, entreprise,
/// téléphone…). Renvoie null si l'utilisateur ferme sans choisir.
Future<Contact?> pickContact(BuildContext context, List<Contact> contacts) =>
    showModalBottomSheet<Contact>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .85,
      ),
      builder: (_) => _ContactPicker(contacts: contacts),
    );

class _ContactPicker extends StatefulWidget {
  const _ContactPicker({required this.contacts});
  final List<Contact> contacts;

  @override
  State<_ContactPicker> createState() => _ContactPickerState();
}

class _ContactPickerState extends State<_ContactPicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final list = widget.contacts.where((c) => c.matches(_query)).toList();
    return SafeArea(
      child: Padding(
        // Laisse la place au clavier sur iPhone.
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                autofocus: widget.contacts.length > 8,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Rechercher dans l’annuaire',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            Flexible(
              child: list.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Aucun contact trouvé.',
                        textAlign: TextAlign.center,
                      ),
                    )
                  : ListView(
                      shrinkWrap: true,
                      children: [
                        for (final c in list)
                          ListTile(
                            leading: const Icon(Icons.person_outline),
                            title: Text(c.displayName),
                            subtitle: Text(
                              [
                                c.role.label,
                                c.phone,
                              ].where((s) => s.isNotEmpty).join(' · '),
                            ),
                            onTap: () => Navigator.pop(context, c),
                          ),
                      ],
                    ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
