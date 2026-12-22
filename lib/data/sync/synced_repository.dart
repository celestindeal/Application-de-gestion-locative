import '../entity.dart';
import '../entity_type.dart';
import '../repository.dart';
import '../sembast_repository.dart';
import 'sync_queue.dart';

/// Enregistrement refusé par un contrôle de la base.
class RefusedException implements Exception {
  const RefusedException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Repository local qui note chaque modification dans la file d'attente de
/// synchronisation. Les écrans l'utilisent comme n'importe quel Repository.
class SyncedRepository<T extends Entity> implements Repository<T> {
  SyncedRepository(
    this._local,
    this._queue,
    this.type, {
    this.appendOnly = false,
    this.check,
  });

  final SembastRepository<T> _local;
  final SyncQueue _queue;
  final SyncType type;

  /// Voir [EntityType.appendOnly] et [EntityType.check].
  final bool appendOnly;
  final String? Function(T)? check;

  void _verify(T entity) {
    final problem = check?.call(entity);
    if (problem != null) throw RefusedException(problem);
  }

  @override
  Stream<List<T>> watchAll() => _local.watchAll();

  @override
  Future<List<T>> getAll() => _local.getAll();

  @override
  Future<T?> getById(String id) => _local.getById(id);

  @override
  Future<void> save(T entity) async {
    _verify(entity);
    if (appendOnly && await _local.getById(entity.id) != null) {
      throw const RefusedException('Élément validé : il ne se modifie pas.');
    }
    await _local.save(entity);
    await _queue.enqueue(type, entity.id, data: entity.toJson());
  }

  @override
  Future<void> delete(String id) async {
    if (appendOnly) {
      throw const RefusedException('Élément validé : il ne se supprime pas.');
    }
    await _local.delete(id);
    await _queue.enqueue(type, id, deleted: true);
  }

  @override
  Future<void> replaceAll(List<T> entities) async {
    if (appendOnly) {
      // Restauration : ce qui est validé reste, on ajoute ce qui manque.
      final known = (await _local.ids()).toSet();
      for (final e in entities) {
        if (!known.contains(e.id)) await save(e);
      }
      return;
    }
    final before = (await _local.ids()).toSet();
    await _local.replaceAll(entities);
    final after = entities.map((e) => e.id).toSet();
    for (final id in before.difference(after)) {
      await _queue.enqueue(type, id, deleted: true);
    }
    for (final e in entities) {
      await _queue.enqueue(type, e.id, data: e.toJson());
    }
  }

  // ---- Utilisé par le service de synchronisation (pas de mise en file) ----

  Future<List<T>> localItems() => _local.getAll();

  String? problemOf(Entity entity) => check?.call(entity as T);

  /// Applique un élément reçu du serveur ([data] null = supprimé).
  Future<void> applyRemote(String id, Map<String, Object?>? data) async {
    if (data == null) {
      if (!appendOnly) await _local.delete(id);
    } else {
      await _local.save(_local.decode(id, data));
    }
  }
}
