import 'package:flutter/material.dart' hide Simulation;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/platform/file_io.dart';
import '../../../core/ui/ui.dart';
import '../models/opportunity.dart';
import '../models/simulation.dart';
import '../prospection_providers.dart';
import 'prospection_actions.dart';

/// Fiche d'une piste : étape, chiffres, visites, simulations, achat.
class OpportunityDetailPage extends ConsumerWidget {
  const OpportunityDetailPage({super.key, required this.opportunityId});
  final String opportunityId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = ref.watch(opportunityProvider(opportunityId));
    if (o == null) {
      final loading = ref.watch(opportunitiesProvider).isLoading;
      return PageScaffold(
        title: 'Piste',
        breadcrumbs: const [('Prospection', '/prospection')],
        body: loading
            ? const Center(child: CircularProgressIndicator())
            : const EmptyState(
                icon: Icons.search_off,
                title: 'Piste introuvable',
                message: 'Elle a peut-être été supprimée.',
              ),
      );
    }
    final sims = ref.watch(simulationsOfOpportunityProvider(o.id));
    final wide = MediaQuery.sizeOf(context).width >= 1200;

    final main = [
      _StageCard(opportunity: o),
      _FiguresCard(opportunity: o),
      _SimulationsCard(opportunity: o, simulations: sims),
    ];
    final side = [_VisitsCard(opportunity: o), _InfoCard(opportunity: o)];

    return PageScaffold(
      title: o.title,
      breadcrumbs: const [('Prospection', '/prospection')],
      actions: [
        IconButton(
          tooltip: 'Modifier',
          onPressed: () => context.go('/prospection/pistes/${o.id}/modifier'),
          icon: const Icon(Icons.edit_outlined),
        ),
        PopupMenuButton<String>(
          onSelected: (v) => switch (v) {
            'abandon' => _setStatus(ref, o, OpportunityStatus.abandonne),
            'reprendre' => _setStatus(ref, o, OpportunityStatus.repere),
            'supprimer' => _delete(context, ref, o),
            _ => null,
          },
          itemBuilder: (_) => [
            if (o.status != OpportunityStatus.abandonne)
              const PopupMenuItem(value: 'abandon', child: Text('Abandonner'))
            else
              const PopupMenuItem(
                value: 'reprendre',
                child: Text('Reprendre la piste'),
              ),
            const PopupMenuItem(value: 'supprimer', child: Text('Supprimer')),
          ],
        ),
      ],
      body: wide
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
            ),
    );
  }

  Future<void> _setStatus(WidgetRef ref, Opportunity o, OpportunityStatus s) =>
      ref.read(opportunityRepositoryProvider).save(o.copyWith(status: s));

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    Opportunity o,
  ) async {
    final ok = await confirmDialog(
      context,
      title: 'Supprimer la piste ?',
      message:
          'La piste et ses visites seront supprimées. '
          'Les simulations sont conservées.',
      confirmLabel: 'Supprimer',
      destructive: true,
    );
    if (!ok) return;
    await ref.read(opportunityRepositoryProvider).delete(o.id);
    if (context.mounted) context.go('/prospection');
  }
}

/// Étape de la piste, et bouton pour passer à la suivante.
class _StageCard extends ConsumerWidget {
  const _StageCard({required this.opportunity});
  final Opportunity opportunity;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = opportunity;
    final steps = OpportunityStatus.pipeline;
    final current = steps.indexOf(o.status);
    final next = current >= 0 && current < steps.length - 1
        ? steps[current + 1]
        : null;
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
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (o.buildingId != null)
                FilledButton.icon(
                  onPressed: () => context.go('/patrimoine/${o.buildingId}'),
                  icon: const Icon(Icons.domain),
                  label: const Text("Voir l'immeuble"),
                )
              else if (o.status != OpportunityStatus.abandonne) ...[
                if (next != null && next != OpportunityStatus.acquis)
                  FilledButton.tonalIcon(
                    onPressed: () => ref
                        .read(opportunityRepositoryProvider)
                        .save(o.copyWith(status: next)),
                    icon: const Icon(Icons.arrow_forward),
                    label: Text('Passer à « ${next.label} »'),
                  ),
                if (o.status.index >= OpportunityStatus.offre.index)
                  FilledButton.icon(
                    onPressed: () => convertToBuilding(context, ref, o),
                    icon: const Icon(Icons.handshake_outlined),
                    label: const Text("On l'achète"),
                  ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _FiguresCard extends StatelessWidget {
  const _FiguresCard({required this.opportunity});
  final Opportunity opportunity;

  @override
  Widget build(BuildContext context) {
    final o = opportunity;
    final rent = o.currentRentCents;
    final price = o.offerPriceCents ?? o.askingPriceCents;
    final yieldNow = rent == null || price == null || price == 0
        ? null
        : rent * 12 / price;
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
            value: o.surface == null ? '—' : '${o.surface!.round()} m²',
            icon: Icons.square_foot,
            caption: o.lotCount == null
                ? null
                : '${o.lotCount} lot${o.lotCount! > 1 ? 's' : ''}',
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

class _SimulationsCard extends ConsumerWidget {
  const _SimulationsCard({
    required this.opportunity,
    required this.simulations,
  });
  final Opportunity opportunity;
  final List<Simulation> simulations;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return SectionCard(
      title: 'Simulations de rentabilité',
      trailing: TextButton.icon(
        onPressed: () =>
            openNewSimulation(context, ref, opportunity: opportunity),
        icon: const Icon(Icons.add),
        label: const Text('Simuler'),
      ),
      padding: const EdgeInsets.only(bottom: 8),
      child: simulations.isEmpty
          ? const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'Simulez prix, travaux, emprunt et loyers pour obtenir '
                'rendement, cash-flow et TRI.',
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
    final others = opportunity.visits.where((v) => !identical(v, visit));
    final visits = [
      ...others,
      if (result == 'save') Visit(date: date, notes: text),
    ];
    final o = opportunity;
    await ref
        .read(opportunityRepositoryProvider)
        .save(
          o.copyWith(
            visits: visits,
            // Première visite : la piste passe automatiquement à « Visité ».
            status: o.status == OpportunityStatus.repere && result == 'save'
                ? OpportunityStatus.visite
                : null,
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
    return SectionCard(
      title: 'Informations',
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
