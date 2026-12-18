import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/modules.dart';
import '../../../core/ui/ui.dart';
import '../../dossiers/report_export.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../../patrimoine/ui/building_hub_page.dart';
import '../../patrimoine/ui/building_style.dart';
import '../../societes/models/company.dart';
import '../../societes/societes_providers.dart';
import '../models/opportunity.dart';
import '../project_service.dart';
import '../prospection_providers.dart';
import 'project_actions.dart';
import 'prospection_actions.dart';

/// Page d'un projet d'achat (piste en prospection ou en cours d'achat).
///
/// C'est la fiche de l'immeuble, avec les onglets utiles avant l'achat
/// (Projet, Lots, Achat, Emprunts, Travaux, Rentabilité). Une fois acquis,
/// l'immeuble s'ouvre dans le patrimoine (`/patrimoine/:id`).
class ProjectPage extends ConsumerWidget {
  const ProjectPage({super.key, required this.buildingId, this.tab});
  final String buildingId;

  /// Onglet à ouvrir (libellé en minuscules, paramètre `onglet`).
  final String? tab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final listed = ref.watch(buildingProvider(buildingId));
    final lookup = listed == null
        ? ref.watch(buildingLookupProvider(buildingId))
        : null;
    final b = listed ?? lookup?.value;
    if (b == null) {
      final loading =
          ref.watch(buildingsProvider).isLoading ||
          (lookup?.isLoading ?? false);
      return PageScaffold(
        title: 'Projet',
        breadcrumbs: const [('Prospection', '/prospection')],
        body: loading
            ? const Center(child: CircularProgressIndicator())
            : const EmptyState(
                icon: Icons.search_off,
                title: 'Projet introuvable',
                message: 'Il a peut-être été supprimé.',
              ),
      );
    }
    if (!b.isProject) {
      // Acquis : l'immeuble est au patrimoine.
      redirectIfOnTop(context, buildingPath(b, tab: tab));
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final o = ref.watch(opportunityOfBuildingProvider(b.id));
    final companies = ref.watch(companiesProvider).value ?? const <Company>[];
    final company = companies.where((c) => c.id == b.companyId).firstOrNull;
    final tabs = buildingTabsFor(ref, b);
    final theme = Theme.of(context);
    final abandoned = o?.status == OpportunityStatus.abandonne;

    return BuildingTabController(
      tabs: tabs,
      initialTab: tab,
      child: PageScaffold(
        title: b.name,
        breadcrumbs: const [('Prospection', '/prospection')],
        maxWidth: double.infinity,
        actions: [
          ReportExportButton.building(b.id),
          if (o != null)
            IconButton(
              tooltip: 'Modifier la piste',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () =>
                  context.go('/prospection/pistes/${o.id}/modifier'),
            ),
          PopupMenuButton<String>(
            onSelected: (v) => switch (v) {
              'immeuble' => context.go('/prospection/projets/${b.id}/immeuble'),
              'offre' => context.go('/prospection/projets/${b.id}/offre'),
              'acquis' => acquireProject(context, ref, b),
              'abandon' when o != null => moveOpportunity(
                context,
                ref,
                o,
                OpportunityStatus.abandonne,
              ),
              'reprendre' when o != null => moveOpportunity(
                context,
                ref,
                o,
                OpportunityStatus.repere,
              ),
              'supprimer' => deleteProject(context, ref, b),
              _ => null,
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'immeuble',
                child: Text("Caractéristiques de l'immeuble"),
              ),
              if (!abandoned)
                const PopupMenuItem(
                  value: 'offre',
                  child: Text("Rédiger une offre d'achat"),
                ),
              if (!abandoned)
                const PopupMenuItem(
                  value: 'acquis',
                  child: Text('Passer en acquis…'),
                ),
              if (o != null && !abandoned)
                const PopupMenuItem(value: 'abandon', child: Text('Abandonner'))
              else if (o != null)
                const PopupMenuItem(
                  value: 'reprendre',
                  child: Text('Reprendre le projet'),
                ),
              const PopupMenuItem(
                value: 'supprimer',
                child: Text('Supprimer le projet'),
              ),
            ],
          ),
        ],
        body: Column(
          children: [
            Material(
              color: theme.colorScheme.surfaceContainerLowest,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (o != null)
                          StatusChip(
                            o.status.label,
                            color: opportunityColor(o.status),
                          ),
                        Chip(
                          avatar: const Icon(Icons.business_outlined),
                          label: Text(
                            company == null
                                ? 'Société à définir'
                                : 'Pour ${company.name}',
                          ),
                        ),
                        if (b.fullAddress.isNotEmpty)
                          Text(
                            b.fullAddress,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    LifecycleStepper(
                      steps: lifecycleSteps,
                      current: lifecycleIndex(b.status),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: BuildingTabsView(building: b, tabs: tabs),
            ),
          ],
        ),
      ),
    );
  }
}

/// Ancienne adresse d'une piste (`/prospection/pistes/:id`) : ouvre son
/// projet. Le projet est créé au démarrage pour les pistes qui n'en ont pas
/// encore (migration), d'où l'attente.
class OpportunityRedirectPage extends ConsumerWidget {
  const OpportunityRedirectPage({super.key, required this.opportunityId});
  final String opportunityId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = ref.watch(opportunityProvider(opportunityId));
    final loading = ref.watch(opportunitiesProvider).isLoading;
    if (o?.buildingId != null) {
      redirectIfOnTop(context, '/prospection/projets/${o!.buildingId}');
    }
    return PageScaffold(
      title: o?.title ?? 'Piste',
      breadcrumbs: const [('Prospection', '/prospection')],
      body: o == null && !loading
          ? const EmptyState(
              icon: Icons.search_off,
              title: 'Piste introuvable',
              message: 'Elle a peut-être été supprimée.',
            )
          : const Center(child: CircularProgressIndicator()),
    );
  }
}
