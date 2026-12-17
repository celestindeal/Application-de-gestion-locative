import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../financement/financement_providers.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/ui/building_style.dart';
import '../acquisition_providers.dart';
import '../models/acquisition.dart';
import 'acquisition_actions.dart';

/// Onglet « Achat » de la fiche immeuble : jalons, prix, intervenants.
class BuildingPurchaseTab extends ConsumerWidget {
  const BuildingPurchaseTab({super.key, required this.building});
  final Building building;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = ref.watch(acquisitionOfBuildingProvider(building.id));
    if (a == null) {
      if (ref.watch(acquisitionsProvider).isLoading) {
        return const Center(child: CircularProgressIndicator());
      }
      return EmptyState(
        icon: Icons.handshake_outlined,
        title: "Suivi de l'achat",
        message:
            'Offre, compromis, rétractation, prêt, conditions suspensives, '
            'acte : suivez chaque étape et ses échéances. Le suivi démarre '
            'tout seul quand la piste passe à « Offre ».',
        action: FilledButton.icon(
          onPressed: () => startAcquisition(ref, building),
          icon: const Icon(Icons.play_arrow),
          label: const Text('Démarrer le suivi'),
        ),
      );
    }
    final wide = MediaQuery.sizeOf(context).width >= 1200;
    final steps = _StepsCard(acquisition: a);
    final figures = _FiguresCard(acquisition: a, building: building);
    return wide
        ? SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: steps),
                const SizedBox(width: 12),
                Expanded(flex: 2, child: figures),
              ],
            ),
          )
        : ListView(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 96),
            children: [steps, figures],
          );
  }
}

class _StepsCard extends ConsumerWidget {
  const _StepsCard({required this.acquisition});
  final Acquisition acquisition;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = acquisition;
    final theme = Theme.of(context);
    final next = a.nextStep;
    final nextDate = next == null ? null : a.expectedDate(next.kind);
    return SectionCard(
      title: 'Étapes',
      trailing: StatusChip(
        '${a.doneCount} / ${a.steps.length}',
        color: a.completed ? AppTokens.location : AppTokens.acquisition,
      ),
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: LinearProgressIndicator(
              value: a.doneCount / a.steps.length,
              minHeight: 6,
              borderRadius: BorderRadius.circular(3),
              color: AppTokens.acquisition,
            ),
          ),
          if (next != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text(
                'Prochaine étape : ${next.kind.label}'
                '${nextDate == null ? '' : ' — ${Dates.day(nextDate)} (${relativeDays(nextDate)})'}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          for (final s in a.steps)
            Builder(
              builder: (context) {
                final expected = a.expectedDate(s.kind);
                final late =
                    !s.done &&
                    !a.completed &&
                    expected != null &&
                    expected.isBefore(DateUtils.dateOnly(DateTime.now()));
                final subtitle = [
                  if (s.done)
                    'Fait le ${Dates.day(s.doneDate!)}'
                  else if (expected != null && !a.completed)
                    '${s.plannedDate == null ? 'Estimé' : 'Prévu'} le '
                        '${Dates.day(expected)} (${relativeDays(expected)})',
                  if (s.notes.isNotEmpty) s.notes,
                ].join('\n');
                return ListTile(
                  leading: Checkbox(
                    value: s.done,
                    onChanged: (_) => toggleStep(context, ref, a, s),
                  ),
                  title: Text(
                    s.kind.label,
                    style: s.done
                        ? TextStyle(color: theme.colorScheme.onSurfaceVariant)
                        : null,
                  ),
                  subtitle: subtitle.isEmpty
                      ? null
                      : Text(
                          subtitle,
                          style: late
                              ? TextStyle(color: theme.colorScheme.error)
                              : null,
                        ),
                  trailing: const Icon(Icons.edit_calendar_outlined),
                  onTap: () => editStep(context, ref, a, s),
                );
              },
            ),
        ],
      ),
    );
  }
}

class _FiguresCard extends ConsumerWidget {
  const _FiguresCard({required this.acquisition, required this.building});
  final Acquisition acquisition;
  final Building building;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = acquisition;
    final loans = ref.watch(loansOfBuildingProvider(building.id));
    String m(int? c) => c == null ? '' : Money.format(c);
    return Column(
      children: [
        SectionCard(
          title: 'Prix et frais',
          trailing: IconButton(
            tooltip: 'Modifier',
            onPressed: () => context.go('/prospection/achats/${a.id}/modifier'),
            icon: const Icon(Icons.edit_outlined),
          ),
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InfoRow('Prix net vendeur', m(a.priceCents)),
              InfoRow("Frais d'agence", m(a.agencyFeesCents)),
              InfoRow('Frais de notaire', m(a.notaryFeesCents)),
              InfoRow(
                'Coût total',
                a.totalCostCents == 0 ? '' : m(a.totalCostCents),
              ),
              InfoRow('Dépôt de garantie', m(a.depositCents)),
              InfoRow('Prêt demandé', m(a.loanAmountCents)),
              if (a.priceCents == null)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Text('Renseignez le prix et les frais.'),
                ),
            ],
          ),
        ),
        SectionCard(
          title: 'Intervenants',
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InfoRow('Notaire', a.notary),
              InfoRow('Agence', a.agent),
              InfoRow('Banque / courtier', a.bank),
              if (a.notary.isEmpty && a.agent.isEmpty && a.bank.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Text('Aucun intervenant renseigné.'),
                ),
              if (a.notes.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Text(a.notes),
                ),
            ],
          ),
        ),
        SectionCard(
          title: 'Financement',
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Align(
            alignment: Alignment.centerLeft,
            child: loans.isEmpty
                ? FilledButton.tonalIcon(
                    onPressed: () =>
                        context.go('/emprunts/nouveau?immeuble=${building.id}'),
                    icon: const Icon(Icons.account_balance_outlined),
                    label: const Text('Enregistrer le prêt obtenu'),
                  )
                : TextButton.icon(
                    onPressed: () =>
                        context.go(buildingPath(building, tab: 'emprunts')),
                    icon: const Icon(Icons.account_balance_outlined),
                    label: Text(
                      '${loans.length} emprunt${loans.length > 1 ? 's' : ''} '
                      '· ${moneyShort(loans.fold(0, (s, l) => s + l.principalCents))}',
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}
