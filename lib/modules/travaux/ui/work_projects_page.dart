import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../models/work_project.dart';
import '../travaux_providers.dart';

/// Couleur d'une étape de chantier.
Color projectColor(WorkProjectStatus s) => switch (s) {
  WorkProjectStatus.preparation => AppTokens.neutral,
  WorkProjectStatus.consultation => AppTokens.prospection,
  WorkProjectStatus.enCours => AppTokens.travaux,
  WorkProjectStatus.termine => AppTokens.location,
};

/// Chantiers du périmètre : en cours d'abord, puis terminés.
class WorkProjectsPage extends ConsumerWidget {
  const WorkProjectsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final projects = ref.watch(scopedWorkProjectsProvider);
    return PageScaffold(
      title: 'Travaux',
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.go('/travaux/nouveau'),
        icon: const Icon(Icons.add),
        label: const Text('Nouveau chantier'),
      ),
      body: AsyncView(
        value: projects,
        builder: (list) {
          if (list.isEmpty) {
            return EmptyState(
              icon: Icons.construction_outlined,
              title: 'Aucun chantier',
              message:
                  'Créez un chantier pour planifier les travaux, comparer les '
                  'devis et suivre le budget prévu, engagé et payé.',
              action: FilledButton.icon(
                onPressed: () => context.go('/travaux/nouveau'),
                icon: const Icon(Icons.add),
                label: const Text('Nouveau chantier'),
              ),
            );
          }
          final open = list
              .where((p) => p.status != WorkProjectStatus.termine)
              .toList();
          final done = list
              .where((p) => p.status == WorkProjectStatus.termine)
              .toList();
          return ProjectList(open: open, done: done);
        },
      ),
    );
  }
}

/// Liste de chantiers (page Travaux et onglet de la fiche immeuble).
class ProjectList extends StatelessWidget {
  const ProjectList({
    super.key,
    required this.open,
    required this.done,
    this.header,
    this.showBuilding = true,
  });
  final List<WorkProject> open;
  final List<WorkProject> done;
  final Widget? header;
  final bool showBuilding;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
    children: [
      ?header,
      for (final p in open) ProjectCard(project: p, showBuilding: showBuilding),
      if (done.isNotEmpty) const SectionTitle('Terminés'),
      for (final p in done) ProjectCard(project: p, showBuilding: showBuilding),
    ],
  );
}

class ProjectCard extends ConsumerWidget {
  const ProjectCard({
    super.key,
    required this.project,
    this.showBuilding = true,
  });
  final WorkProject project;
  final bool showBuilding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = project;
    final theme = Theme.of(context);
    final budget = ref.watch(projectBudgetProvider(p.id));
    final progress = ref.watch(projectProgressProvider(p.id));
    final buildings = ref.watch(buildingsProvider).value ?? const <Building>[];
    final b = buildings.where((b) => b.id == p.buildingId).firstOrNull;
    final over = budget.plannedCents > 0 && budget.overrunCents > 0;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTokens.radius),
        onTap: () => context.go('/travaux/${p.id}'),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(p.name, style: theme.textTheme.titleMedium),
                  ),
                  StatusChip(p.status.label, color: projectColor(p.status)),
                ],
              ),
              if (showBuilding && b != null)
                Text(
                  b.name,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _Gauge(
                      label: 'Budget',
                      value: budget.plannedCents == 0
                          ? null
                          : budget.committedCents / budget.plannedCents,
                      text: budget.plannedCents == 0
                          ? '${moneyShort(budget.committedCents)} engagés'
                          : '${moneyShort(budget.committedCents)} / '
                                '${moneyShort(budget.plannedCents)}',
                      color: over ? theme.colorScheme.error : AppTokens.travaux,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: _Gauge(
                      label: 'Avancement',
                      value: progress,
                      text: progress == null
                          ? 'Aucune tâche'
                          : '${(progress * 100).round()} %',
                      color: AppTokens.location,
                    ),
                  ),
                ],
              ),
              if (p.startDate != null || p.endDate != null) ...[
                const SizedBox(height: 8),
                Text(
                  [
                    if (p.startDate != null) 'du ${Dates.day(p.startDate!)}',
                    if (p.endDate != null) 'au ${Dates.day(p.endDate!)}',
                  ].join(' '),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Gauge extends StatelessWidget {
  const _Gauge({
    required this.label,
    required this.value,
    required this.text,
    required this.color,
  });
  final String label;
  final double? value;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$label · $text',
          style: theme.textTheme.labelMedium,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 4),
        LinearProgressIndicator(
          value: value?.clamp(0, 1) ?? 0,
          minHeight: 6,
          color: color,
          borderRadius: BorderRadius.circular(3),
        ),
      ],
    );
  }
}
