import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/ui/ui.dart';
import '../../patrimoine/models/building.dart';
import '../models/work_project.dart';
import '../travaux_providers.dart';
import 'work_projects_page.dart';

/// Onglet « Travaux » de la fiche immeuble.
class BuildingWorksTab extends ConsumerWidget {
  const BuildingWorksTab({super.key, required this.building});
  final Building building;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final projects = ref.watch(projectsOfBuildingProvider(building.id));
    final add = FilledButton.tonalIcon(
      onPressed: () => context.go('/travaux/nouveau?immeuble=${building.id}'),
      icon: const Icon(Icons.add),
      label: const Text('Nouveau chantier'),
    );
    if (projects.isEmpty) {
      return EmptyState(
        icon: Icons.construction_outlined,
        title: 'Aucun chantier',
        message:
            'Planning, devis, factures et budget des travaux de '
            "l'immeuble.",
        action: add,
      );
    }
    return ProjectList(
      showBuilding: false,
      header: Align(
        alignment: Alignment.centerRight,
        child: Padding(padding: const EdgeInsets.only(bottom: 8), child: add),
      ),
      open: projects
          .where((p) => p.status != WorkProjectStatus.termine)
          .toList(),
      done: projects
          .where((p) => p.status == WorkProjectStatus.termine)
          .toList(),
    );
  }
}
