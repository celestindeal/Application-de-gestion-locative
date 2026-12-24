import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/ui/ui.dart';
import '../../patrimoine/models/building.dart';
import '../travaux_providers.dart';
import 'estimate_tab.dart';
import 'work_projects_page.dart';

/// Onglet « Travaux » de la fiche immeuble.
class BuildingWorksTab extends ConsumerWidget {
  const BuildingWorksTab({super.key, required this.building});
  final Building building;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final projects = ref.watch(projectsOfBuildingProvider(building.id));
    final planned = building.isProject;
    void add() => context.go('/travaux/nouveau?immeuble=${building.id}');
    final label = planned ? 'Envisager un chantier' : 'Nouveau chantier';
    if (projects.isEmpty) {
      return EmptyState(
        icon: AppIcons.works,
        title: planned ? 'Aucun travaux envisagés' : 'Aucun chantier',
        message: planned
            ? 'Chiffrez les travaux poste par poste, puis planifiez-les et '
                  'comparez les devis des artisans. Le total sert aux '
                  'simulations ; tout rejoint la rubrique Travaux à l’achat.'
            : 'Planning, devis, factures et budget des travaux de '
                  "l'immeuble.",
        action: planned
            ? Wrap(
                spacing: AppSpace.s,
                runSpacing: AppSpace.s,
                alignment: WrapAlignment.center,
                children: [
                  FilledButton(
                    onPressed: () => startEstimate(context, ref, building),
                    child: const Text('Chiffrer les travaux'),
                  ),
                  OutlinedButton(onPressed: add, child: Text(label)),
                ],
              )
            : FilledButton(onPressed: add, child: Text(label)),
      );
    }
    return PageContent(
      children: [
        AppSection(
          title: planned ? 'Travaux envisagés' : 'Chantiers',
          action: OutlinedButton.icon(
            onPressed: add,
            icon: const Icon(AppIcons.add),
            label: Text(label),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (planned)
                const AppHint(
                  'Visibles seulement dans ce projet. Ils rejoindront la '
                  'rubrique Travaux au passage en acquis (le planning pourra '
                  'être recalé sur la date de l’acte).',
                ),
              ProjectList(projects: projects, showBuilding: false),
            ],
          ),
        ),
      ],
    );
  }
}
