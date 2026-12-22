import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ui/ui.dart';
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
    final value = companies.any((c) => c.id == scope) ? scope : null;
    return DropdownButtonFormField<String?>(
      initialValue: value,
      key: ValueKey(value),
      isExpanded: true,
      style: context.text.bodyMedium,
      icon: const Icon(AppIcons.expand),
      iconSize: AppSize.icon,
      // La liste réserve 24 px à son contenu : le champ garde la hauteur
      // d'un bouton.
      decoration: InputDecoration(
        contentPadding: EdgeInsets.symmetric(
          horizontal: AppSpace.s,
          vertical: context.isWide ? AppSpace.xs : AppSpace.s + 2,
        ),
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
