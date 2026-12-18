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
      return const Center(child: CircularProgressIndicator());
    }
    final sims = ref.watch(simulationsOfBuildingProvider(building.id));
    final wide = MediaQuery.sizeOf(context).width >= 1200;

    final main = [
      _StageCard(opportunity: o, building: building),
      _FiguresCard(opportunity: o, building: building),
      if (building.isProject) _WorksCard(building: building),
      _SimulationsCard(opportunity: o, building: building, simulations: sims),
    ];
    final side = [_VisitsCard(opportunity: o), _InfoCard(opportunity: o)];
    return wide
        ? SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: Column(children: main)),
                const SizedBox(width: 12),
                Expanded(flex: 2, child: Column(children: side)),
              ],
            ),
          )
        : ListView(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 96),
            children: [...main, ...side],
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
    final theme = Theme.of(context);
    final abandoned = o.status == OpportunityStatus.abandonne;
    return SectionCard(
      title: 'Avancement',
      trailing: StatusChip(o.status.label, color: opportunityColor(o.status)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LifecycleStepper(
            current: current < 0 ? 0 : current,
            steps: [
              for (final s in steps)
                LifecycleStep(s.label, Icons.circle, opportunityColor(s)),
            ],
          ),
          if (b.isProject && !abandoned && milestone != null && a != null) ...[
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(
                Icons.handshake_outlined,
                color: AppTokens.acquisition,
              ),
              title: Text('Prochain jalon : ${milestone.kind.label}'),
              subtitle: milestoneDate == null
                  ? Text('${a.doneCount} / ${a.steps.length} jalons franchis')
                  : Text(
                      '${Dates.day(milestoneDate)} (${relativeDays(milestoneDate)})',
                      style:
                          milestoneDate.isBefore(
                            DateUtils.dateOnly(DateTime.now()),
                          )
                          ? TextStyle(color: theme.colorScheme.error)
                          : null,
                    ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.go(buildingPath(b, tab: 'achat')),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!b.isProject)
                FilledButton.icon(
                  onPressed: () => context.go(buildingPath(b)),
                  icon: const Icon(Icons.domain),
                  label: const Text('Voir au patrimoine'),
                )
              else if (abandoned)
                FilledButton.tonalIcon(
                  onPressed: () => moveOpportunity(
                    context,
                    ref,
                    o,
                    OpportunityStatus.repere,
                  ),
                  icon: const Icon(Icons.restart_alt),
                  label: const Text('Reprendre le projet'),
                )
              else ...[
                if (o.status.index <= OpportunityStatus.offre.index)
                  FilledButton.icon(
                    onPressed: () =>
                        context.go('/prospection/projets/${b.id}/offre'),
                    icon: const Icon(Icons.request_quote_outlined),
                    label: Text(
                      o.offer == null
                          ? 'Rédiger l’offre d’achat'
                          : 'Offre d’achat (${moneyShort(o.offer!.priceCents)})',
                    ),
                  ),
                if (next != null && next != OpportunityStatus.acquis)
                  FilledButton.tonalIcon(
                    onPressed: () => moveOpportunity(context, ref, o, next),
                    icon: const Icon(Icons.arrow_forward),
                    label: Text('Passer à « ${next.label} »'),
                  ),
                if (o.status.index >= OpportunityStatus.offre.index)
                  FilledButton.icon(
                    onPressed: () => acquireProject(context, ref, b),
                    icon: const Icon(Icons.domain_add_outlined),
                    label: const Text('Passer en acquis'),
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
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: StatGrid(
        children: [
          StatCard(
            label: 'Prix affiché',
            value: o.askingPriceCents == null
                ? '—'
                : moneyShort(o.askingPriceCents!),
            icon: Icons.sell_outlined,
            caption: o.pricePerSqmCents == null
                ? null
                : '${moneyShort(o.pricePerSqmCents!)}/m²',
          ),
          StatCard(
            label: 'Mon offre',
            value: o.offerPriceCents == null
                ? '—'
                : moneyShort(o.offerPriceCents!),
            icon: Icons.gavel_outlined,
            color: AppTokens.acquisition,
            caption: o.offerPriceCents == null || o.askingPriceCents == null
                ? null
                : 'Négo ${Pct.ratio(1 - o.offerPriceCents! / o.askingPriceCents!)}',
          ),
          StatCard(
            label: 'Surface',
            value: surface == null ? '—' : '${surface.round()} m²',
            icon: Icons.square_foot,
            caption: '${lots.length} lot${lots.length > 1 ? 's' : ''}',
          ),
          StatCard(
            label: 'Rendement brut actuel',
            value: Pct.ratio(yieldNow),
            icon: Icons.percent,
            color: AppTokens.location,
            caption: rent == null
                ? 'Loyers inconnus'
                : '${moneyShort(rent)}/mois',
          ),
        ],
      ),
    );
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
    final open = TextButton.icon(
      onPressed: () => context.go(buildingPath(building, tab: 'travaux')),
      icon: Icon(w.count == 0 ? Icons.add : Icons.chevron_right),
      label: Text(w.count == 0 ? 'Planifier' : 'Ouvrir'),
    );
    return SectionCard(
      title: 'Travaux envisagés',
      trailing: open,
      padding: const EdgeInsets.only(bottom: 8),
      child: w.count == 0
          ? const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'Découpez les travaux en chantiers, chiffrez-les, '
                'planifiez-les et ajoutez les devis reçus. Ils restent dans '
                'le projet et rejoignent la rubrique Travaux à l’achat.',
              ),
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
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return SectionCard(
      title: 'Simulations de rentabilité',
      trailing: TextButton.icon(
        onPressed: () => openNewSimulation(
          context,
          ref,
          opportunity: opportunity,
          building: building,
        ),
        icon: const Icon(Icons.add),
        label: const Text('Simuler'),
      ),
      padding: const EdgeInsets.only(bottom: 8),
      child: simulations.isEmpty
          ? const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'Simulez prix, travaux, emprunt et loyers pour obtenir '
                'rendement, cash-flow et TRI. Le budget des travaux '
                'envisagés est repris automatiquement.',
              ),
            )
          : Column(
              children: [
                for (final s in simulations)
                  Builder(
                    builder: (context) {
                      final r = s.result;
                      final cf = r.monthlyCashflowAfterTax;
                      return ListTile(
                        leading: const Icon(Icons.calculate_outlined),
                        title: Text(s.name),
                        subtitle: Text(
                          '${moneyShort(s.inputs.totalCostCents)} tout compris · '
                          'brut ${Pct.ratio(r.grossYield)} · '
                          'net ${Pct.ratio(r.netYield)} · '
                          'TRI ${Pct.ratio(r.irr)}',
                        ),
                        trailing: Text(
                          '${Money.format(cf)}/mois',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: cf >= 0
                                ? AppTokens.location
                                : theme.colorScheme.error,
                          ),
                        ),
                        onTap: () =>
                            context.go('/prospection/simulations/${s.id}'),
                      );
                    },
                  ),
              ],
            ),
    );
  }
}

