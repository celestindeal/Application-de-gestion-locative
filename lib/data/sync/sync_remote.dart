import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'sync_queue.dart';

/// Problème de synchronisation à montrer à l'utilisateur.
class SyncException implements Exception {
  const SyncException(this.message, {this.offline = false});
  final String message;

  /// Pas de réseau ou serveur injoignable : on réessaiera plus tard.
  final bool offline;

  @override
  String toString() => message;
}

/// Un élément tel qu'enregistré sur le serveur.
class RemoteRecord {
  const RemoteRecord({
    required this.type,
    required this.id,
    required this.t,
    this.data,
    this.deleted = false,
    this.device,
  });

  final SyncType type;
  final String id;
  final int t;
  final Map<String, Object?>? data;
  final bool deleted;
  final String? device;
}

/// Ce que l'app attend du serveur (remplacé par un faux serveur en test).
abstract class SyncRemote {
  /// Vérifie que le serveur répond et accepte la clé.
  Future<void> checkAccess();

  /// Envoie un changement. Ne fait rien si le serveur a déjà plus récent.
  Future<void> push(PendingChange change);

  /// Crée un élément qui ne doit pas déjà exister. Faux si un autre appareil
  /// a pris la place : c'est ce qui rend la numérotation sûre.
  Future<bool> create(PendingChange change);

  /// Éléments modifiés depuis [since] (curseur de l'appel précédent,
  /// null = tout).
  Future<({List<RemoteRecord> records, String? cursor})> pull(String? since);
}

/// Fichiers (justificatifs) : stockés sur le serveur en morceaux, dans la même
/// table que le reste, donc protégés par la même clé. Ils ne sont jamais reçus
/// avec la synchronisation : un appareil les demande à l'ouverture.
abstract class FileRemote {
  Future<void> uploadFile(String fileId, Uint8List bytes);
  Future<Uint8List> downloadFile(String fileId);
}

/// Serveur PocketBase de la Raspberry Pi (table « donnees », créée par
/// serveur/pb_hooks/gestion_locative.pb.js).
class PocketBaseRemote implements SyncRemote, FileRemote {
  PocketBaseRemote({
    required String address,
    required this.key,
    required this.device,
    http.Client? client,
    this.timeout = const Duration(seconds: 20),
  }) : address = normalizeAddress(address),
       _client = client ?? http.Client();

  final String address;
  final String key;
  final String device;
  final Duration timeout;
  final http.Client _client;

  static const _collection = 'donnees';
  static const _perPage = 500;

  /// « serveur.ts.net/ » → « https://serveur.ts.net ».
  static String normalizeAddress(String address) {
    var a = address.trim();
    if (a.isEmpty) return a;
    if (!a.contains('://')) a = 'https://$a';
    while (a.endsWith('/')) {
      a = a.substring(0, a.length - 1);
    }
    return a;
  }

  Map<String, String> get _headers => {
    'X-Cle-Synchro': key,
    'Content-Type': 'application/json',
  };

  Uri _uri(String path, [Map<String, String>? query]) =>
      Uri.parse('$address$path').replace(queryParameters: query);

  Future<http.Response> _call(Future<http.Response> Function() request) async {
    try {
      return await request().timeout(timeout);
    } on TimeoutException {
      throw const SyncException('Le serveur ne répond pas.', offline: true);
    } on http.ClientException {
      throw const SyncException(
        'Pas de réseau, ou serveur injoignable.',
        offline: true,
      );
    }
  }

  Never _fail(String what, http.Response r) =>
      throw SyncException('$what : le serveur a répondu ${r.statusCode}.');

  @override
  Future<void> checkAccess() async {
    final r = await _call(
      () => _client.get(
        _uri('/api/collections/acces/records', {'perPage': '1'}),
        headers: _headers,
      ),
    );
    if (r.statusCode == 404) {
      throw const SyncException(
        "Ce serveur n'est pas celui de la gestion locative (adresse à vérifier).",
      );
    }
    if (r.statusCode != 200) _fail('Vérification', r);
    final items = (jsonDecode(r.body) as Map<String, Object?>)['items'];
    if (items is! List || items.isEmpty) {
      throw const SyncException('Clé refusée par le serveur.');
    }
  }

  @override
  Future<void> push(PendingChange c) async {
    final id = remoteId(c.type, c.id);
    final body = {
      'type': c.type.code,
      'uid': c.id,
      'data': c.data,
      'supprime': c.deleted,
      't': c.t,
      'appareil': device,
    };
    final path = '/api/collections/$_collection/records';
    final existing = await _call(
      () => _client.get(_uri('$path/$id'), headers: _headers),
    );
    if (existing.statusCode == 200) {
      final server = jsonDecode(existing.body) as Map<String, Object?>;
      // Le serveur a déjà plus récent : rien à faire, on le recevra.
      if (((server['t'] as num?)?.toInt() ?? 0) >= c.t) return;
      final r = await _call(
        () => _client.patch(
          _uri('$path/$id'),
          headers: _headers,
          body: jsonEncode(body),
        ),
      );
      // 404 : un autre appareil vient d'envoyer plus récent.
      if (r.statusCode != 200 && r.statusCode != 404) _fail('Envoi', r);
    } else if (existing.statusCode == 404) {
      final r = await _call(
        () => _client.post(
          _uri(path),
          headers: _headers,
          body: jsonEncode({...body, 'id': id}),
        ),
      );
      if (r.statusCode != 200) _fail('Envoi', r);
    } else {
      _fail('Envoi', existing);
    }
  }

