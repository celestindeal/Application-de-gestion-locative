import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/modules.dart';
import '../../../core/ui/ui.dart';
import '../../dossiers/report_export.dart';
import '../../societes/models/company.dart';
import '../../societes/societes_providers.dart';
import '../models/building.dart';
import '../patrimoine_providers.dart';
import '../../taches/models/project_note.dart';
import '../../taches/ui/note_dialog.dart';
import 'building_style.dart';

/// Fiche d'un immeuble : le point d'entrée vers tout ce qui le concerne.
/// Chaque module y ajoute son onglet ([AppModule.buildingTabs]).
class BuildingHubPage extends ConsumerWidget {
  const BuildingHubPage({super.key, required this.buildingId, this.tab});
  final String buildingId;

  /// Onglet à ouvrir (libellé en minuscules, paramètre `onglet`).
  final String? tab;

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    Building b,
    int lotCount,
  ) async {
    if (lotCount > 0) {
      showMessage(
        context,
        'Cet immeuble contient des lots : supprimez-les ou déplacez-les '
        "d'abord.",
        error: true,
      );
      return;
    }
    final ok = await confirmDialog(
      context,
      title: 'Supprimer « ${b.name} » ?',
      message: 'Cette action est définitive.',
      confirmLabel: 'Supprimer',
      destructive: true,
    );
    if (!ok) return;
    await ref.read(buildingRepositoryProvider).delete(b.id);
    if (context.mounted) context.go('/patrimoine');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final listed = ref.watch(buildingProvider(buildingId));
    final lookup = listed == null
        ? ref.watch(buildingLookupProvider(buildingId))
        : null;
    final b = listed ?? lookup?.value;
    final loading =
        ref.watch(buildingsProvider).isLoading || (lookup?.isLoading ?? false);
    if (b == null) {
      return PageScaffold(
        title: 'Immeuble',
        breadcrumbs: const [('Immeubles & lots', '/patrimoine')],
        body: loading
            ? const AppLoading()
            : const EmptyState(
                icon: AppIcons.notFound,
                title: 'Immeuble introuvable',
              ),
      );
    }
    if (b.isProject) {
      // Projet en cours : sa page est dans Prospection.
      redirectIfOnTop(context, buildingPath(b, tab: tab));
      return const Scaffold(body: AppLoading());
    }
    final lots = ref.watch(lotsOfBuildingProvider(b.id));
    final companies = ref.watch(companiesProvider).value ?? const <Company>[];
    final company = companies.where((c) => c.id == b.companyId).firstOrNull;
    final tabs = buildingTabsFor(ref, b);

    return BuildingTabController(
      tabs: tabs,
      initialTab: tab,
      child: PageScaffold(
        title: b.name,
        breadcrumbs: const [('Immeubles & lots', '/patrimoine')],
        actions: [
          NoteAction(NoteTarget.building(b.id)),
          ReportExportButton.building(b.id),
          IconButton(
            tooltip: 'Modifier',
            icon: const Icon(AppIcons.edit),
            onPressed: () => context.go('/patrimoine/${b.id}/modifier'),
          ),
          AppMenuButton<String>(
            onSelected: (v) {
              if (v == 'delete') _delete(context, ref, b, lots.length);
            },
            items: [
              AppMenuItem(
                value: 'delete',
                icon: AppIcons.delete,
                label: 'Supprimer',
              ),
            ],
          ),
        ],
        header: BuildingMeta(
          status: StatusText(b.status.label, tone: b.status.tone),
          address: b.fullAddress,
          owner: company?.name,
          onOwner: company == null
              ? null
              : () => context.go('/societes/${company.id}'),
        ),
        tabs: [for (final t in tabs) t.label],
        body: BuildingTabsView(building: b, tabs: tabs),
      ),
    );
  }
}

/// Étape, propriétaire et adresse, sous le titre d'une fiche.
class BuildingMeta extends StatelessWidget {
  const BuildingMeta({
    super.key,
    this.status,
    this.address = '',
    this.owner,
    this.onOwner,
  });
  final Widget? status;
  final String address;
  final String? owner;
  final VoidCallback? onOwner;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: AppSpace.l,
    runSpacing: AppSpace.xs,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      ?status,
      if (owner != null)
        InkWell(
          onTap: onOwner,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(AppIcons.company),
              const SizedBox(width: AppSpace.xs + 2),
              Flexible(child: Text(owner!, style: context.text.bodyMedium)),
            ],
          ),
        ),
      if (address.isNotEmpty) Text(address, style: context.text.bodySmall),
    ],
  );
}

/// Contrôleur des onglets d'une fiche immeuble (projet ou patrimoine).
/// [initialTab] : libellé en minuscules (paramètre `onglet`).
class BuildingTabController extends StatelessWidget {
  const BuildingTabController({
    super.key,
    required this.tabs,
    required this.initialTab,
    required this.child,
  });
  final List<BuildingTab> tabs;
  final String? initialTab;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final initial = tabs.indexWhere((t) => t.label.toLowerCase() == initialTab);
    return DefaultTabController(
      // Recréé si l'onglet demandé ou la liste des onglets change.
      key: ValueKey('$initialTab|${tabs.map((t) => t.label).join(',')}'),
      length: tabs.length,
      initialIndex: initial < 0 ? 0 : initial,
      child: child,
    );
  }
}

/// Contenu des onglets d'une fiche immeuble.
class BuildingTabsView extends StatelessWidget {
  const BuildingTabsView({
    super.key,
    required this.building,
    required this.tabs,
  });
  final Building building;
  final List<BuildingTab> tabs;

  @override
  Widget build(BuildContext context) => TabBarView(
    children: [for (final t in tabs) t.builder(context, building)],
  );
}
