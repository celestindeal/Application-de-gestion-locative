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
        return const AppLoading();
      }
      return EmptyState(
        icon: AppIcons.purchase,
        title: "Suivi de l'achat",
        message:
            'Offre, compromis, rétractation, prêt, conditions suspensives, '
            'acte : suivez chaque étape et ses échéances. Le suivi démarre '
            'tout seul quand la piste passe à « Offre ».',
        action: FilledButton(
          onPressed: () => startAcquisition(ref, building),
          child: const Text('Démarrer le suivi'),
        ),
      );
    }
    return PageContent(
      top: AppSpace.xl,
      children: [
        SideBySide(
          leftFlex: 3,
          rightFlex: 2,
          left: [_StepsCard(acquisition: a)],
          right: [_FiguresCard(acquisition: a, building: building)],
        ),
      ],
    );
  }
}

class _StepsCard extends ConsumerWidget {
  const _StepsCard({required this.acquisition});
  final Acquisition acquisition;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = acquisition;
    final next = a.nextStep;
    final nextDate = next == null ? null : a.expectedDate(next.kind);
    return AppSection(
      title: 'Étapes',
      trailing: Text(
        '${a.doneCount} sur ${a.steps.length}',
        style: context.text.bodySmall,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppProgress(a.doneCount / a.steps.length),
          const SizedBox(height: AppSpace.m),
          if (next != null)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.m),
              child: Text(
                'Prochaine étape : ${next.kind.label}'
                '${nextDate == null ? '' : ' — ${Dates.day(nextDate)} (${relativeDays(nextDate)})'}',
                style: context.text.titleSmall,
              ),
            ),
          for (final (i, s) in a.steps.indexed)
            _StepRow(acquisition: a, step: s, first: i == 0),
        ],
      ),
    );
  }
}

class _StepRow extends ConsumerWidget {
  const _StepRow({
    required this.acquisition,
    required this.step,
    required this.first,
  });
  final Acquisition acquisition;
  final AcquisitionStep step;
  final bool first;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = acquisition;
    final s = step;
    final expected = a.expectedDate(s.kind);
    final late =
        !s.done &&
        !a.completed &&
        expected != null &&
        expected.isBefore(DateUtils.dateOnly(DateTime.now()));
    return AppListRow(
      first: first,
      leading: Checkbox(
        value: s.done,
        onChanged: (_) => toggleStep(context, ref, a, s),
      ),
      title: s.kind.label,
      subtitle: [
        if (s.done)
          'Fait le ${Dates.day(s.doneDate!)}'
        else if (expected != null && !a.completed)
          '${s.plannedDate == null ? 'Estimé' : 'Prévu'} le '
              '${Dates.day(expected)} (${relativeDays(expected)})',
        if (s.notes.isNotEmpty) s.notes,
      ].join('\n'),
      subtitleTone: late ? AppTone.bad : AppTone.neutral,
      trailing: const Icon(AppIcons.edit),
      onTap: () => editStep(context, ref, a, s),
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
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSection(
          title: 'Prix et frais',
          action: TextButton.icon(
            onPressed: () => context.go('/prospection/achats/${a.id}/modifier'),
            icon: const Icon(AppIcons.edit),
            label: const Text('Modifier'),
          ),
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
                const AppHint('Renseignez le prix et les frais.'),
            ],
          ),
        ),
        SizedBox(height: context.sectionGap),
        AppSection(
          title: 'Intervenants',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InfoRow('Notaire', a.notary),
              InfoRow('Agence', a.agent),
              InfoRow('Banque / courtier', a.bank),
              if (a.notary.isEmpty && a.agent.isEmpty && a.bank.isEmpty)
                const AppHint('Aucun intervenant renseigné.'),
              InfoRow('Notes', a.notes),
            ],
          ),
        ),
        SizedBox(height: context.sectionGap),
        AppSection(
          title: 'Financement',
          child: Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () => context.go(
                loans.isEmpty
                    ? '/emprunts/nouveau?immeuble=${building.id}'
                    : buildingPath(building, tab: 'emprunts'),
              ),
              icon: const Icon(AppIcons.loan),
              label: Text(
                loans.isEmpty
                    ? 'Enregistrer le prêt obtenu'
                    : '${loans.length} emprunt${loans.length > 1 ? 's' : ''} '
                          '· ${moneyShort(loans.fold(0, (s, l) => s + l.principalCents))}',
              ),
            ),
          ),
        ),
      ],
    );
  }
}
