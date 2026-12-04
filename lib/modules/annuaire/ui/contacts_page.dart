import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/platform/file_io.dart';
import '../../../core/ui/ui.dart';
import '../annuaire_providers.dart';
import '../models/contact.dart';

/// Annuaire : artisans, notaires, banquiers… avec recherche et filtre.
class ContactsPage extends ConsumerStatefulWidget {
  const ContactsPage({super.key});

  @override
  ConsumerState<ContactsPage> createState() => _ContactsPageState();
}

class _ContactsPageState extends ConsumerState<ContactsPage> {
  final _query = TextEditingController();
  ContactRole? _role;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final contacts = ref.watch(contactsProvider);
    return PageScaffold(
      title: 'Annuaire',
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.go('/annuaire/nouveau'),
        icon: const Icon(Icons.person_add_alt),
        label: const Text('Nouveau contact'),
      ),
      body: AsyncView(
        value: contacts,
        builder: (list) {
          if (list.isEmpty) {
            return EmptyState(
              icon: Icons.contacts_outlined,
              title: 'Annuaire vide',
              message:
                  'Artisans, notaire, banquier, courtier, syndic, comptable : '
                  'gardez vos contacts sous la main et rattachez-les aux devis.',
              action: FilledButton.icon(
                onPressed: () => context.go('/annuaire/nouveau'),
                icon: const Icon(Icons.person_add_alt),
                label: const Text('Nouveau contact'),
              ),
            );
          }
          final roles = ContactRole.values
              .where((r) => list.any((c) => c.role == r))
              .toList();
          final shown = list
              .where((c) => _role == null || c.role == _role)
              .where((c) => c.matches(_query.text))
              .toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
            children: [
              TextField(
                controller: _query,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Nom, entreprise, métier, téléphone…',
                  border: const OutlineInputBorder(),
                  isDense: true,
                  suffixIcon: _query.text.isEmpty
                      ? null
                      : IconButton(
                          onPressed: () => setState(_query.clear),
                          icon: const Icon(Icons.clear),
                        ),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Tous'),
                    selected: _role == null,
                    onSelected: (_) => setState(() => _role = null),
                  ),
                  for (final r in roles)
                    ChoiceChip(
                      label: Text(r.label),
                      selected: _role == r,
                      onSelected: (_) => setState(() => _role = r),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              if (shown.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Aucun contact ne correspond.'),
                ),
              for (final c in shown) ContactTile(contact: c),
            ],
          );
        },
      ),
    );
  }
}

/// Ligne de contact avec appel et e-mail en un clic.
class ContactTile extends StatelessWidget {
  const ContactTile({super.key, required this.contact, this.dense = false});
  final Contact contact;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final c = contact;
    final tile = ListTile(
      dense: dense,
      leading: CircleAvatar(
        child: Text(
          (c.name.isNotEmpty ? c.name : c.company).characters.firstOrNull
                  ?.toUpperCase() ??
              '?',
        ),
      ),
      title: Text(c.displayName),
      subtitle: Text(
        [
          c.role.label,
          if (c.trades.isNotEmpty) c.trades,
          if (c.rating > 0) '★' * c.rating,
        ].join(' · '),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (c.phone.isNotEmpty)
            IconButton(
              tooltip: 'Appeler ${c.phone}',
              onPressed: () =>
                  FileIO.openUrl('tel:${c.phone.replaceAll(' ', '')}'),
              icon: const Icon(Icons.call_outlined),
            ),
          if (c.email.isNotEmpty)
            IconButton(
              tooltip: 'Écrire à ${c.email}',
              onPressed: () => FileIO.openUrl('mailto:${c.email}'),
              icon: const Icon(Icons.mail_outline),
            ),
        ],
      ),
      onTap: () => context.go('/annuaire/${c.id}'),
    );
    return dense
        ? tile
        : Card(margin: const EdgeInsets.symmetric(vertical: 4), child: tile);
  }
}
