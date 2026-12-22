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
    void add() => context.go('/emprunts/nouveau?immeuble=${building.id}');
    if (loans.isEmpty) {
      return EmptyState(
        icon: AppIcons.loan,
        title: 'Aucun emprunt',
        message:
            "Rattachez le prêt qui finance l'immeuble pour suivre "
            'le capital restant dû et les intérêts.',
        action: FilledButton(
          onPressed: add,
          child: const Text('Ajouter un emprunt'),
        ),
      );
    }
    return PageContent(
      children: [
        AppSection(
          title: '${loans.length} emprunt${loans.length > 1 ? 's' : ''}',
          action: OutlinedButton.icon(
            onPressed: add,
            icon: const Icon(AppIcons.add),
            label: const Text('Ajouter un emprunt'),
          ),
          child: LoanList(loans: loans),
        ),
      ],
    );
  }
}
