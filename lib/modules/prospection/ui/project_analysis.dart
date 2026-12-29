import 'package:flutter/material.dart' hide Simulation;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../../domain/finance/analysis.dart';
import '../../travaux/travaux_providers.dart';
import '../models/search_mandate.dart';
import '../models/simulation.dart';
import '../prospection_providers.dart';

/// Total des chiffrages de quelques chantiers, imprévus compris.
int worksEstimate(WidgetRef ref, Iterable<String> workProjectIds) =>
    workProjectIds.fold(
      0,
      (s, id) => s + ref.watch(projectBudgetProvider(id)).plannedCents,
    );

/// Signale un chiffrage modifié depuis la simulation, et la met à jour.
class StaleWorksNotice extends ConsumerWidget {
  const StaleWorksNotice({super.key, required this.simulation});
  final Simulation simulation;

  /// Le montant des travaux de [s] ne correspond plus à son chiffrage.
  static bool applies(WidgetRef ref, Simulation s) =>
      s.workProjectIds.isNotEmpty &&
      worksEstimate(ref, s.workProjectIds) != s.inputs.worksCents;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = simulation;
    final now = worksEstimate(ref, s.workProjectIds);
    return AppNotice(
      'Le chiffrage des travaux est maintenant de ${moneyShort(now)}, contre '
      '${moneyShort(s.inputs.worksCents)} dans « ${s.name} ».',
      tone: AppTone.warn,
      action: TextButton(
        onPressed: () => ref
            .read(simulationRepositoryProvider)
            .save(s.copyWith(inputs: s.inputs.copyWith(worksCents: now))),
        child: const Text('Mettre à jour'),
      ),
    );
  }
}

/// Jusqu'où monter : le prix maximal pour chaque objectif, d'après le scénario
/// retenu et les objectifs de la recherche.
class MaxPriceSection extends StatelessWidget {
  const MaxPriceSection({super.key, required this.simulation, this.search});
  final Simulation simulation;
  final SearchMandate? search;

  @override
  Widget build(BuildContext context) {
    final i = simulation.inputs;
    final r = simulation.result;
    final cashflow = search?.minCashflowCents ?? 0;
    final goals = <(String, String, MaxPrice)>[
      (
        'Cash-flow à l’équilibre',
        '${moneyShort(r.monthlyCashflowAfterTax)}/mois',
        maxPrice(i),
      ),
      if (cashflow > 0)
        (
          'Cash-flow de ${moneyShort(cashflow)}/mois',
          '${moneyShort(r.monthlyCashflowAfterTax)}/mois',
          withinMaxLoan(i, maxPriceForCashflow(i, cashflow)),
        ),
      if (search?.minYieldPct case final y? when y > 0)
        (
          'Rendement brut de ${Pct.toInput(y)} %',
          Pct.ratio(r.grossYield),
          withinMaxLoan(i, maxPriceForYield(i, y)),
        ),
    ];
    String gap(int max) {
      final d = max - i.priceCents;
      return d >= 0
          ? '${moneyShort(d)} de marge'
          : '${moneyShort(-d)} à négocier';
    }

    return AppSection(
      title: 'Prix à ne pas dépasser',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppDataTable(
            columns: const [
              'Objectif',
              // Le prix d'abord : seule colonne visible sur un téléphone.
              'Prix maximum',
              'Écart avec le prix étudié',
              'Aujourd’hui',
            ],
            rows: [
              for (final (goal, now, (cents: max, :byLoan)) in goals)
                [
                  AppCell(byLoan ? '$goal, bloqué par le prêt' : goal),
                  AppCell(
                    max == null ? 'Hors d’atteinte' : moneyShort(max),
                    strong: true,
                  ),
                  AppCell(
                    max == null ? '—' : gap(max),
                    tone: max == null || max < i.priceCents
                        ? AppTone.bad
                        : AppTone.neutral,
                  ),
                  AppCell(now),
                ],
            ],
          ),
          const SizedBox(height: AppSpace.s),
          if (goals.any((g) => g.$3.byLoan))
            AppHint(
              'Le prêt maximum de ${moneyShort(i.maxLoanCents!)} bloque avant '
              'l’objectif.',
            ),
          AppHint(
            search == null
                ? 'Cash-flow après impôt. Même apport, même taux, mêmes '
                      'loyers. Rattachez la piste à une recherche pour viser '
                      'aussi un rendement précis.'
                : 'Objectifs de la recherche « ${search!.name} ». Cash-flow '
                      'après impôt. Même apport, même taux, mêmes loyers.',
          ),
        ],
      ),
    );
  }
}

/// « Et si… » : l'effet d'une seule hypothèse qui bouge.
class WhatIfSection extends StatelessWidget {
  const WhatIfSection({super.key, required this.simulation});
  final Simulation simulation;

  @override
  Widget build(BuildContext context) {
    final cases = whatIfs(simulation.inputs);
    final base = cases.first.result.monthlyCashflowAfterTax;
    return AppSection(
      title: 'Et si…',
      child: AppDataTable(
        columns: const [
          'Hypothèse',
          'Cash-flow par mois',
          'Écart',
          'Rendement net',
          'TRI',
        ],
        rows: [
          for (final (k, c) in cases.indexed)
            () {
              final cf = c.result.monthlyCashflowAfterTax;
              return [
                AppCell(c.label, strong: k == 0),
                AppCell(
                  moneyShort(cf),
                  tone: cf < 0 ? AppTone.bad : AppTone.neutral,
                ),
                AppCell(
                  k == 0
                      ? '—'
                      : '${cf > base ? '+' : ''}${moneyShort(cf - base)}',
                ),
                AppCell(Pct.ratio(c.result.netYield)),
                AppCell(Pct.ratio(c.result.irr)),
              ];
            }(),
        ],
      ),
    );
  }
}
