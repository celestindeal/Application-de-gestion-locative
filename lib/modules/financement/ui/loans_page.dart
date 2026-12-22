import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../financement_providers.dart';
import '../models/loan.dart';

/// Emprunts : endettement total, mensualités, liste des prêts.
class LoansPage extends ConsumerWidget {
  const LoansPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loans = ref.watch(scopedLoansProvider);
    void add() => context.go('/emprunts/nouveau');
    return PageScaffold(
      title: 'Emprunts',
      primary: PrimaryAction(label: 'Nouvel emprunt', onPressed: add),
      children: [
        AsyncView(
          value: loans,
          builder: (list) => list.isEmpty
              ? EmptyState(
                  icon: AppIcons.loan,
                  title: 'Aucun emprunt',
                  message:
                      'Enregistrez vos prêts pour suivre le capital restant '
                      'dû, les mensualités et les intérêts déductibles.',
                  action: OutlinedButton(
                    onPressed: add,
                    child: const Text('Nouvel emprunt'),
                  ),
                )
              : LoanList(loans: list, showSummary: true),
        ),
      ],
    );
  }
}

/// Liste d'emprunts avec, en option, les totaux.
class LoanList extends ConsumerWidget {
  const LoanList({super.key, required this.loans, this.showSummary = false});
  final List<Loan> loans;
  final bool showSummary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    final buildings = ref.watch(buildingsProvider).value ?? const <Building>[];
    final active = loans.where((l) => !l.isRepaidAt(now)).toList();
    final remaining = active.fold(0, (s, l) => s + l.remainingAt(now));
    final monthly = active.fold(0, (s, l) => s + l.math.monthlyTotalCents);
    final interestThisYear = active.fold(0, (s, l) {
      final year = now.year - l.startDate.year + 1;
      return s + (year >= 1 ? l.math.yearTotals(year).interest : 0);
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showSummary || loans.length > 1) ...[
          MetricsLine([
            Metric(
              'Capital restant dû',
              moneyShort(remaining),
              caption:
                  '${active.length} prêt${active.length > 1 ? 's' : ''} en cours',
            ),
            Metric(
              'Mensualités',
              Money.format(monthly),
              caption: 'assurance comprise',
            ),
            Metric(
              'Intérêts de l\'année',
              moneyShort(interestThisYear),
              caption: 'année de prêt en cours',
            ),
          ]),
          SizedBox(height: context.sectionGap),
        ],
        for (final (i, l) in loans.indexed)
          _LoanRow(
            loan: l,
            first: i == 0,
            building: buildings.where((b) => b.id == l.buildingId).firstOrNull,
            now: now,
          ),
      ],
    );
  }
}

class _LoanRow extends StatelessWidget {
  const _LoanRow({
    required this.loan,
    required this.first,
    required this.building,
    required this.now,
  });
  final Loan loan;
  final bool first;
  final Building? building;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final l = loan;
    final made = l.paymentsMadeAt(now);
    final total = l.math.months;
    return AppListRow(
      first: first,
      title: l.label,
      subtitle: [
        [
          if (l.bank.isNotEmpty) l.bank,
          if (building != null) building!.name,
          '${moneyShort(l.principalCents)} à '
              '${Pct.toInput(l.annualRatePct)} % sur ${l.years} ans',
        ].join(' · '),
        '$made / $total échéances · fin ${Dates.monthYear(l.endDate.year, l.endDate.month)}',
      ].join('\n'),
      below: AppProgress(total == 0 ? 0 : made / total),
      trailing: AmountStack(
        moneyShort(l.remainingAt(now)),
        detail: '${Money.format(l.math.monthlyTotalCents)}/mois',
      ),
      onTap: () => context.go('/emprunts/${l.id}'),
    );
  }
}
