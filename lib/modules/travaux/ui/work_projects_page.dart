import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../models/work_project.dart';
import '../travaux_providers.dart';

AppTone projectTone(WorkProjectStatus s) => switch (s) {
  WorkProjectStatus.enCours => AppTone.warn,
  WorkProjectStatus.termine => AppTone.ok,
  _ => AppTone.neutral,
};

/// Chantiers du périmètre : en cours d'abord, puis terminés.
class WorkProjectsPage extends ConsumerWidget {
  const WorkProjectsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final projects = ref.watch(scopedWorkProjectsProvider);
    void add() => context.go('/travaux/nouveau');
    return PageScaffold(
      title: 'Travaux',
      primary: PrimaryAction(label: 'Nouveau chantier', onPressed: add),
      children: [
        AsyncView(
          value: projects,
          builder: (list) => list.isEmpty
              ? EmptyState(
                  icon: AppIcons.works,
                  title: 'Aucun chantier',
                  message:
                      'Créez un chantier pour planifier les travaux, comparer '
                      'les devis et suivre le budget prévu, engagé et payé.',
                  action: OutlinedButton(
                    onPressed: add,
                    child: const Text('Nouveau chantier'),
                  ),
                )
              : ProjectList(projects: list),
        ),
      ],
    );
  }
}

/// Liste de chantiers (page Travaux et onglet de la fiche immeuble) : en
/// cours, puis terminés.
class ProjectList extends StatelessWidget {
  const ProjectList({
    super.key,
    required this.projects,
    this.showBuilding = true,
  });
  final List<WorkProject> projects;
  final bool showBuilding;

  @override
  Widget build(BuildContext context) {
    bool isDone(WorkProject p) => p.status == WorkProjectStatus.termine;
    Widget rows(Iterable<WorkProject> list) => Column(
      children: [
        for (final (i, p) in list.indexed)
          ProjectRow(project: p, first: i == 0, showBuilding: showBuilding),
      ],
    );
    final open = projects.where((p) => !isDone(p));
    final done = projects.where(isDone);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (open.isNotEmpty) rows(open),
        if (done.isNotEmpty) ...[const SectionTitle('Terminés'), rows(done)],
      ],
    );
  }
}

/// Un chantier : nom, étape, budget engagé et avancement.
class ProjectRow extends ConsumerWidget {
  const ProjectRow({
    super.key,
    required this.project,
    this.first = false,
    this.showBuilding = true,
  });
  final WorkProject project;
  final bool first;
  final bool showBuilding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = project;
    final budget = ref.watch(projectBudgetProvider(p.id));
    final progress = ref.watch(projectProgressProvider(p.id));
    final buildings = ref.watch(buildingsProvider).value ?? const <Building>[];
    final b = buildings.where((b) => b.id == p.buildingId).firstOrNull;
    final over = budget.plannedCents > 0 && budget.overrunCents > 0;
    final details = [
      if (showBuilding && b != null) b.name,
      if (p.startDate != null || p.endDate != null)
        [
          if (p.startDate != null) 'du ${Dates.day(p.startDate!)}',
          if (p.endDate != null) 'au ${Dates.day(p.endDate!)}',
        ].join(' '),
    ].join(' · ');
    final name = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(p.name, style: context.text.titleSmall),
        if (details.isNotEmpty) Text(details, style: context.text.bodySmall),
      ],
    );
    final status = StatusText(p.status.label, tone: projectTone(p.status));
    final money = _Gauge(
      label: 'Budget',
      value: budget.plannedCents == 0
          ? null
          : budget.committedCents / budget.plannedCents,
      text: budget.plannedCents == 0
          ? '${moneyShort(budget.committedCents)} engagés'
          : '${moneyShort(budget.committedCents)} / '
                '${moneyShort(budget.plannedCents)}',
      tone: over ? AppTone.bad : AppTone.neutral,
    );
    final advance = _Gauge(
      label: 'Avancement',
      value: progress,
      text: progress == null ? 'Aucune tâche' : '${(progress * 100).round()} %',
    );
    return AppRow(
      topLine: first,
      onTap: () => context.go('/travaux/${p.id}'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.s,
        vertical: AppSpace.m,
      ),
      child: LayoutBuilder(
        builder: (context, box) => box.maxWidth >= AppSize.narrowContent
            ? Row(
                children: [
                  Expanded(flex: 4, child: name),
                  const SizedBox(width: AppSpace.l),
                  Expanded(flex: 2, child: status),
                  const SizedBox(width: AppSpace.l),
                  Expanded(flex: 3, child: money),
                  const SizedBox(width: AppSpace.xl),
                  Expanded(flex: 3, child: advance),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  name,
                  status,
                  const SizedBox(height: AppSpace.s),
                  Row(
                    children: [
                      Expanded(child: money),
                      const SizedBox(width: AppSpace.l),
                      Expanded(child: advance),
                    ],
                  ),
                ],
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
    this.tone = AppTone.neutral,
  });
  final String label;
  final double? value;
  final String text;
  final AppTone tone;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        '$label · $text',
        style: context.text.bodySmall?.copyWith(fontFeatures: AppTheme.tabular),
      ),
      const SizedBox(height: AppSpace.xs),
      AppProgress(value ?? 0, tone: tone),
    ],
  );
}
