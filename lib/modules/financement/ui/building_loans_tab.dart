import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/ui/ui.dart';
import '../../patrimoine/models/building.dart';
import '../financement_providers.dart';
import 'loans_page.dart';

/// Onglet « Emprunts » de la fiche immeuble.
class BuildingLoansTab extends ConsumerWidget {
  const BuildingLoansTab({super.key, required this.building});
  final Building building;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loans = ref.watch(loansOfBuildingProvider(building.id));
    final add = FilledButton.tonalIcon(
      onPressed: () => context.go('/emprunts/nouveau?immeuble=${building.id}'),
      icon: const Icon(Icons.add),
      label: const Text('Ajouter un emprunt'),
    );
    if (loans.isEmpty) {
      return EmptyState(
        icon: Icons.account_balance_outlined,
        title: 'Aucun emprunt',
        message:
            "Rattachez le prêt qui finance l'immeuble pour suivre "
            'le capital restant dû et les intérêts.',
        action: add,
      );
    }
    return LoanList(
      loans: loans,
      header: Align(
        alignment: Alignment.centerRight,
        child: Padding(padding: const EdgeInsets.only(bottom: 8), child: add),
      ),
    );
  }
}
