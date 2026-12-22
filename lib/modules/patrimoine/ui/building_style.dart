import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/ui/ui.dart';
import '../../location/models/lease.dart';
import '../models/building.dart';
import '../models/property.dart';

extension BuildingStatusStyle on BuildingStatus {
  AppTone get tone => switch (this) {
    BuildingStatus.travaux => AppTone.warn,
    BuildingStatus.location => AppTone.ok,
    _ => AppTone.neutral,
  };
}

/// Adresse de la fiche d'un immeuble : page du projet tant qu'il est en
/// prospection ou en cours d'achat, fiche du patrimoine ensuite.
/// [tab] : libellé d'onglet en minuscules (`achat`, `travaux`…).
String buildingPath(Building b, {String? tab}) =>
    buildingPathOf(b.id, project: b.isProject, tab: tab);

String buildingPathOf(String id, {required bool project, String? tab}) {
  final base = project ? '/prospection/projets/$id' : '/patrimoine/$id';
  return tab == null ? base : '$base?onglet=${Uri.encodeQueryComponent(tab)}';
}

/// Redirige vers [location] après l'affichage, seulement si cette page est
/// au premier plan : une page parente construite sous un formulaire (route
/// imbriquée) ne doit pas l'emporter sur lui.
void redirectIfOnTop(BuildContext context, String location) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!context.mounted) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    context.go(location);
  });
}

/// Étapes de la frise (« Vendu » n'y figure pas : c'est une sortie).
const lifecycleStatuses = [
  BuildingStatus.prospection,
  BuildingStatus.acquisition,
  BuildingStatus.travaux,
  BuildingStatus.location,
];

List<String> get lifecycleSteps => [for (final s in lifecycleStatuses) s.label];

int lifecycleIndex(BuildingStatus s) =>
    s == BuildingStatus.vendu ? lifecycleStatuses.length : s.index;

IconData propertyIcon(PropertyType type) => switch (type) {
  PropertyType.maison => AppIcons.house,
  PropertyType.parking => AppIcons.parking,
  PropertyType.localCommercial => AppIcons.shop,
  PropertyType.immeuble => AppIcons.building,
  _ => AppIcons.lot,
};

String surfaceLabel(double? surface) => surface == null
    ? ''
    : '${surface.toStringAsFixed(surface % 1 == 0 ? 0 : 1).replaceAll('.', ',')} m²';

/// Chiffres d'un ensemble de lots (un immeuble, une société, tout).
class OccupancyStats {
  OccupancyStats(List<Property> lots, List<Lease> leases) {
    final ids = lots.map((l) => l.id).toSet();
    final active = leases.where(
      (l) => ids.contains(l.propertyId) && l.isActive,
    );
    lotCount = lots.length;
    occupied = active.map((l) => l.propertyId).toSet().length;
    monthlyRentCents = active.fold(0, (s, l) => s + l.rentCents);
    monthlyTotalCents = active.fold(0, (s, l) => s + l.totalCents);
  }

  late final int lotCount;
  late final int occupied;

  /// Loyers hors charges des baux en cours, par mois.
  late final int monthlyRentCents;

  /// Loyers charges comprises, par mois.
  late final int monthlyTotalCents;

  double get occupancy => lotCount == 0 ? 0 : occupied / lotCount;
  String get occupancyLabel =>
      lotCount == 0 ? '—' : '${(occupancy * 100).round()} %';
}
