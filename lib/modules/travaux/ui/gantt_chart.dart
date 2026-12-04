import 'package:flutter/material.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../models/work_task.dart';

/// Diagramme de Gantt des tâches datées : une barre par tâche, remplie
/// selon l'avancement, rouge si en retard ; trait vertical = aujourd'hui.
class GanttChart extends StatelessWidget {
  const GanttChart({super.key, required this.tasks, required this.onTap});

  /// Tâches ayant une date de début et de fin.
  final List<WorkTask> tasks;
  final ValueChanged<WorkTask> onTap;

  static const _labelWidth = 190.0;
  static const _rowHeight = 40.0;
  static const _headerHeight = 28.0;

  static int _days(DateTime a, DateTime b) =>
      (DateUtils.dateOnly(b).difference(DateUtils.dateOnly(a)).inHours / 24)
          .round();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = DateUtils.dateOnly(DateTime.now());
    var start = tasks
        .map((t) => t.startDate!)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    var end = tasks
        .map((t) => t.endDate!)
        .reduce((a, b) => a.isAfter(b) ? a : b);
    // Marge de quelques jours, et aujourd'hui visible s'il est proche.
    start = DateUtils.addDaysToDate(DateUtils.dateOnly(start), -2);
    end = DateUtils.addDaysToDate(DateUtils.dateOnly(end), 3);
    final totalDays = _days(start, end) + 1;

    return LayoutBuilder(
      builder: (context, c) {
        final available = c.maxWidth - _labelWidth;
        final dayWidth = (available / totalDays).clamp(6.0, 40.0);
        final width = _labelWidth + dayWidth * totalDays;
        double x(DateTime d) => _labelWidth + _days(start, d) * dayWidth;

        final months = <DateTime>[];
        for (
          var m = DateTime(start.year, start.month);
          !m.isAfter(end);
          m = DateTime(m.year, m.month + 1)
        ) {
          months.add(m);
        }

        final chart = SizedBox(
          width: width,
          height: _headerHeight + tasks.length * _rowHeight,
          child: Stack(
            children: [
              // Mois en en-tête, et séparateurs.
              for (final m in months)
                Positioned(
                  left: m.isBefore(start) ? _labelWidth : x(m),
                  top: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.only(left: 4, top: 4),
                    decoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(color: theme.dividerColor),
                      ),
                    ),
                    child: Text(
                      Dates.monthYear(m.year, m.month),
                      style: theme.textTheme.labelSmall,
                    ),
                  ),
                ),
              for (var i = 0; i < tasks.length; i++)
                ..._row(context, tasks[i], i, x, dayWidth, now),
              if (!now.isBefore(start) && !now.isAfter(end))
                Positioned(
                  left: x(now) + dayWidth / 2,
                  top: _headerHeight - 4,
                  bottom: 0,
                  child: Container(width: 2, color: theme.colorScheme.error),
                ),
            ],
          ),
        );
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: chart,
        );
      },
    );
  }

  List<Widget> _row(
    BuildContext context,
    WorkTask t,
    int i,
    double Function(DateTime) x,
    double dayWidth,
    DateTime now,
  ) {
    final theme = Theme.of(context);
    final top = _headerHeight + i * _rowHeight;
    final left = x(t.startDate!);
    final barWidth = (_days(t.startDate!, t.endDate!) + 1) * dayWidth;
    final color = t.done
        ? AppTokens.location
        : t.isLateAt(now)
        ? theme.colorScheme.error
        : AppTokens.travaux;
    return [
      Positioned(
        left: 0,
        width: _labelWidth - 8,
        top: top,
        height: _rowHeight,
        child: InkWell(
          onTap: () => onTap(t),
          child: Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium,
                ),
                if (t.trade.isNotEmpty)
                  Text(
                    t.trade,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      Positioned(
        left: left,
        width: barWidth,
        top: top + 9,
        height: _rowHeight - 18,
        child: Tooltip(
          message:
              '${t.name}\n${Dates.day(t.startDate!)} → ${Dates.day(t.endDate!)}'
              ' · ${t.progress} %',
          child: InkWell(
            onTap: () => onTap(t),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: color.withValues(alpha: 0.25)),
                  FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: t.progress / 100,
                    child: ColoredBox(color: color),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ];
  }
}
