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
    final theme = Theme.of(context);
    String m(int c) => c == 0 ? '' : Money.format(c);
    return SectionCard(
      title: title,
      trailing: Text(
        cost.totalCents == 0 ? '—' : Money.format(cost.totalCents),
        style: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InfoRow("Prix d'achat", m(cost.purchaseCents)),
          InfoRow("Frais d'acquisition", m(cost.feesCents)),
          InfoRow('Travaux réalisés', m(cost.worksCents)),
          InfoRow('Frais bancaires', m(cost.loanFeesCents)),
          if (cost.totalCents == 0)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                "Renseignez le prix d'achat (fiche immeuble ou suivi d'achat) "
                'pour calculer le rendement réel.',
              ),
            ),
          if (cost.worksCommittedCents > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Text(
                '+ ${Money.format(cost.worksCommittedCents)} de devis acceptés '
                'pas encore facturés (coût prévisible '
                '${Money.format(cost.projectedCents)}).',
                style: theme.textTheme.bodySmall,
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: Text(
              [
                'Travaux : factures des chantiers, payées ou à payer.',
                ?note,
              ].join(' '),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
