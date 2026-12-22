import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sembast/sembast.dart';

import '../core/env.dart';
import '../modules/entities.dart';
import '../modules/parametres/models/landlord_settings.dart';
import 'backup_service.dart';
import 'entity.dart';
import 'entity_type.dart';
import 'files/file_store.dart';
import 'files/file_store_factory.dart';
import 'settings_repository.dart';
import 'sync/sync_config.dart';
import 'sync/sync_queue.dart';
import 'sync/sync_remote.dart';
import 'sync/sync_service.dart';
import 'sync/synced_repository.dart';

/// Fourni dans main() via `overrideWithValue`.
final databaseProvider = Provider<Database>(
  (ref) => throw UnimplementedError('databaseProvider non initialisé'),
);

// ---- Repositories ---------------------------------------------------------
// Base locale (IndexedDB) + file d'attente de synchronisation avec le serveur
// de la Raspberry Pi (voir docs/SERVEUR.md). Les écrans ne voient que
// l'interface Repository, via les providers typés de chaque module
// (ex. `buildingRepositoryProvider`).

final syncQueueProvider = Provider<SyncQueue>(
  (ref) => SyncQueue(ref.watch(databaseProvider)),
);

/// Repository d'un type d'entité déclaré dans `lib/modules/entities.dart`.
final repositoryProvider =
    Provider.family<SyncedRepository<Entity>, EntityType<Entity>>(
      (ref, type) => type.createRepository(
        ref.watch(databaseProvider),
        ref.watch(syncQueueProvider),
      ),
    );

/// Raccourci typé : `final xRepositoryProvider = typedRepository(xType);`.
Provider<SyncedRepository<T>> typedRepository<T extends Entity>(
  EntityType<T> type,
) => Provider<SyncedRepository<T>>(
  (ref) => ref.watch(repositoryProvider(type)) as SyncedRepository<T>,
);

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => SettingsRepository(
    ref.watch(databaseProvider),
    ref.watch(syncQueueProvider),
  ),
);

final settingsProvider = StreamProvider<LandlordSettings>(
  (ref) => ref.watch(settingsRepositoryProvider).watch(),
);

final backupServiceProvider = Provider<BackupService>(
  (ref) => BackupService(
    repositories: {
      for (final t in allEntityTypes) t: ref.watch(repositoryProvider(t)),
    },
    settings: ref.watch(settingsRepositoryProvider),
  ),
);

// ---- Synchronisation ------------------------------------------------------

final syncConfigRepositoryProvider = Provider<SyncConfigRepository>(
  (ref) => SyncConfigRepository(ref.watch(databaseProvider)),
);

final syncServiceProvider = Provider<SyncService>((ref) {
  final service = SyncService(
    config: ref.watch(syncConfigRepositoryProvider),
    queue: ref.watch(syncQueueProvider),
    repositories: {
      for (final t in allEntityTypes) t.sync: ref.watch(repositoryProvider(t)),
    },
    settings: ref.watch(settingsRepositoryProvider),
    remoteFactory: (c) =>
        PocketBaseRemote(address: c.serverUrl, key: c.key, device: c.deviceId),
  );
  ref.onDispose(service.dispose);
  return service;
});

/// Fichiers des justificatifs (base séparée, propre à chaque appareil).
final fileStoreProvider = Provider<FileStore>(
  (ref) => FileStore(newFileStoreFactory(), '${AppEnv.databaseName}_fichiers'),
);

/// Serveur de fichiers, null si la synchronisation n'est pas activée.
Future<FileRemote?> fileRemoteOf(SyncConfigRepository config) async {
  final c = await config.get();
  return c.isConfigured
      ? PocketBaseRemote(address: c.serverUrl, key: c.key, device: c.deviceId)
      : null;
}

final syncStatusProvider = StreamProvider<SyncStatus>((ref) {
  final service = ref.watch(syncServiceProvider);
  return Stream.multi((c) {
    c.add(service.current);
    final sub = service.status.listen(c.add);
    c.onCancel = sub.cancel;
  });
});

final syncPendingCountProvider = StreamProvider<int>(
  (ref) => ref.watch(syncQueueProvider).watchCount(),
);

final syncConfigProvider = StreamProvider<SyncConfig?>(
  (ref) => ref.watch(syncConfigRepositoryProvider).watch(),
);
