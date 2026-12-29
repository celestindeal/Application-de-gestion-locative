import 'package:flutter/material.dart' hide Simulation;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/platform/file_io.dart';
import '../../../core/ui/ui.dart';
import '../../../domain/finance/analysis.dart';
import '../../acquisition/acquisition_providers.dart';
import '../../acquisition/ui/acquisition_actions.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../../patrimoine/ui/building_style.dart';
import '../../travaux/travaux_providers.dart';
import '../../travaux/ui/estimate_tab.dart';
import '../models/opportunity.dart';
import '../models/simulation.dart';
import '../project_service.dart';
import '../prospection_providers.dart';
import 'notes_view.dart';
import 'project_actions.dart';
import 'project_analysis.dart';
import 'prospection_actions.dart';

/// Onglet « Projet », ouvert quand on clique sur une piste : l'avancement, puis
/// les notes et l'étude côte à côte (chiffres, rentabilité, travaux, annonce).
/// Sur un téléphone, les notes viennent d'abord.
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
        SideBySide(
          left: [NotesView(building: building)],
          right: [
            _FiguresCard(opportunity: o, building: building),
            _StudyCard(opportunity: o, building: building, simulations: sims),
            if (building.isProject) _WorksCard(building: building),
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
      trailing: o.isShelved ? opportunityStatusText(o) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: AppSpace.xs),
          AppSteps([
            for (final s in steps) s.label,
          ], current: current < 0 ? 0 : current),
          if (o.isOnHold) ...[
            const SizedBox(height: AppSpace.m),
            AppListRow(
              first: true,
              icon: AppIcons.hold,
              title: o.onHoldReason.isEmpty
                  ? 'Projet en attente'
                  : o.onHoldReason,
              subtitle: 'En attente depuis le ${Dates.day(o.onHoldSince!)}',
              trailing: const Icon(AppIcons.edit),
              onTap: () => holdOpportunity(context, ref, o),
            ),
          ],
          if (b.isProject &&
              !o.isShelved &&
              milestone != null &&
              a != null) ...[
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
              else if (o.isOnHold)
                OutlinedButton.icon(
                  onPressed: () => resumeOpportunity(context, ref, o),
                  icon: const Icon(AppIcons.undo),
                  label: const Text('Reprendre le projet'),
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
                TextButton.icon(
                  onPressed: () => holdOpportunity(context, ref, o),
                  icon: const Icon(AppIcons.hold),
                  label: const Text('Mettre en attente'),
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
        onPressed: () => w.count == 0
            ? startEstimate(context, ref, building)
            : context.go(buildingPath(building, tab: 'travaux')),
        icon: Icon(w.count == 0 ? AppIcons.add : AppIcons.forward),
        label: Text(w.count == 0 ? 'Chiffrer' : 'Ouvrir'),
      ),
      child: w.count == 0
          ? const AppHint(
              'Chiffrez les travaux poste par poste, avec des prix courants '
              'pour démarrer, puis ajoutez les devis reçus. Ils restent dans '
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

/// L'étude : les scénarios, et jusqu'où monter d'après celui retenu.
class _StudyCard extends ConsumerWidget {
  const _StudyCard({
    required this.opportunity,
    required this.building,
    required this.simulations,
  });
  final Opportunity opportunity;
  final Building building;
  final List<Simulation> simulations;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final max = simulations.isEmpty ? null : maxPrice(simulations.first.inputs);
    return AppSection(
      title: 'Étude de rentabilité',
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
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (StaleWorksNotice.applies(ref, simulations.first)) ...[
                  StaleWorksNotice(simulation: simulations.first),
                  const SizedBox(height: AppSpace.s),
                ],
                ScenarioList(
                  simulations: simulations,
                  opportunity: opportunity,
                ),
                AppListRow(
                  title: switch (max?.cents) {
                    final max? => 'Prix à ne pas dépasser : ${moneyShort(max)}',
                    null => 'Étude complète',
                  },
                  subtitle:
                      '${max!.byLoan ? 'Bloqué par le prêt maximum' : 'Cash-flow à l’équilibre après impôt'}. Comparer les '
                      'scénarios, tester les hypothèses',
                  trailing: const Icon(AppIcons.chevron),
                  onTap: () =>
                      context.go(buildingPath(building, tab: 'rentabilité')),
                ),
              ],
            ),
    );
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
          InfoRow('Description', o.notes),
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
