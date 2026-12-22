import 'package:flutter/material.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../../domain/finance/cost_basis.dart';

/// Détail du coût de revient : achat, frais, travaux, frais bancaires.
class CostBreakdownCard extends StatelessWidget {
  const CostBreakdownCard({
    super.key,
    required this.cost,
    this.note,
    this.title = 'Coût de revient',
  });

  final CostBasis cost;

  /// Précision affichée sous le détail (ex. clé de répartition).
  final String? note;
  final String title;

  @override
  Widget build(BuildContext context) {
    String m(int c) => c == 0 ? '' : Money.format(c);
    return AppSection(
      title: title,
      action: AmountText(
        cost.totalCents == 0 ? '—' : Money.format(cost.totalCents),
        style: context.text.titleMedium,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InfoRow("Prix d'achat", m(cost.purchaseCents)),
          InfoRow("Frais d'acquisition", m(cost.feesCents)),
          InfoRow('Travaux réalisés', m(cost.worksCents)),
          InfoRow('Frais bancaires', m(cost.loanFeesCents)),
          if (cost.totalCents == 0)
            const AppHint(
              "Renseignez le prix d'achat (fiche immeuble ou suivi d'achat) "
              'pour calculer le rendement réel.',
            ),
          if (cost.worksCommittedCents > 0)
            AppHint(
              '+ ${Money.format(cost.worksCommittedCents)} de devis acceptés '
              'pas encore facturés (coût prévisible '
              '${Money.format(cost.projectedCents)}).',
            ),
          AppHint(
            [
              'Travaux : factures des chantiers, payées ou à payer.',
              ?note,
            ].join(' '),
          ),
        ],
      ),
    );
  }
}
