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
        breadcrumbs: const [('Patrimoine', '/patrimoine')],
        body: loading
            ? const Center(child: CircularProgressIndicator())
            : const EmptyState(
                icon: Icons.search_off,
                title: 'Immeuble introuvable',
              ),
      );
    }
    if (b.isProject) {
      // Projet en cours : sa page est dans Prospection.
      redirectIfOnTop(context, buildingPath(b, tab: tab));
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final lots = ref.watch(lotsOfBuildingProvider(b.id));
    final companies = ref.watch(companiesProvider).value ?? const <Company>[];
    final company = companies.where((c) => c.id == b.companyId).firstOrNull;
    final tabs = buildingTabsFor(ref, b);
    final theme = Theme.of(context);

    return BuildingTabController(
      tabs: tabs,
      initialTab: tab,
      child: PageScaffold(
        title: b.name,
        breadcrumbs: const [('Patrimoine', '/patrimoine')],
        maxWidth: double.infinity,
        actions: [
          ReportExportButton.building(b.id),
          IconButton(
            tooltip: 'Modifier',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => context.go('/patrimoine/${b.id}/modifier'),
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'delete') _delete(context, ref, b, lots.length);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'delete', child: Text('Supprimer')),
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
                        if (company != null)
                          ActionChip(
                            avatar: const Icon(Icons.business_outlined),
                            label: Text(company.name),
                            onPressed: () =>
                                context.go('/societes/${company.id}'),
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

/// Barre d'onglets et contenu d'une fiche immeuble.
class BuildingTabsView extends StatelessWidget {
  const BuildingTabsView({
    super.key,
    required this.building,
    required this.tabs,
  });
  final Building building;
  final List<BuildingTab> tabs;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              for (final t in tabs) Tab(icon: Icon(t.icon), text: t.label),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: TabBarView(
            children: [
              for (final t in tabs)
                Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: AppTokens.pageWidth,
                    ),
                    child: t.builder(context, building),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
