import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/ui/ui.dart';
import '../../patrimoine/models/property.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../logic/comparison.dart';
import '../models/opportunity.dart';
import '../prospection_providers.dart';

/// Tableau comparatif : un critère par ligne, un candidat par colonne, le
/// meilleur en gras.
class CompareTable extends StatelessWidget {
  const CompareTable({
    super.key,
    required this.titles,
    required this.rows,
    required this.onOpen,
    this.hint =
        'En gras : le meilleur. Cash-flow après impôt. Comparez à conditions '
        'égales : même apport, même prêt, même régime fiscal.',
  });
  final String hint;
  final List<String> titles;
  final List<CompareRow> rows;

  /// Ouvre le candidat d'une colonne.
  final ValueChanged<int> onOpen;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AppDataTable(
        columns: ['Critère', ...titles],
        onColumnTap: (i) => onOpen(i - 1),
        rows: [
          for (final r in rows)
            [
              AppCell(r.label),
              for (final (k, v) in r.values.indexed)
                AppCell(
                  v,
                  strong: r.best.contains(k),
                  tone: r.problems.contains(k) ? AppTone.bad : AppTone.neutral,
                ),
            ],
        ],
      ),
      const SizedBox(height: AppSpace.s),
      AppHint(hint),
    ],
  );
}

/// Onglet « Comparer » : les pistes en cours côte à côte.
class CompareProjectsView extends ConsumerStatefulWidget {
  const CompareProjectsView({super.key});

  @override
  ConsumerState<CompareProjectsView> createState() =>
      _CompareProjectsViewState();
}

class _CompareProjectsViewState extends ConsumerState<CompareProjectsView>
    with AutomaticKeepAliveClientMixin {
  /// Pistes écartées du tableau (toutes y sont au départ).
  final Set<String> _hidden = {};
  CompareSort _sort = CompareSort.cashflow;

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final lots = ref.watch(propertiesProvider).value ?? const <Property>[];
    return AsyncView(
      value: ref.watch(listedOpportunitiesProvider),
      builder: (all) {
        final open = [
          for (final o in all)
            if (o.buildingId != null &&
                o.status != OpportunityStatus.abandonne &&
                o.status != OpportunityStatus.acquis)
              o,
        ];
        if (open.length < 2) {
          return const EmptyState(
            icon: AppIcons.prospection,
            title: 'Rien à comparer',
            message:
                'Dès que deux pistes sont en cours, leurs prix, travaux, '
                'loyers et rentabilités se comparent ici.',
          );
        }
        final shown = sortCandidates([
          for (final o in open)
            if (!_hidden.contains(o.id)) _candidate(o, lots),
        ], _sort);
        final without = shown.where((c) => c.simulation == null).toList();
        return PageContent(
          spacing: AppSpace.l,
          children: [
            Wrap(
              spacing: AppSpace.s,
              runSpacing: AppSpace.s,
              children: [
                for (final o in open)
                  FilterChip(
                    label: Text(o.title),
                    selected: !_hidden.contains(o.id),
                    onSelected: (on) => setState(
                      () => on ? _hidden.remove(o.id) : _hidden.add(o.id),
                    ),
                  ),
              ],
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: AppSize.sidebar),
                child: AppDropdown<CompareSort>(
                  label: 'Classer par',
                  value: _sort,
                  items: {for (final s in CompareSort.values) s: s.label},
                  onChanged: (v) => setState(() => _sort = v ?? _sort),
                ),
              ),
            ),
            if (shown.isEmpty)
              const AppHint('Choisissez les pistes à comparer.')
            else ...[
              if (without.isNotEmpty)
                AppNotice(
                  'Sans simulation, donc sans rentabilité : '
                  '${without.map((c) => c.title).join(', ')}. Ouvrez la piste '
                  'puis « Simuler ».',
                ),
              CompareTable(
                titles: [for (final c in shown) c.title],
                rows: compareProjects(shown),
                onOpen: (i) => context.go(
                  '/prospection/projets/${shown[i].id}?onglet='
                  '${Uri.encodeQueryComponent('rentabilité')}',
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  Candidate _candidate(Opportunity o, List<Property> all) {
    final id = o.buildingId!;
    final lots = all.where((l) => l.buildingId == id).toList();
    // Somme des lots seulement si aucune surface ne manque.
    final measured = lots.isNotEmpty && lots.every((l) => (l.surface ?? 0) > 0);
    return Candidate(
      id: id,
      title: o.title,
      opportunity: o,
      simulation: ref.watch(simulationsOfBuildingProvider(id)).firstOrNull,
      surface:
          o.surface ??
          (measured ? lots.fold<double>(0, (s, l) => s + l.surface!) : null),
      lotCount: lots.isEmpty ? o.lotCount : lots.length,
      sheet: ref.watch(visitSheetProvider(id)),
    );
  }
}