class _VisitsCard extends ConsumerWidget {
  const _VisitsCard({required this.opportunity});
  final Opportunity opportunity;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = opportunity;
    final visits = [...o.visits]..sort((a, b) => b.date.compareTo(a.date));
    return SectionCard(
      title: 'Visites',
      trailing: TextButton.icon(
        onPressed: () => _edit(context, ref, null),
        icon: const Icon(Icons.add),
        label: const Text('Ajouter'),
      ),
      padding: const EdgeInsets.only(bottom: 8),
      child: visits.isEmpty
          ? const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('Aucune visite notée.'),
            )
          : Column(
              children: [
                for (final v in visits)
                  ListTile(
                    leading: const Icon(Icons.event_available_outlined),
                    title: Text(Dates.long(v.date)),
                    subtitle: v.notes.isEmpty ? null : Text(v.notes),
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
    return SectionCard(
      title: 'Annonce et contact',
      padding: const EdgeInsets.only(bottom: 8),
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
          if (o.contactId != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => context.go('/annuaire/${o.contactId}'),
                  icon: const Icon(Icons.contacts_outlined),
                  label: const Text('Fiche du contact dans l’annuaire'),
                ),
              ),
            ),
          if (o.rating > 0)
            InfoRow('Appréciation', '${'★' * o.rating}${'☆' * (5 - o.rating)}'),
          InfoRow('Ajoutée le', Dates.long(o.createdAt)),
          if (o.url.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => FileIO.openUrl(o.url),
                  icon: const Icon(Icons.open_in_new),
                  label: const Text("Ouvrir l'annonce"),
                ),
              ),
            ),
          if (o.notes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(o.notes),
            ),
        ],
      ),
    );
  }
}
