import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import 'models/contact.dart';

final contactRepositoryProvider = typedRepository(contactType);

/// Contacts par ordre alphabétique.
final contactsProvider = StreamProvider<List<Contact>>(
  (ref) => ref
      .watch(contactRepositoryProvider)
      .watchAll()
      .map(
        (l) => l
          ..sort(
            (a, b) => a.displayName.toLowerCase().compareTo(
              b.displayName.toLowerCase(),
            ),
          ),
      ),
);

final contactProvider = Provider.family<Contact?, String>(
  (ref, id) => (ref.watch(contactsProvider).value ?? const <Contact>[])
      .where((c) => c.id == id)
      .firstOrNull,
);
