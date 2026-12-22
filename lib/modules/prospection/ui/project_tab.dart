import 'package:flutter/material.dart' hide Simulation;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/platform/file_io.dart';
import '../../../core/ui/ui.dart';
import '../../acquisition/acquisition_providers.dart';
import '../../acquisition/ui/acquisition_actions.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../../patrimoine/ui/building_style.dart';
import '../../travaux/travaux_providers.dart';
import '../models/opportunity.dart';
import '../models/simulation.dart';
import '../project_service.dart';
import '../prospection_providers.dart';
import 'project_actions.dart';
import 'prospection_actions.dart';

/// Onglet « Projet » : l'avancement de la piste et tout ce qui sert à
/// décider (chiffres, travaux envisagés, simulations, visites, annonce).
/// Reste visible une fois l'immeuble acquis, comme historique.
class ProjectOverviewTab extends ConsumerWidget {
  const ProjectOverviewTab({super.key, required this.building});
  final Building building;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = ref.watch(opportunityOfBuildingProvider(building.id));
    if (o == null) {
      return const AppLoading();
    }
    final sims = ref.watch(simulationsOfBuildingProvider(building.id));
    return PageContent(
      top: AppSpace.xl,
      spacing: context.sectionGap,
      children: [
        _StageCard(opportunity: o, building: building),
        _FiguresCard(opportunity: o, building: building),
        SideBySide(
          leftFlex: 3,
          rightFlex: 2,
          left: [
            _SimulationsCard(
              opportunity: o,
              building: building,
              simulations: sims,
            ),
            if (building.isProject) _WorksCard(building: building),
          ],
          right: [
            _VisitsCard(opportunity: o),
            _InfoCard(opportunity: o),
          ],
        ),
      ],
    );
  }
}

