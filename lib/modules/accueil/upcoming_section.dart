import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/ui/ui.dart';
import '../taches/follow_up.dart';
import '../taches/logic/task_items.dart';
import '../taches/ui/tasks_page.dart';

/// « À suivre » : tâches en retard ou des 7 prochains jours, jalons d'achat,
/// chantiers, factures à payer. Les loyers et les lots à louer ont leurs
/// propres sections ; la liste complète est dans *Tâches et notes*.
final upcomingItemsProvider = Provider.autoDispose<List<TaskItem>>((ref) {
  final limit = DateUtils.addDaysToDate(DateUtils.dateOnly(DateTime.now()), 7);
  return [
    for (final t in ref.watch(ownTasksProvider))
      if (t.date != null && !t.date!.isAfter(limit)) t,
    ...ref.watch(followUpProvider(7)),
  ]..sort(TaskItem.byDate);
});

/// Section « À suivre ». Masquée s'il n'y a rien.
class UpcomingSection extends ConsumerWidget {
  const UpcomingSection({super.key});

  static const _maxItems = 8;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(upcomingItemsProvider);
    if (items.isEmpty) return const SizedBox.shrink();
    return AppSection(
      title: 'À suivre',
      action: TextButton(
        onPressed: () => context.go('/taches'),
        child: const Text('Toutes les tâches'),
      ),
      child: Column(
        children: [
          for (final (i, t) in items.take(_maxItems).indexed)
            TaskRow(t, first: i == 0),
        ],
      ),
    );
  }
}
