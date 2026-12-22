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
    void add() => context.go('/annuaire/nouveau');
    return PageScaffold(
      title: 'Annuaire',
      primary: PrimaryAction(
        label: 'Nouveau contact',
        icon: AppIcons.addPerson,
        onPressed: add,
      ),
      children: [
        AsyncView(
          value: contacts,
          builder: (list) {
            if (list.isEmpty) {
              return EmptyState(
                icon: AppIcons.contacts,
                title: 'Annuaire vide',
                message:
                    'Artisans, notaire, banquier, courtier, syndic, '
                    'comptable : gardez vos contacts sous la main et '
                    'rattachez-les aux devis.',
                action: OutlinedButton(
                  onPressed: add,
                  child: const Text('Nouveau contact'),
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
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: AppSize.reading,
                    ),
                    child: AppSearchField(
                      controller: _query,
                      hint: 'Nom, entreprise, métier, téléphone…',
                      onChanged: () => setState(() {}),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpace.m),
                Wrap(
                  spacing: AppSpace.s,
                  runSpacing: AppSpace.s,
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
                const SizedBox(height: AppSpace.l),
                if (shown.isEmpty)
                  const AppHint('Aucun contact ne correspond.'),
                for (final (i, c) in shown.indexed)
                  ContactTile(contact: c, first: i == 0),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// Ligne de contact avec appel et e-mail en un clic.
class ContactTile extends StatelessWidget {
  const ContactTile({super.key, required this.contact, this.first = false});
  final Contact contact;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final c = contact;
    return AppListRow(
      first: first,
      title: c.displayName,
      subtitle: [c.role.label, if (c.trades.isNotEmpty) c.trades].join(' · '),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (c.rating > 0 && context.isWide) ...[
            AppRating(c.rating),
            const SizedBox(width: AppSpace.l),
          ],
          if (c.phone.isNotEmpty)
            IconButton(
              tooltip: 'Appeler ${c.phone}',
              onPressed: () =>
                  FileIO.openUrl('tel:${c.phone.replaceAll(' ', '')}'),
              icon: const Icon(AppIcons.call),
            ),
          if (c.email.isNotEmpty)
            IconButton(
              tooltip: 'Écrire à ${c.email}',
              onPressed: () => FileIO.openUrl('mailto:${c.email}'),
              icon: const Icon(AppIcons.mail),
            ),
        ],
      ),
      onTap: () => context.go('/annuaire/${c.id}'),
    );
  }
}
