import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../societes/societes_providers.dart';
import 'models/building.dart';
import 'models/property.dart';

final buildingRepositoryProvider = typedRepository(buildingType);
final propertyRepositoryProvider = typedRepository(propertyType);

final buildingsProvider = StreamProvider<List<Building>>(
  (ref) => ref
      .watch(buildingRepositoryProvider)
      .watchAll()
      .map(
        (l) => l
          ..sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          ),
      ),
);

/// Tous les lots (historiquement « biens »).
final propertiesProvider = StreamProvider<List<Property>>(
  (ref) => ref
      .watch(propertyRepositoryProvider)
      .watchAll()
      .map(
        (l) => l
          ..sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          ),
      ),
);

/// Immeubles du patrimoine : tous sauf les projets en cours
/// ([Building.isProject], affichés dans Prospection).
final portfolioBuildingsProvider = Provider<AsyncValue<List<Building>>>(
  (ref) => ref
      .watch(buildingsProvider)
      .whenData((l) => l.where((b) => !b.isProject).toList()),
);

/// Immeubles en projet (piste en prospection ou en cours d'achat).
final projectBuildingsProvider = Provider<List<Building>>(
  (ref) => (ref.watch(buildingsProvider).value ?? const <Building>[])
      .where((b) => b.isProject)
      .toList(),
);

// ---- Périmètre (société sélectionnée) --------------------------------------

/// Immeubles du patrimoine de la société sélectionnée (tous si aucune).
/// Les projets n'y figurent pas.
final scopedBuildingsProvider = Provider<AsyncValue<List<Building>>>((ref) {
  final scope = ref.watch(scopeProvider);
  return ref
      .watch(portfolioBuildingsProvider)
      .whenData(
        (l) =>
            scope == null ? l : l.where((b) => b.companyId == scope).toList(),
      );
});

/// Identifiants des lots du périmètre (null = pas de filtre). Les lots des
/// projets en sont exclus.
final scopedPropertyIdsProvider = Provider<Set<String>?>((ref) {
  final scope = ref.watch(scopeProvider);
  final all = ref.watch(buildingsProvider).value ?? const <Building>[];
  if (scope == null && !all.any((b) => b.isProject)) return null;
  final buildings = all
      .where((b) => !b.isProject && (scope == null || b.companyId == scope))
      .map((b) => b.id)
      .toSet();
  return (ref.watch(propertiesProvider).value ?? const <Property>[])
      .where(
        (p) =>
            buildings.contains(p.buildingId) ||
            // Lot pas encore rangé dans un immeuble (migration en cours).
            (scope == null && p.buildingId == null),
      )
      .map((p) => p.id)
      .toSet();
});

final scopedPropertiesProvider = Provider<AsyncValue<List<Property>>>((ref) {
  final ids = ref.watch(scopedPropertyIdsProvider);
  return ref
      .watch(propertiesProvider)
      .whenData(
        (l) => ids == null ? l : l.where((p) => ids.contains(p.id)).toList(),
      );
});

// ---- Par immeuble ---------------------------------------------------------

final buildingProvider = Provider.family<Building?, String>(
  (ref, id) => (ref.watch(buildingsProvider).value ?? const <Building>[])
      .where((b) => b.id == id)
      .firstOrNull,
);

/// Lecture directe en base, pour une fiche ouverte juste après
/// l'enregistrement (avant que [buildingsProvider] ne soit rafraîchi).
final buildingLookupProvider = FutureProvider.family<Building?, String>(
  (ref, id) => ref.watch(buildingRepositoryProvider).getById(id),
);

final lotsOfBuildingProvider = Provider.family<List<Property>, String>(
  (ref, id) => (ref.watch(propertiesProvider).value ?? const <Property>[])
      .where((p) => p.buildingId == id)
      .toList(),
);
