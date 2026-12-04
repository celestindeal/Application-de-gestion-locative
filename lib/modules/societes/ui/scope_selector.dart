import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/company.dart';
import '../societes_providers.dart';

/// Choix du périmètre affiché : toutes les sociétés, ou une seule.
/// Masqué tant qu'il n'y a qu'une société.
class ScopeSelector extends ConsumerWidget {
  const ScopeSelector({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final companies = ref.watch(companiesProvider).value ?? const <Company>[];
    final scope = ref.watch(scopeProvider);
    if (companies.length < 2) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final value = companies.any((c) => c.id == scope) ? scope : null;
    return DropdownButtonFormField<String?>(
      initialValue: value,
      key: ValueKey(value),
      isExpanded: true,
      style: theme.textTheme.bodyMedium,
      decoration: InputDecoration(
        isDense: true,
        prefixIcon: const Icon(Icons.business_outlined, size: 18),
        prefixIconConstraints: const BoxConstraints(minWidth: 36),
        filled: true,
        fillColor: theme.colorScheme.surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      ),
      items: [
        const DropdownMenuItem(
          value: null,
          child: Text('Toutes les sociétés', overflow: TextOverflow.ellipsis),
        ),
        for (final c in companies)
          DropdownMenuItem(
            value: c.id,
            child: Text(c.name, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (id) => ref.read(scopeProvider.notifier).select(id),
    );
  }
}
