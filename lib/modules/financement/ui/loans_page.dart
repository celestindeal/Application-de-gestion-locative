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
    return PageScaffold(
      title: 'Emprunts',
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.go('/emprunts/nouveau'),
        icon: const Icon(Icons.add),
        label: const Text('Nouvel emprunt'),
      ),
      body: AsyncView(
        value: loans,
        builder: (list) {
          if (list.isEmpty) {
            return EmptyState(
              icon: Icons.account_balance_outlined,
              title: 'Aucun emprunt',
              message:
                  'Enregistrez vos prêts pour suivre le capital restant dû, '
                  'les mensualités et les intérêts déductibles.',
              action: FilledButton.icon(
                onPressed: () => context.go('/emprunts/nouveau'),
                icon: const Icon(Icons.add),
                label: const Text('Nouvel emprunt'),
              ),
            );
          }
          return LoanList(loans: list, showSummary: true);
        },
      ),
    );
  }
}

/// Liste d'emprunts avec, en option, les totaux.
class LoanList extends ConsumerWidget {
  const LoanList({
    super.key,
    required this.loans,
    this.showSummary = false,
    this.header,
  });
  final List<Loan> loans;
  final bool showSummary;
  final Widget? header;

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
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
      children: [
        ?header,
        if (showSummary || loans.length > 1) ...[
          StatGrid(
            children: [
              StatCard(
                label: 'Capital restant dû',
                value: moneyShort(remaining),
                icon: Icons.account_balance_outlined,
                color: AppTokens.acquisition,
                caption:
                    '${active.length} prêt${active.length > 1 ? 's' : ''} en cours',
              ),
              StatCard(
                label: 'Mensualités',
                value: Money.format(monthly),
                icon: Icons.calendar_month_outlined,
                caption: 'assurance comprise',
              ),
              StatCard(
                label: 'Intérêts de l\'année',
                value: moneyShort(interestThisYear),
                icon: Icons.percent,
                caption: 'année de prêt en cours',
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        for (final l in loans)
          Builder(
            builder: (context) {
              final made = l.paymentsMadeAt(now);
              final total = l.math.months;
              final b = buildings
                  .where((b) => b.id == l.buildingId)
                  .firstOrNull;
              return Card(
                margin: const EdgeInsets.symmetric(vertical: 4),
                child: ListTile(
                  leading: const Icon(Icons.account_balance_outlined),
                  title: Text(l.label),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        [
                          if (l.bank.isNotEmpty) l.bank,
                          if (b != null) b.name,
                          '${moneyShort(l.principalCents)} à '
                              '${Pct.toInput(l.annualRatePct)} % sur ${l.years} ans',
                        ].join(' · '),
                      ),
                      const SizedBox(height: 6),
                      LinearProgressIndicator(
                        value: total == 0 ? 0 : made / total,
                        minHeight: 4,
                        borderRadius: BorderRadius.circular(2),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$made / $total échéances · fin ${Dates.monthYear(l.endDate.year, l.endDate.month)}',
                      ),
                    ],
                  ),
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        moneyShort(l.remainingAt(now)),
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      Text('${Money.format(l.math.monthlyTotalCents)}/mois'),
                    ],
                  ),
                  onTap: () => context.go('/emprunts/${l.id}'),
                ),
              );
            },
          ),
      ],
    );
  }
}
