import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import 'models/acquisition.dart';

final acquisitionRepositoryProvider = typedRepository(acquisitionType);

final acquisitionsProvider = StreamProvider<List<Acquisition>>(
  (ref) => ref
      .watch(acquisitionRepositoryProvider)
      .watchAll()
      .map((l) => l..sort((a, b) => b.createdAt.compareTo(a.createdAt))),
);

/// Suivi d'achat d'un immeuble (un seul par immeuble).
final acquisitionOfBuildingProvider = Provider.family<Acquisition?, String>(
  (ref, id) => (ref.watch(acquisitionsProvider).value ?? const <Acquisition>[])
      .where((a) => a.buildingId == id)
      .firstOrNull,
);

final acquisitionProvider = Provider.family<Acquisition?, String>(
  (ref, id) => (ref.watch(acquisitionsProvider).value ?? const <Acquisition>[])
      .where((a) => a.id == id)
      .firstOrNull,
);
