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

/// Couleur d'un lot à louer : rouge s'il est vide, vert s'il est déjà
/// reloué, orange si son bail se termine dans le mois.
Color lettingColor(BuildContext context, LettingItem i) =>
    i.need == LettingNeed.ending
    ? AppTokens.travaux
    : i.relet
    ? AppTokens.location
    : Theme.of(context).colorScheme.error;

/// Libellé court d'un lot à louer (puce).
String lettingLabel(LettingItem i, DateTime today) {
  if (i.need == LettingNeed.ending) {
    final n = _days(today, i.endDate!);
    return n <= 0 ? 'Libre demain' : 'Libre dans $n j';
  }
  return i.relet ? 'Reloué' : 'À louer';
}

/// « À louer en priorité » : lots vides des immeubles en location et baux
/// qui se terminent dans le mois sans successeur. Masqué s'il n'y a rien.
class LettingPrioritiesCard extends ConsumerWidget {
  const LettingPrioritiesCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(lettingPrioritiesProvider);
    if (items.isEmpty) return const SizedBox.shrink();
    final tenants = ref.watch(tenantsProvider).value ?? const <Tenant>[];
    final theme = Theme.of(context);
    final today = DateUtils.dateOnly(DateTime.now());
    final urgent = items.where((i) => i.need == LettingNeed.vacant && !i.relet);
    final ending = items.where((i) => i.need == LettingNeed.ending);
    final accent = urgent.isNotEmpty
        ? theme.colorScheme.error
        : AppTokens.travaux;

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

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        margin: EdgeInsets.zero,
        color: accent.withValues(alpha: 0.06),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radius),
          side: BorderSide(color: accent, width: 1.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
              child: Row(
                children: [
                  Icon(Icons.key_off_outlined, color: accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'À louer en priorité',
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: accent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    [
                      if (urgent.isNotEmpty)
                        '${urgent.length} vide${urgent.length > 1 ? 's' : ''}',
                      if (ending.isNotEmpty)
                        '${ending.length} fin${ending.length > 1 ? 's' : ''} de bail',
                    ].join(' · '),
                    style: theme.textTheme.labelLarge?.copyWith(color: accent),
                  ),
                ],
              ),
            ),
            for (final i in items)
              ListTile(
                leading: Icon(
                  i.need == LettingNeed.ending
                      ? Icons.event_busy_outlined
                      : i.relet
                      ? Icons.event_available_outlined
                      : Icons.door_front_door_outlined,
                  color: lettingColor(context, i),
                ),
                title: Text(
                  i.lot.name == i.building.name
                      ? i.lot.name
                      : '${i.lot.name} · ${i.building.name}',
                ),
                subtitle: Text(subtitle(i)),
                trailing: StatusChip(
                  lettingLabel(i, today),
                  color: lettingColor(context, i),
                ),
                onTap: () => context.go('/lots/${i.lot.id}'),
              ),
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
  }
}
