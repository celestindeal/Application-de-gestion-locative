import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../patrimoine/models/building.dart';
import '../patrimoine/models/property.dart';
import '../patrimoine/patrimoine_providers.dart';
import 'location_providers.dart';
import 'models/lease.dart';

/// Pourquoi un lot est à (re)louer en priorité.
enum LettingNeed {
  /// Vide aujourd'hui, dans un immeuble « En location ».
  vacant,

  /// Occupé, mais le bail se termine bientôt (dédit reçu) et aucun bail
  /// n'est encore signé pour la suite.
  ending,
}

/// Un lot à louer en priorité, avec de quoi l'expliquer.
class LettingItem {
  const LettingItem({
    required this.need,
    required this.lot,
    required this.building,
    this.lease,
    this.next,
  });

  final LettingNeed need;
  final Property lot;
  final Building building;

  /// [LettingNeed.vacant] : dernier bail terminé (null : jamais loué).
  /// [LettingNeed.ending] : bail en cours qui se termine.
  final Lease? lease;

  /// Bail déjà signé qui démarrera plus tard (lot vide mais reloué).
  final Lease? next;

  /// Date de fin du bail (dernier jour d'occupation).
  DateTime? get endDate => lease?.endDate;

  /// Vide mais déjà reloué : moins urgent.
  bool get relet => next != null;
}

/// Fenêtre d'alerte avant la fin d'un bail : le dernier mois.
DateTime endingSoonLimit(DateTime today) =>
    DateTime(today.year, today.month + 1, today.day);

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// Lots à louer en priorité parmi [buildings] : les lots vides des immeubles
/// « En location » (l'étape dit qu'on veut les louer, les baux disent s'ils
/// sont occupés), puis ceux dont le bail se termine dans le mois sans
/// successeur signé. Les immeubles en travaux, vendus ou en projet sont
/// ignorés. Tri : vides non reloués (les plus anciens d'abord), vides déjà
/// reloués, puis fins de bail les plus proches.
List<LettingItem> lettingPriorities({
  required List<Building> buildings,
  required List<Property> lots,
  required List<Lease> leases,
  required DateTime today,
}) {
  final day = _day(today);
  final limit = endingSoonLimit(day);
  final byId = {
    for (final b in buildings)
      if (b.status == BuildingStatus.location) b.id: b,
  };
  final items = <LettingItem>[];
  for (final lot in lots) {
    final b = byId[lot.buildingId];
    if (b == null) continue;
    final own = leases.where((l) => l.propertyId == lot.id).toList();
    final active = own.where((l) => l.isActiveOn(day)).toList();
    final upcoming = own.where((l) => _day(l.startDate).isAfter(day)).toList()
      ..sort((a, c) => a.startDate.compareTo(c.startDate));
    final next = upcoming.firstOrNull;
    if (active.isEmpty) {
      final ended =
          own
              .where((l) => l.endDate != null && _day(l.endDate!).isBefore(day))
              .toList()
            ..sort((a, c) => c.endDate!.compareTo(a.endDate!));
      items.add(
        LettingItem(
          need: LettingNeed.vacant,
          lot: lot,
          building: b,
          lease: ended.firstOrNull,
          next: next,
        ),
      );
      continue;
    }
    // Plusieurs baux en cours (colocation à baux séparés) : le lot se libère
    // quand le dernier se termine.
    if (active.any((l) => l.endDate == null) || next != null) continue;
    active.sort((a, c) => c.endDate!.compareTo(a.endDate!));
    final last = active.first;
    if (_day(last.endDate!).isAfter(limit)) continue;
    items.add(
      LettingItem(need: LettingNeed.ending, lot: lot, building: b, lease: last),
    );
  }
  int rank(LettingItem i) => switch (i) {
    LettingItem(need: LettingNeed.vacant, relet: false) => 0,
    LettingItem(need: LettingNeed.vacant) => 1,
    _ => 2,
  };
  final far = DateTime(1900);
  items.sort((a, c) {
    final r = rank(a).compareTo(rank(c));
    if (r != 0) return r;
    return (a.endDate ?? far).compareTo(c.endDate ?? far);
  });
  return items;
}

/// Lots à louer en priorité du périmètre (société choisie), aujourd'hui.
final lettingPrioritiesProvider = Provider<List<LettingItem>>((ref) {
  return lettingPriorities(
    buildings: ref.watch(scopedBuildingsProvider).value ?? const <Building>[],
    lots: ref.watch(propertiesProvider).value ?? const <Property>[],
    leases: ref.watch(leasesProvider).value ?? const <Lease>[],
    today: DateTime.now(),
  );
});
