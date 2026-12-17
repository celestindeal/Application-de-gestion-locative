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
    final planned = building.isProject;
    final add = FilledButton.tonalIcon(
      onPressed: () => context.go('/travaux/nouveau?immeuble=${building.id}'),
      icon: const Icon(Icons.add),
      label: Text(planned ? 'Envisager un chantier' : 'Nouveau chantier'),
    );
    if (projects.isEmpty) {
      return EmptyState(
        icon: Icons.construction_outlined,
        title: planned ? 'Aucun travaux envisagés' : 'Aucun chantier',
        message: planned
            ? 'Imaginez les travaux du projet : chantiers, tâches et planning '
                  '(Gantt), budget, devis des artisans. Ils servent aux '
                  'simulations et rejoignent la rubrique Travaux à l’achat.'
            : 'Planning, devis, factures et budget des travaux de '
                  "l'immeuble.",
        action: add,
      );
    }
    final theme = Theme.of(context);
    return ProjectList(
      showBuilding: false,
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (planned)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'Travaux envisagés : visibles seulement dans ce projet. '
                'Ils rejoindront la rubrique Travaux au passage en acquis '
                '(le planning pourra être recalé sur la date de l’acte).',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: add,
            ),
          ),
        ],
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
