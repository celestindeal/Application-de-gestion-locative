import 'package:sembast/sembast.dart';

import 'entity.dart';
import 'sembast_repository.dart';
import 'sync/sync_queue.dart';
import 'sync/synced_repository.dart';

/// Déclaration d'un type d'entité persistée : un seul endroit à renseigner
/// pour que l'entité soit stockée, synchronisée avec le serveur et incluse
/// dans la sauvegarde JSON.
///
/// Chaque modèle déclare sa constante à côté de sa classe, et la liste
/// complète est dans `lib/modules/entities.dart`.
class EntityType<T extends Entity> {
  const EntityType({
    required this.store,
    required this.sync,
    required this.fromJson,
    required this.label,
    this.appendOnly = false,
    this.check,
  });

  /// Nom du store Sembast, et clé dans le fichier de sauvegarde.
  /// Ne jamais le renommer sans migration.
  final String store;

  /// Code et préfixe côté serveur. Ne jamais les changer.
  final SyncType sync;

  final T Function(Map<String, Object?>) fromJson;

  /// Libellé pour l'interface (« Immeubles »…).
  final String label;

  /// Éléments ajoutés une fois pour toutes : ni modifiés ni supprimés.
  final bool appendOnly;

  /// Contrôle fait à l'enregistrement : renvoie le motif de refus, ou null.
  final String? Function(T)? check;

  /// Décode une liste (le type d'exécution est bien `List<T>`, ce qu'exige
  /// `Repository<T>.replaceAll`).
  List<T> decodeAll(Iterable<Map<String, Object?>> items) =>
      items.map(fromJson).toList();

  SyncedRepository<T> createRepository(Database db, SyncQueue queue) =>
      SyncedRepository<T>(
        SembastRepository<T>(db, store, fromJson),
        queue,
        sync,
        appendOnly: appendOnly,
        check: check,
      );

  @override
  String toString() => 'EntityType($store)';
}
