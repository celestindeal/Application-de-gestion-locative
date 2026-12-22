import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../letting.dart';
import '../location_providers.dart';
import '../models/tenant.dart';

/// Jours calendaires de [from] à [to].
int _days(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// Un lot à louer : rouge s'il est vide, vert s'il est déjà reloué, orange si
/// son bail se termine dans le mois.
AppTone lettingTone(LettingItem i) => i.need == LettingNeed.ending
    ? AppTone.warn
    : i.relet
    ? AppTone.ok
    : AppTone.bad;

/// Libellé court d'un lot à louer.
String lettingLabel(LettingItem i, DateTime today) {
  if (i.need == LettingNeed.ending) {
    final n = _days(today, i.endDate!);
    return n <= 0 ? 'Libre demain' : 'Libre dans $n j';
  }
  return i.relet ? 'Reloué' : 'À louer';
}

/// « À louer en priorité » : lots vides des immeubles en location et baux
/// qui se terminent dans le mois sans successeur. Masqué s'il n'y a rien.
class LettingPrioritiesSection extends ConsumerWidget {
  const LettingPrioritiesSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(lettingPrioritiesProvider);
    if (items.isEmpty) return const SizedBox.shrink();
    final tenants = ref.watch(tenantsProvider).value ?? const <Tenant>[];
    final today = DateUtils.dateOnly(DateTime.now());

    String names(LettingItem i) => (i.lease?.tenantIds ?? const <String>[])
        .map((id) => tenants.where((t) => t.id == id).firstOrNull?.displayName)
        .whereType<String>()
        .join(', ');

    String subtitle(LettingItem i) {
      if (i.need == LettingNeed.ending) {
        final who = names(i);
        return 'Bail terminé le ${Dates.day(i.endDate!)}'
            '${who.isEmpty ? '' : ' · $who'}';
      }
      final since = i.endDate == null
          ? 'Vide, jamais loué'
          : 'Vide depuis le ${Dates.day(DateUtils.addDaysToDate(i.endDate!, 1))}'
                ' (${_days(i.endDate!, today)} j)';
      return i.relet
          ? '$since · reloué à partir du ${Dates.day(i.next!.startDate)}'
          : since;
    }

    return AppSection(
      title: 'À louer en priorité',
      child: Column(
        children: [
          for (final (n, i) in items.indexed)
            AppListRow(
              first: n == 0,
              title: i.lot.name == i.building.name
                  ? i.lot.name
                  : '${i.lot.name} · ${i.building.name}',
              subtitle: subtitle(i),
              trailing: StatusText(
                lettingLabel(i, today),
                tone: lettingTone(i),
              ),
              onTap: () => context.go('/lots/${i.lot.id}'),
            ),
        ],
      ),
    );
  }
}