  @override
  Future<bool> create(PendingChange c) async {
    final id = remoteId(c.type, c.id);
    const path = '/api/collections/$_collection/records';
    Future<bool?> ours() async {
      final r = await _call(
        () => _client.get(_uri('$path/$id'), headers: _headers),
      );
      if (r.statusCode == 404) return null;
      if (r.statusCode != 200) _fail('Envoi', r);
      final server = jsonDecode(r.body) as Map<String, Object?>;
      return server['appareil'] == device &&
          (server['t'] as num?)?.toInt() == c.t;
    }

    http.Response r;
    try {
      r = await _call(
        () => _client.post(
          _uri(path),
          headers: _headers,
          body: jsonEncode({
            'id': id,
            'type': c.type.code,
            'uid': c.id,
            'data': c.data,
            'supprime': false,
            't': c.t,
            'appareil': device,
          }),
        ),
      );
    } on SyncException {
      // Réponse perdue : l'élément est peut-être arrivé quand même.
      if (await ours() == true) return true;
      rethrow;
    }
    if (r.statusCode == 200) return true;
    // Refusé : place déjà prise, ou vrai problème.
    final mine = await ours();
    if (mine == null) _fail('Envoi', r);
    return mine;
  }

  static const _fileType = 'fichier';

  /// Le champ JSON du serveur accepte 2 000 000 caractères : 1 400 000 octets
  /// en font 1 866 668 en base64.
  static const _partSize = 1400000;

  static String _partId(String fileId, int part) => remoteId(
    const SyncType(_fileType, '0z'),
    '${part.toString().padLeft(2, '0')}$fileId',
  );

  @override
  Future<void> uploadFile(String fileId, Uint8List bytes) async {
    final parts = (bytes.length / _partSize).ceil();
    if (parts > 99) throw const SyncException('Fichier trop volumineux.');
    final path = '/api/collections/$_collection/records';
    for (var i = 0; i < parts; i++) {
      final id = _partId(fileId, i);
      // Morceau déjà envoyé (envoi interrompu) : un fichier ne change jamais.
      final existing = await _call(
        () =>
            _client.get(_uri('$path/$id', {'fields': 'id'}), headers: _headers),
      );
      if (existing.statusCode == 200) continue;
      final end = (i + 1) * _partSize;
      final r = await _call(
        () => _client.post(
          _uri(path),
          headers: _headers,
          body: jsonEncode({
            'id': id,
            'type': _fileType,
            'uid': '$fileId:$i',
            'data': {
              'parts': parts,
              'base64': base64Encode(
                Uint8List.sublistView(
                  bytes,
                  i * _partSize,
                  end > bytes.length ? bytes.length : end,
                ),
              ),
            },
            'supprime': false,
            't': SyncQueue.now(),
            'appareil': device,
          }),
        ),
      );
      if (r.statusCode != 200) _fail('Envoi du fichier', r);
    }
  }

  @override
  Future<Uint8List> downloadFile(String fileId) async {
    final out = BytesBuilder(copy: false);
    var parts = 1;
    for (var i = 0; i < parts; i++) {
      final r = await _call(
        () => _client.get(
          _uri('/api/collections/$_collection/records/${_partId(fileId, i)}'),
          headers: _headers,
        ),
      );
      if (r.statusCode == 404) {
        throw const SyncException(
          "Ce fichier n'est pas encore sur le serveur : ouvrez l'app sur "
          "l'appareil qui l'a ajouté.",
        );
      }
      if (r.statusCode != 200) _fail('Réception du fichier', r);
      final record = jsonDecode(r.body) as Map<String, Object?>;
      if (record['uid'] != '$fileId:$i') {
        throw const SyncException('Fichier inattendu reçu du serveur.');
      }
      final data = (record['data'] as Map).cast<String, Object?>();
      parts = (data['parts'] as num).toInt();
      out.add(base64Decode(data['base64'] as String));
    }
    return out.takeBytes();
  }

  @override
  Future<({List<RemoteRecord> records, String? cursor})> pull(
    String? since,
  ) async {
    final records = <RemoteRecord>[];
    var cursor = since;
    for (var page = 1; ; page++) {
      final r = await _call(
        () => _client.get(
          _uri('/api/collections/$_collection/records', {
            'filter':
                'type!="$_fileType"'
                '${since == null ? '' : ' && updated>="$since"'}',
            'sort': 'updated',
            'perPage': '$_perPage',
            'page': '$page',
            'skipTotal': '1',
          }),
          headers: _headers,
        ),
      );
      if (r.statusCode != 200) _fail('Réception', r);
      final items =
          ((jsonDecode(r.body) as Map<String, Object?>)['items'] as List?) ??
          const [];
      for (final item in items.cast<Map<String, Object?>>()) {
        if (item['updated'] case final String updated) cursor = updated;
        final type = SyncType.fromCode(item['type']);
        final uid = item['uid'];
        final t = (item['t'] as num?)?.toInt();
        if (type == null || uid is! String || t == null) continue;
        records.add(
          RemoteRecord(
            type: type,
            id: uid,
            t: t,
            data: (item['data'] as Map?)?.cast<String, Object?>(),
            deleted: item['supprime'] == true,
            device: item['appareil'] as String?,
          ),
        );
      }
      if (items.length < _perPage) break;
    }
    return (records: records, cursor: cursor);
  }
}