/// Étape de la piste, prochain jalon d'achat, passage à l'étape suivante.
class _StageCard extends ConsumerWidget {
  const _StageCard({required this.opportunity, required this.building});
  final Opportunity opportunity;
  final Building building;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = opportunity;
    final b = building;
    final steps = OpportunityStatus.pipeline;
    final current = steps.indexOf(o.status);
    final next = current >= 0 && current < steps.length - 1
        ? steps[current + 1]
        : null;
    final a = ref.watch(acquisitionOfBuildingProvider(b.id));
    final milestone = a?.nextStep;
    final milestoneDate = milestone == null
        ? null
        : a!.expectedDate(milestone.kind);
    final abandoned = o.status == OpportunityStatus.abandonne;
    final late =
        milestoneDate != null &&
        milestoneDate.isBefore(DateUtils.dateOnly(DateTime.now()));
    // Une seule action pleine : l'étape logique suivante.
    final canAcquire = o.status.index >= OpportunityStatus.offre.index;
    return AppSection(
      title: 'Avancement',
      trailing: abandoned
          ? StatusText(o.status.label, tone: opportunityTone(o.status))
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: AppSpace.xs),
          AppSteps([
            for (final s in steps) s.label,
          ], current: current < 0 ? 0 : current),
          if (b.isProject && !abandoned && milestone != null && a != null) ...[
            const SizedBox(height: AppSpace.m),
            AppListRow(
              first: true,
              icon: AppIcons.date,
              title: 'Prochain jalon : ${milestone.kind.label}',
              subtitle: milestoneDate == null
                  ? '${a.doneCount} / ${a.steps.length} jalons franchis'
                  : '${Dates.day(milestoneDate)} '
                        '(${relativeDays(milestoneDate)})',
              subtitleTone: late ? AppTone.bad : AppTone.neutral,
              trailing: const Icon(AppIcons.chevron),
              onTap: () => context.go(buildingPath(b, tab: 'achat')),
            ),
          ],
          const SizedBox(height: AppSpace.l),
          Wrap(
            spacing: AppSpace.s,
            runSpacing: AppSpace.s,
            children: [
              if (!b.isProject)
                OutlinedButton.icon(
                  onPressed: () => context.go(buildingPath(b)),
                  icon: const Icon(AppIcons.building),
                  label: const Text('Voir au patrimoine'),
                )
              else if (abandoned)
                OutlinedButton.icon(
                  onPressed: () => moveOpportunity(
                    context,
                    ref,
                    o,
                    OpportunityStatus.repere,
                  ),
                  icon: const Icon(AppIcons.undo),
                  label: const Text('Reprendre le projet'),
                )
              else ...[
                if (next != null && next != OpportunityStatus.acquis)
                  FilledButton(
                    onPressed: () => moveOpportunity(context, ref, o, next),
                    child: Text('Passer à « ${next.label} »'),
                  ),
                if (canAcquire)
                  next == OpportunityStatus.acquis
                      ? FilledButton(
                          onPressed: () => acquireProject(context, ref, b),
                          child: const Text('Passer en acquis'),
                        )
                      : OutlinedButton(
                          onPressed: () => acquireProject(context, ref, b),
                          child: const Text('Passer en acquis'),
                        ),
                if (o.status.index <= OpportunityStatus.offre.index)
                  OutlinedButton.icon(
                    onPressed: () =>
                        context.go('/prospection/projets/${b.id}/offre'),
                    icon: const Icon(AppIcons.quote),
                    label: Text(
                      o.offer == null
                          ? 'Rédiger l’offre d’achat'
                          : 'Offre d’achat (${moneyShort(o.offer!.priceCents)})',
                    ),
                  ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _FiguresCard extends ConsumerWidget {
  const _FiguresCard({required this.opportunity, required this.building});
  final Opportunity opportunity;
  final Building building;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = opportunity;
    final lots = ref.watch(lotsOfBuildingProvider(building.id));
    final rent = o.currentRentCents;
    final price = o.offerPriceCents ?? o.askingPriceCents;
    final yieldNow = rent == null || price == null || price == 0
        ? null
        : rent * 12 / price;
    final lotSurface = lots.fold<double>(0, (s, l) => s + (l.surface ?? 0));
    final surface = o.surface ?? (lotSurface == 0 ? null : lotSurface);
    return MetricsLine([
      Metric(
        'Prix affiché',
        o.askingPriceCents == null ? '—' : moneyShort(o.askingPriceCents!),
        caption: o.pricePerSqmCents == null
            ? null
            : '${moneyShort(o.pricePerSqmCents!)}/m²',
      ),
      Metric(
        'Mon offre',
        o.offerPriceCents == null ? '—' : moneyShort(o.offerPriceCents!),
        caption: o.offerPriceCents == null || o.askingPriceCents == null
            ? null
            : 'Négo ${Pct.ratio(1 - o.offerPriceCents! / o.askingPriceCents!)}',
      ),
      Metric(
        'Surface',
        surface == null ? '—' : '${surface.round()} m²',
        caption: '${lots.length} lot${lots.length > 1 ? 's' : ''}',
      ),
      Metric(
        'Rendement brut actuel',
        Pct.ratio(yieldNow),
        caption: rent == null ? 'Loyers inconnus' : '${moneyShort(rent)}/mois',
      ),
    ]);
  }
}

/// Travaux envisagés : chantiers, budget, devis. Ils restent dans le
/// projet et rejoignent la rubrique Travaux à l'achat.
class _WorksCard extends ConsumerWidget {
  const _WorksCard({required this.building});
  final Building building;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final w = ref.watch(buildingWorksSummaryProvider(building.id));
    return AppSection(
      title: 'Travaux envisagés',
      action: TextButton.icon(
        onPressed: () => context.go(buildingPath(building, tab: 'travaux')),
        icon: Icon(w.count == 0 ? AppIcons.add : AppIcons.forward),
        label: Text(w.count == 0 ? 'Planifier' : 'Ouvrir'),
      ),
      child: w.count == 0
          ? const AppHint(
              'Découpez les travaux en chantiers, chiffrez-les, '
              'planifiez-les et ajoutez les devis reçus. Ils restent dans '
              'le projet et rejoignent la rubrique Travaux à l’achat.',
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InfoRow(
                  'Chantiers',
                  '${w.count} chantier${w.count > 1 ? 's' : ''}',
                ),
                InfoRow('Budget envisagé', Money.format(w.plannedCents)),
                if (w.committedCents > 0)
                  InfoRow('Devis acceptés', Money.format(w.committedCents)),
                if (w.pendingQuotesCents > 0)
                  InfoRow(
                    'Devis en attente',
                    Money.format(w.pendingQuotesCents),
                  ),
              ],
            ),
    );
  }
}

class _SimulationsCard extends ConsumerWidget {
  const _SimulationsCard({
    required this.opportunity,
    required this.building,
    required this.simulations,
  });
  final Opportunity opportunity;
  final Building building;
  final List<Simulation> simulations;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AppSection(
    title: 'Simulations de rentabilité',
    action: TextButton.icon(
      onPressed: () => openNewSimulation(
        context,
        ref,
        opportunity: opportunity,
        building: building,
      ),
      icon: const Icon(AppIcons.add),
      label: const Text('Simuler'),
    ),
    child: simulations.isEmpty
        ? const AppHint(
            'Simulez prix, travaux, emprunt et loyers pour obtenir '
            'rendement, cash-flow et TRI. Le budget des travaux '
            'envisagés est repris automatiquement.',
          )
        : Column(
            children: [
              for (final (i, s) in simulations.indexed)
                SimulationRow(simulation: s, first: i == 0),
            ],
          ),
  );
}

class _VisitsCard extends ConsumerWidget {
  const _VisitsCard({required this.opportunity});
  final Opportunity opportunity;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = opportunity;
    final visits = [...o.visits]..sort((a, b) => b.date.compareTo(a.date));
    return AppSection(
      title: 'Visites',
      action: TextButton.icon(
        onPressed: () => _edit(context, ref, null),
        icon: const Icon(AppIcons.add),
        label: const Text('Ajouter'),
      ),
      child: visits.isEmpty
          ? const AppHint('Aucune visite notée.')
          : Column(
              children: [
                for (final (i, v) in visits.indexed)
                  AppListRow(
                    first: i == 0,
                    title: Dates.long(v.date),
                    subtitle: v.notes,
                    onTap: () => _edit(context, ref, v),
                  ),
              ],
            ),
    );
  }

  /// Ajoute ([visit] null) ou modifie une visite ; vide = suppression.
  Future<void> _edit(BuildContext context, WidgetRef ref, Visit? visit) async {
    var date = visit?.date ?? DateTime.now();
    final notes = TextEditingController(text: visit?.notes ?? '');
    final result = await showDialog<String>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, setState) => AlertDialog(
          title: Text(visit == null ? 'Nouvelle visite' : 'Visite'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DateField(
                  label: 'Date',
                  value: date,
                  onChanged: (d) => setState(() => date = d ?? date),
                ),
                AppTextField(
                  controller: notes,
                  label: 'Impressions, points à vérifier',
                  maxLines: 5,
                ),
              ],
            ),
          ),
          actions: [
            if (visit != null)
              TextButton(
                onPressed: () => Navigator.pop(dialog, 'delete'),
                child: const Text('Supprimer'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, 'save'),
              child: const Text('Enregistrer'),
            ),
          ],
        ),
      ),
    );
    final text = notes.text.trim();
    notes.dispose();
    if (result == null) return;
    final o = opportunity;
    final others = o.visits.where((v) => !identical(v, visit));
    final updated = o.copyWith(
      visits: [
        ...others,
        if (result == 'save') Visit(date: date, notes: text),
      ],
    );
    await ref.read(opportunityRepositoryProvider).save(updated);
    // Première visite : la piste passe automatiquement à « Visité ».
    if (o.status == OpportunityStatus.repere && result == 'save') {
      await ref
          .read(projectStoreProvider)
          .setStatus(updated, OpportunityStatus.visite);
    }
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.opportunity});
  final Opportunity opportunity;

  @override
  Widget build(BuildContext context) {
    final o = opportunity;
    return AppSection(
      title: 'Annonce et contact',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InfoRow(
            'Adresse',
            [o.address, o.location].where((s) => s.isNotEmpty).join(', '),
          ),
          InfoRow('DPE', o.dpe),
          InfoRow(
            'Contact',
            [
              o.contactName,
              o.contactPhone,
            ].where((s) => s.isNotEmpty).join(' · '),
          ),
          if (o.rating > 0) InfoRow('Appréciation', '${o.rating} sur 5'),
          InfoRow('Ajoutée le', Dates.long(o.createdAt)),
          InfoRow('Notes', o.notes),
          if (o.contactId != null || o.url.isNotEmpty) ...[
            const SizedBox(height: AppSpace.s),
            Wrap(
              spacing: AppSpace.s,
              runSpacing: AppSpace.s,
              children: [
                if (o.contactId != null)
                  OutlinedButton.icon(
                    onPressed: () => context.go('/annuaire/${o.contactId}'),
                    icon: const Icon(AppIcons.contacts),
                    label: const Text('Fiche du contact'),
                  ),
                if (o.url.isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: () => FileIO.openUrl(o.url),
                    icon: const Icon(AppIcons.external),
                    label: const Text("Ouvrir l'annonce"),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
