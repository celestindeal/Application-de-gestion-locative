import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../../domain/finance/loan_math.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../financement_providers.dart';
import '../models/loan.dart';

/// Fiche d'un emprunt : chiffres clés et tableau d'amortissement.
class LoanDetailPage extends ConsumerStatefulWidget {
  const LoanDetailPage({super.key, required this.loanId});
  final String loanId;

  @override
  ConsumerState<LoanDetailPage> createState() => _LoanDetailPageState();
}

class _LoanDetailPageState extends ConsumerState<LoanDetailPage> {
  /// Tableau mensuel plutôt qu'annuel.
  bool _monthly = false;

  Future<void> _delete(Loan l) async {
    final ok = await confirmDialog(
      context,
      title: "Supprimer l'emprunt ?",
      message: '« ${l.label} » sera supprimé.',
      confirmLabel: 'Supprimer',
      destructive: true,
    );
    if (!ok) return;
    await ref.read(loanRepositoryProvider).delete(l.id);
    if (mounted) context.go('/emprunts');
  }

  @override
  Widget build(BuildContext context) {
    final l = ref.watch(loanProvider(widget.loanId));
    if (l == null) {
      return PageScaffold(
        title: 'Emprunt',
        breadcrumbs: const [('Emprunts', '/emprunts')],
        body: ref.watch(loansProvider).isLoading
            ? const Center(child: CircularProgressIndicator())
            : const EmptyState(
                icon: Icons.search_off,
                title: 'Emprunt introuvable',
              ),
      );
    }
    final building = l.buildingId == null
        ? null
        : ref.watch(buildingProvider(l.buildingId!));
    final now = DateTime.now();
    final m = l.math;
    final rows = m.schedule();
    final made = l.paymentsMadeAt(now);
    final interestTotal = rows.fold(0, (s, r) => s + r.interestCents);
    final insuranceTotal = rows.fold(0, (s, r) => s + r.insuranceCents);

    return PageScaffold(
      title: l.label,
      breadcrumbs: [
        ('Emprunts', '/emprunts'),
        if (building != null) (building.name, '/patrimoine/${building.id}'),
      ],
      actions: [
        IconButton(
          tooltip: 'Modifier',
          onPressed: () => context.go('/emprunts/${l.id}/modifier'),
          icon: const Icon(Icons.edit_outlined),
        ),
        IconButton(
          tooltip: 'Supprimer',
          onPressed: () => _delete(l),
          icon: const Icon(Icons.delete_outline),
        ),
      ],
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
        children: [
          StatGrid(
            children: [
              StatCard(
                label: 'Restant dû',
                value: moneyShort(l.remainingAt(now)),
                icon: Icons.account_balance_outlined,
                color: AppTokens.acquisition,
                caption: 'sur ${moneyShort(l.principalCents)} empruntés',
                progress: m.months == 0 ? null : made / m.months,
              ),
              StatCard(
                label: 'Mensualité',
                value: Money.format(m.monthlyTotalCents),
                icon: Icons.calendar_month_outlined,
                caption:
                    'dont assurance ${Money.format(m.monthlyInsuranceCents)}',
              ),
              StatCard(
                label: 'Coût du crédit',
                value: moneyShort(interestTotal + insuranceTotal + l.feesCents),
                icon: Icons.percent,
                caption:
                    'intérêts ${moneyShort(interestTotal)} · assurance '
                    '${moneyShort(insuranceTotal)}',
              ),
              StatCard(
                label: 'Échéances',
                value: '$made / ${m.months}',
                icon: Icons.event_repeat,
                caption: '${Dates.day(l.startDate)} → ${Dates.day(l.endDate)}',
              ),
            ],
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: "Tableau d'amortissement",
            trailing: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Par an')),
                ButtonSegment(value: true, label: Text('Par mois')),
              ],
              selected: {_monthly},
              onSelectionChanged: (v) => setState(() => _monthly = v.first),
            ),
            padding: EdgeInsets.zero,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: _monthly
                  ? _monthlyTable(l, rows, made)
                  : _yearlyTable(l, rows),
            ),
          ),
          if (l.notes.isNotEmpty) ...[
            const SizedBox(height: 12),
            SectionCard(title: 'Notes', child: Text(l.notes)),
          ],
        ],
      ),
    );
  }

  static const _columns = [
    DataColumn(label: Text('Échéances'), numeric: true),
    DataColumn(label: Text('Intérêts'), numeric: true),
    DataColumn(label: Text('Capital'), numeric: true),
    DataColumn(label: Text('Assurance'), numeric: true),
    DataColumn(label: Text('Restant dû'), numeric: true),
  ];

  Widget _yearlyTable(Loan l, List<LoanRow> rows) {
    final years = (rows.length / 12).ceil();
    return DataTable(
      columnSpacing: 20,
      columns: [
        const DataColumn(label: Text('Année')),
        ..._columns,
      ],
      rows: [
        for (var y = 1; y <= years; y++)
          () {
            final t = l.math.yearTotals(y);
            final last = rows[(y * 12).clamp(1, rows.length) - 1];
            final from = l.dueDate((y - 1) * 12 + 1);
            return DataRow(
              cells: [
                DataCell(Text('$y (${from.year})')),
                DataCell(Text(Money.format(t.payments))),
                DataCell(Text(Money.format(t.interest))),
                DataCell(Text(Money.format(t.principal))),
                DataCell(Text(Money.format(t.insurance))),
                DataCell(Text(Money.format(last.remainingCents))),
              ],
            );
          }(),
      ],
    );
  }

  Widget _monthlyTable(Loan l, List<LoanRow> rows, int made) => DataTable(
    columnSpacing: 20,
    columns: [
      const DataColumn(label: Text('Date')),
      ..._columns,
    ],
    rows: [
      for (final r in rows)
        DataRow(
          selected: r.month == made,
          cells: [
            DataCell(Text(Dates.day(l.dueDate(r.month)))),
            DataCell(Text(Money.format(r.totalCents))),
            DataCell(Text(Money.format(r.interestCents))),
            DataCell(Text(Money.format(r.principalCents))),
            DataCell(Text(Money.format(r.insuranceCents))),
            DataCell(Text(Money.format(r.remainingCents))),
          ],
        ),
    ],
  );
}
