import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../patrimoine/models/building.dart';
import '../patrimoine/patrimoine_providers.dart';
import 'models/opportunity.dart';
import 'models/project_note.dart';
import 'models/search_mandate.dart';
import 'models/simulation.dart';
import 'models/visit_sheet.dart';

final searchRepositoryProvider = typedRepository(searchMandateType);
final opportunityRepositoryProvider = typedRepository(opportunityType);
final simulationRepositoryProvider = typedRepository(simulationType);
final projectNoteRepositoryProvider = typedRepository(projectNoteType);
final visitSheetRepositoryProvider = typedRepository(visitSheetType);

final searchesProvider = StreamProvider<List<SearchMandate>>(
  (ref) => ref
      .watch(searchRepositoryProvider)
      .watchAll()
      .map((l) => l..sort((a, b) => b.createdAt.compareTo(a.createdAt))),
);

/// Pistes, les plus récemment déplacées en premier.
final opportunitiesProvider = StreamProvider<List<Opportunity>>(
  (ref) => ref
      .watch(opportunityRepositoryProvider)
      .watchAll()
      .map(
        (l) =>
            l..sort((a, b) => b.statusChangedAt.compareTo(a.statusChangedAt)),
      ),
);

/// Pistes à lister : sans celles dont le projet n'existe plus (l'immeuble a
/// été supprimé, il n'y a rien à ouvrir). Masquées et non effacées : pendant
/// une synchronisation, une piste peut arriver avant son immeuble.
final listedOpportunitiesProvider = Provider<AsyncValue<List<Opportunity>>>((
  ref,
) {
  final opportunities = ref.watch(opportunitiesProvider);
  final buildings = ref.watch(buildingsProvider);
  if (buildings.isLoading && !buildings.hasValue) return const AsyncLoading();
  final ids = {for (final b in buildings.value ?? const <Building>[]) b.id};
  return opportunities.whenData(
    (l) => l
        .where(
          (o) => (o.buildingId ?? '').isEmpty || ids.contains(o.buildingId),
        )
        .toList(),
  );
});

final simulationsProvider = StreamProvider<List<Simulation>>(
  (ref) => ref
      .watch(simulationRepositoryProvider)
      .watchAll()
      .map((l) => l..sort((a, b) => b.updatedAt.compareTo(a.updatedAt))),
);

// ---- Projets abandonnés ----------------------------------------------------
//
// Rien n'est supprimé : une piste abandonnée peut être reprise. Mais tout ce
// qui en dépend (simulations, emprunts, achat, travaux) disparaît des listes
// générales et ne se voit plus que sur la fiche du projet.

/// Immeubles des projets abandonnés.
final abandonedBuildingIdsProvider = Provider<Set<String>>((ref) {
  final abandoned = {
    for (final o
        in ref.watch(opportunitiesProvider).value ?? const <Opportunity>[])
      if (o.status == OpportunityStatus.abandonne) o.buildingId,
  };
  return {
    for (final b in ref.watch(buildingsProvider).value ?? const <Building>[])
      if (b.isProject && abandoned.contains(b.id)) b.id,
  };
});

/// Immeubles en projet (piste en prospection ou en cours d'achat), sans les
/// projets abandonnés.
final projectBuildingsProvider = Provider<List<Building>>((ref) {
  final abandoned = ref.watch(abandonedBuildingIdsProvider);
  return (ref.watch(buildingsProvider).value ?? const <Building>[])
      .where((b) => b.isProject && !abandoned.contains(b.id))
      .toList();
});

/// Simulations à lister : toutes sauf celles des projets abandonnés.
final activeSimulationsProvider = Provider<AsyncValue<List<Simulation>>>((ref) {
  final abandonedBuildings = ref.watch(abandonedBuildingIdsProvider);
  final abandoned = {
    for (final o
        in ref.watch(opportunitiesProvider).value ?? const <Opportunity>[])
      if (o.status == OpportunityStatus.abandonne) o.id,
  };
  return ref
      .watch(simulationsProvider)
      .whenData(
        (l) => l
            .where(
              (s) =>
                  !abandoned.contains(s.opportunityId) &&
                  !abandonedBuildings.contains(s.buildingId),
            )
            .toList(),
      );
});

final opportunityProvider = Provider.family<Opportunity?, String>(
  (ref, id) => (ref.watch(opportunitiesProvider).value ?? const <Opportunity>[])
      .where((o) => o.id == id)
      .firstOrNull,
);

final simulationsOfOpportunityProvider =
    Provider.family<List<Simulation>, String>(
      (ref, id) =>
          (ref.watch(simulationsProvider).value ?? const <Simulation>[])
              .where((s) => s.opportunityId == id)
              .toList(),
    );

/// Scénarios d'un immeuble, le scénario retenu en premier.
final simulationsOfBuildingProvider = Provider.family<List<Simulation>, String>(
  (ref, id) => mainFirst(
    (ref.watch(simulationsProvider).value ?? const <Simulation>[])
        .where((s) => s.buildingId == id)
        .toList(),
    (ref.watch(opportunitiesProvider).value ?? const <Opportunity>[])
        .where((o) => o.buildingId == id)
        .firstOrNull
        ?.mainSimulationId,
  ),
);

// ---- Carnet et grille de visite --------------------------------------------

/// Notes, les plus récentes en premier.
final projectNotesProvider = StreamProvider<List<ProjectNote>>(
  (ref) => ref
      .watch(projectNoteRepositoryProvider)
      .watchAll()
      .map((l) => l..sort(ProjectNote.newestFirst)),
);

/// Notes à lister hors d'une fiche : sans celles des projets abandonnés.
final activeNotesProvider = Provider<List<ProjectNote>>((ref) {
  final abandoned = ref.watch(abandonedBuildingIdsProvider);
  return (ref.watch(projectNotesProvider).value ?? const <ProjectNote>[])
      .where((n) => !abandoned.contains(n.buildingId))
      .toList();
});

final notesOfBuildingProvider = Provider.family<List<ProjectNote>, String>(
  (ref, id) => (ref.watch(projectNotesProvider).value ?? const <ProjectNote>[])
      .where((n) => n.buildingId == id)
      .toList(),
);

final visitSheetsProvider = StreamProvider<List<VisitSheet>>(
  (ref) => ref.watch(visitSheetRepositoryProvider).watchAll(),
);

final visitSheetProvider = Provider.family<VisitSheet?, String>(
  (ref, id) => (ref.watch(visitSheetsProvider).value ?? const <VisitSheet>[])
      .where((s) => s.id == id)
      .firstOrNull,
);
