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
import '../../taches/models/project_note.dart';
import '../../taches/ui/note_dialog.dart';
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
            ? const AppLoading()
            : const EmptyState(
                icon: AppIcons.notFound,
                title: 'Projet introuvable',
                message: 'Il a peut-être été supprimé.',
              ),
      );
    }
    if (!b.isProject) {
      // Acquis : l'immeuble est au patrimoine.
      redirectIfOnTop(context, buildingPath(b, tab: tab));
      return const Scaffold(body: AppLoading());
    }
    final o = ref.watch(opportunityOfBuildingProvider(b.id));
    final companies = ref.watch(companiesProvider).value ?? const <Company>[];
    final company = companies.where((c) => c.id == b.companyId).firstOrNull;
    final tabs = buildingTabsFor(ref, b);
    final abandoned = o?.status == OpportunityStatus.abandonne;
    final onHold = o?.isOnHold ?? false;
    final open = !abandoned && !onHold;

    return BuildingTabController(
      tabs: tabs,
      initialTab: tab,
      child: PageScaffold(
        title: b.name,
        breadcrumbs: const [('Prospection', '/prospection')],
        actions: [
          NoteAction(NoteTarget.building(b.id)),
          ReportExportButton.building(b.id),
          if (o != null)
            IconButton(
              tooltip: 'Modifier la piste',
              icon: const Icon(AppIcons.edit),
              onPressed: () =>
                  context.go('/prospection/pistes/${o.id}/modifier'),
            ),
          AppMenuButton<String>(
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
              'attente' when o != null => holdOpportunity(context, ref, o),
              'reprendre' when o != null && onHold => resumeOpportunity(
                context,
                ref,
                o,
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
            items: [
              AppMenuItem(
                value: 'immeuble',
                icon: AppIcons.building,
                label: "Caractéristiques de l'immeuble",
              ),
              if (open)
                AppMenuItem(
                  value: 'offre',
                  icon: AppIcons.quote,
                  label: "Rédiger une offre d'achat",
                ),
              if (open)
                AppMenuItem(
                  value: 'acquis',
                  icon: AppIcons.purchase,
                  label: 'Passer en acquis…',
                ),
              if (o != null && open)
                AppMenuItem(
                  value: 'attente',
                  icon: AppIcons.hold,
                  label: 'Mettre en attente…',
                )
              else if (o != null)
                AppMenuItem(
                  value: 'reprendre',
                  icon: AppIcons.undo,
                  label: 'Reprendre le projet',
                ),
              if (o != null && !abandoned)
                AppMenuItem(
                  value: 'abandon',
                  icon: AppIcons.close,
                  label: 'Abandonner',
                ),
              AppMenuItem(
                value: 'supprimer',
                icon: AppIcons.delete,
                label: 'Supprimer le projet',
              ),
            ],
          ),
        ],
        header: BuildingMeta(
          status: o == null ? null : opportunityStatusText(o),
          owner: company == null ? 'Société à définir' : 'Pour ${company.name}',
          address: b.fullAddress,
        ),
        tabs: [for (final t in tabs) t.label],
        body: BuildingTabsView(building: b, tabs: tabs),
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
              icon: AppIcons.notFound,
              title: 'Piste introuvable',
              message: 'Elle a peut-être été supprimée.',
            )
          : const AppLoading(),
    );
  }
}
