import 'dart:math';

import 'package:flutter/widgets.dart' show IconData;

import '../../../core/format.dart';
import '../../location/models/lease.dart';
import '../../location/models/rent_payment.dart';
import '../models/project_note.dart';

/// Domaine d'une tâche ou d'une note : le filtre de l'onglet.
enum TaskDomain {
  prospection('Prospection'),
  location('Location'),
  travaux('Travaux'),
  patrimoine('Immeubles'),
  finances('Finances'),
  general('Général');

  const TaskDomain(this.label);
  final String label;
}

/// Quand s'en occuper. L'ordre est celui de l'écran : une tâche sans date
/// passe avant celles qui peuvent attendre.
enum TaskGroup {
  enRetard('En retard'),
  bientot('Dans les 7 jours'),
  sansDate('Sans date'),
  plusTard('Plus tard');

  const TaskGroup(this.label);
  final String label;

  static TaskGroup of(DateTime? date, DateTime today) {
    if (date == null) return sansDate;
    final day = DateTime(date.year, date.month, date.day);
    if (day.isBefore(DateTime(today.year, today.month, today.day))) {
      return enRetard;
    }
    final soon = DateTime(today.year, today.month, today.day + 7);
    return day.isAfter(soon) ? plusTard : bientot;
  }
}

/// Une ligne de l'onglet *À faire* : une tâche écrite par l'utilisateur
/// ([note]), ou un suivi que l'application déduit de ses données (loyer à
/// encaisser, chantier en retard, facture à payer…), qui disparaît une fois
/// traité sur sa fiche.
class TaskItem {
  const TaskItem({
    required this.title,
    required this.subtitle,
    required this.domain,
    required this.route,
    this.icon,
    this.date,
    this.late = false,
    this.note,
  });
  final IconData? icon;
  final String title;
  final String subtitle;
  final TaskDomain domain;
  final String route;
  final DateTime? date;
  final bool late;
  final ProjectNote? note;

  /// La plus proche d'abord ; sans date, à la fin. À date égale, les tâches
  /// de l'utilisateur passent devant.
  static int byDate(TaskItem a, TaskItem b) {
    final far = DateTime(9999);
    final d = (a.date ?? far).compareTo(b.date ?? far);
    if (d != 0) return d;
    return (a.note == null ? 1 : 0).compareTo(b.note == null ? 1 : 0);
  }
}

/// Répartit les lignes par urgence, sans les groupes vides.
Map<TaskGroup, List<TaskItem>> groupTasks(
  Iterable<TaskItem> items,
  DateTime today,
) {
  final sorted = items.toList()..sort(TaskItem.byDate);
  return {
    for (final g in TaskGroup.values)
      if (sorted.where((i) => TaskGroup.of(i.date, today) == g).toList()
          case final rows when rows.isNotEmpty)
        g: rows,
  };
}

/// Loyer dont l'échéance est passée, en tout ou partie.
typedef LateRent = ({
  Lease lease,
  int year,
  int month,
  DateTime dueDate,
  int remainingCents,
});

/// Loyers à encaisser : ceux du mois en cours dont l'échéance est passée, et
/// ceux du mois précédent. Celui du mois précédent ne compte que si le bail a
/// déjà un paiement enregistré : sinon, on commence à peine à le suivre ici.
List<LateRent> lateRents({
  required List<Lease> leases,
  required List<RentPayment> payments,
  required DateTime today,
}) {
  final day = DateTime(today.year, today.month, today.day);
  final out = <LateRent>[];
  for (final back in const [1, 0]) {
    final m = DateTime(day.year, day.month - back);
    for (final l in leases) {
      if (!l.coversMonth(m.year, m.month)) continue;
      final own = payments.where((p) => p.leaseId == l.id);
      if (back > 0 && !own.any((p) => !DateTime(p.year, p.month).isAfter(m))) {
        continue;
      }
      final paid = own
          .where((p) => p.year == m.year && p.month == m.month)
          .firstOrNull;
      final remaining =
          paid?.remainingCents ?? l.totalForMonth(m.year, m.month);
      if (remaining <= 0) continue;
      final last = Dates.lastDayOfMonth(m.year, m.month).day;
      final usual = DateTime(m.year, m.month, min(max(l.dueDay, 1), last));
      final start = l.periodStart(m.year, m.month);
      final due = usual.isBefore(start) ? start : usual;
      if (!due.isBefore(day)) continue;
      out.add((
        lease: l,
        year: m.year,
        month: m.month,
        dueDate: due,
        remainingCents: remaining,
      ));
    }
  }
  return out;
}
