import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import 'models/opportunity.dart';
import 'models/search_mandate.dart';
import 'models/simulation.dart';

final searchRepositoryProvider = typedRepository(searchMandateType);
final opportunityRepositoryProvider = typedRepository(opportunityType);
final simulationRepositoryProvider = typedRepository(simulationType);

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

final simulationsProvider = StreamProvider<List<Simulation>>(
  (ref) => ref
      .watch(simulationRepositoryProvider)
      .watchAll()
      .map((l) => l..sort((a, b) => b.updatedAt.compareTo(a.updatedAt))),
);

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

final simulationsOfBuildingProvider = Provider.family<List<Simulation>, String>(
  (ref, id) => (ref.watch(simulationsProvider).value ?? const <Simulation>[])
      .where((s) => s.buildingId == id)
      .toList(),
);
