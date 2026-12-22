import 'dart:typed_data';

import 'package:idb_shim/idb.dart';

import '../sync/sync_remote.dart';

/// Fichiers de l'appareil (justificatifs), hors de la base Sembast, qui est
/// chargée en entier en mémoire.
///
/// Un fichier ajouté reste en attente jusqu'à son envoi au serveur ; un
/// fichier absent d'ici est demandé au serveur puis gardé.
class FileStore {
  FileStore(this._factory, this._name);
  final IdbFactory _factory;
  final String _name;

  static const _files = 'fichiers';
  static const _waiting = 'a_envoyer';

  Future<Database>? _opening;
  bool _uploading = false;

  Future<Database> get _db => _opening ??= _factory.open(
    _name,
    version: 1,
    onUpgradeNeeded: (e) {
      e.database
        ..createObjectStore(_files)
        ..createObjectStore(_waiting);
    },
  );

  Future<void> add(String id, Uint8List bytes) async {
    final txn = (await _db).transactionList([
      _files,
      _waiting,
    ], idbModeReadWrite);
    await txn.objectStore(_files).put(bytes, id);
    await txn.objectStore(_waiting).put(true, id);
    await txn.completed;
  }

  Future<Uint8List?> local(String id) async {
    final txn = (await _db).transaction(_files, idbModeReadOnly);
    final value = await txn.objectStore(_files).getObject(id);
    await txn.completed;
    return switch (value) {
      final Uint8List b => b,
      final List l => Uint8List.fromList(l.cast<int>()),
      _ => null,
    };
  }

  /// Contenu d'un fichier : l'appareil, sinon le serveur.
  Future<Uint8List> read(String id, FileRemote? remote) async {
    final here = await local(id);
    if (here != null) return here;
    if (remote == null) {
      throw const SyncException(
        "Ce fichier n'est pas sur cet appareil et la synchronisation n'est "
        'pas activée.',
      );
    }
    final bytes = await remote.downloadFile(id);
    final txn = (await _db).transaction(_files, idbModeReadWrite);
    await txn.objectStore(_files).put(bytes, id);
    await txn.completed;
    return bytes;
  }

  /// Fichiers pas encore sur le serveur.
  Future<List<String>> waiting() async {
    final txn = (await _db).transaction(_waiting, idbModeReadOnly);
    final keys = await txn.objectStore(_waiting).getAllKeys();
    await txn.completed;
    return keys.cast<String>();
  }

  /// Envoie les fichiers en attente, un par un ; s'arrête à la première
  /// erreur, la suite partira au prochain passage.
  Future<void> upload(FileRemote remote) async {
    if (_uploading) return;
    _uploading = true;
    try {
      for (final id in await waiting()) {
        final bytes = await local(id);
        if (bytes != null) await remote.uploadFile(id, bytes);
        final txn = (await _db).transaction(_waiting, idbModeReadWrite);
        await txn.objectStore(_waiting).delete(id);
        await txn.completed;
      }
    } finally {
      _uploading = false;
    }
  }
}
