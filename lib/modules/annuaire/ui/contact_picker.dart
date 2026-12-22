import 'package:flutter/material.dart';

import '../../../core/ui/ui.dart';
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
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.contacts.where((c) => c.matches(_query.text)).toList();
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
              padding: const EdgeInsets.fromLTRB(
                AppSpace.l,
                0,
                AppSpace.l,
                AppSpace.s,
              ),
              child: AppSearchField(
                controller: _query,
                autofocus: widget.contacts.length > 8,
                hint: 'Rechercher dans l’annuaire',
                onChanged: () => setState(() {}),
              ),
            ),
            Flexible(
              child: list.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(horizontal: AppSpace.l),
                      child: AppHint('Aucun contact trouvé.'),
                    )
                  : ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.s,
                      ),
                      children: [
                        for (final (i, c) in list.indexed)
                          AppListRow(
                            first: i == 0,
                            title: c.displayName,
                            subtitle: [
                              c.role.label,
                              c.phone,
                            ].where((s) => s.isNotEmpty).join(' · '),
                            onTap: () => Navigator.pop(context, c),
                          ),
                      ],
                    ),
            ),
            const SizedBox(height: AppSpace.s),
          ],
        ),
      ),
    );
  }
}
