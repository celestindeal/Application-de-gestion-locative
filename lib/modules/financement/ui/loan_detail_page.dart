import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../../domain/finance/loan_math.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../financement_providers.dart';
import '../models/loan.dart';
import '../../taches/models/project_note.dart';
import '../../taches/ui/notes_section.dart';
import 'loan_operations_section.dart';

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
            ? const AppLoading()
            : const EmptyState(
                icon: AppIcons.notFound,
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
          icon: const Icon(AppIcons.edit),
        ),
        IconButton(
          tooltip: 'Supprimer',
          onPressed: () => _delete(l),
          icon: const Icon(AppIcons.delete),
        ),
      ],
      children: [
        MetricsLine([
          Metric(
            'Restant dû',
            moneyShort(l.remainingAt(now)),
            caption: 'sur ${moneyShort(l.principalCents)} empruntés',
          ),
          Metric(
            'Mensualité',
            Money.format(m.monthlyTotalCents),
            caption: 'dont assurance ${Money.format(m.monthlyInsuranceCents)}',
          ),
          Metric(
            'Coût du crédit',
            moneyShort(interestTotal + insuranceTotal + l.feesCents),
            caption:
                'intérêts ${moneyShort(interestTotal)} · assurance '
                '${moneyShort(insuranceTotal)}',
          ),
          Metric(
            'Échéances',
            '$made / ${m.months}',
            caption: '${Dates.day(l.startDate)} → ${Dates.day(l.endDate)}',
          ),
        ]),
        if (l.notes.isNotEmpty)
          AppSection(
            title: 'Remarques',
            child: Text(l.notes, style: context.text.bodyMedium),
          ),
        NotesSection(
          NoteTarget.of(NoteSubject.emprunt, l.id, buildingId: l.buildingId),
        ),
        LoanOperationsSection(loan: l),
        AppSection(
          title: "Tableau d'amortissement",
          trailing: AppSegments<bool>(
            value: _monthly,
            items: const {false: 'Par an', true: 'Par mois'},
            onChanged: (v) => setState(() => _monthly = v),
          ),
          child: Padding(
            padding: const EdgeInsets.only(top: AppSpace.s),
            child: _monthly
                ? _monthlyTable(l, rows, made)
                : _yearlyTable(l, rows),
          ),
        ),
      ],
    );
  }

  static const _columns = [
    'Échéances',
    'Intérêts',
    'Capital',
    'Assurance',
    'Restant dû',
  ];

  Widget _yearlyTable(Loan l, List<LoanRow> rows) {
    final years = (rows.length / 12).ceil();
    return AppDataTable(
      columns: const ['Année', ..._columns],
      rows: [
        for (var y = 1; y <= years; y++)
          () {
            final t = l.math.yearTotals(y);
            final last = rows[(y * 12).clamp(1, rows.length) - 1];
            final from = l.dueDate((y - 1) * 12 + 1);
            return [
              AppCell('$y (${from.year})'),
              AppCell(Money.format(t.payments)),
              AppCell(Money.format(t.interest)),
              AppCell(Money.format(t.principal)),
              AppCell(Money.format(t.insurance)),
              AppCell(Money.format(last.remainingCents)),
            ];
          }(),
      ],
    );
  }

  Widget _monthlyTable(Loan l, List<LoanRow> rows, int made) => AppDataTable(
    columns: const ['Date', ..._columns],
    selected: made - 1,
    rows: [
      for (final r in rows)
        [
          AppCell(Dates.day(l.dueDate(r.month))),
          AppCell(Money.format(r.totalCents)),
          AppCell(Money.format(r.interestCents)),
          AppCell(Money.format(r.principalCents)),
          AppCell(Money.format(r.insuranceCents)),
          AppCell(Money.format(r.remainingCents)),
        ],
    ],
  );
}
