import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

/// Services publics autorisés. Aucun site d'annonces n'est jamais appelé par
/// l'application : elle affiche leurs liens, l'utilisateur les ouvre.
const publicServiceHosts = {
  'geo.api.gouv.fr',
  'data.geopf.fr',
  'www.data.gouv.fr',
  'tabular-api.data.gouv.fr',
  'georisques.gouv.fr',
};

/// Client HTTP qui refuse toute adresse hors de [publicServiceHosts], pour que
/// la règle ne dépende pas de l'attention de chacun.
class PublicHttpClient extends http.BaseClient {
  PublicHttpClient([http.Client? inner]) : _inner = inner ?? http.Client();
  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final url = request.url;
    if (url.scheme != 'https' || !publicServiceHosts.contains(url.host)) {
      throw http.ClientException('Adresse non autorisée', url);
    }
    return _inner.send(request);
  }

  @override
  void close() => _inner.close();
}

/// Service injoignable ou réponse inutilisable : le contrôle est « à refaire ».
class ServiceException implements Exception {
  const ServiceException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Appels JSON à un service public : quatre par seconde au plus, délai limité,
/// nouvelle tentative espacée.
abstract class PublicApi {
  PublicApi(
    this._client, {
    this.pace = const Duration(milliseconds: 250),
    this.timeout = const Duration(seconds: 20),
    this.retryDelay = const Duration(seconds: 2),
  });

  final http.Client _client;
  final Duration pace;
  final Duration timeout;
  final Duration retryDelay;

  static const _tries = 3;
  DateTime _next = DateTime.fromMillisecondsSinceEpoch(0);

  /// Réserve le prochain créneau d'appel.
  Future<void> _slot() {
    final now = DateTime.now();
    final at = _next.isAfter(now) ? _next : now;
    _next = at.add(pace);
    return Future.delayed(at.difference(now));
  }

  Future<Object?> getJson(
    String host,
    String path,
    Map<String, String> query,
  ) async {
    final uri = Uri.https(host, path, query);
    for (var attempt = 1; ; attempt++) {
      await _slot();
      var status = 0;
      try {
        final r = await _client.get(uri).timeout(timeout);
        status = r.statusCode;
        if (status == 200) return jsonDecode(utf8.decode(r.bodyBytes));
      } on FormatException {
        throw ServiceException('Réponse illisible de $host.');
      } on TimeoutException {
        status = 0;
      } on http.ClientException {
        status = 0;
      }
      final temporary = status == 0 || status == 429 || status >= 500;
      if (!temporary) {
        throw ServiceException('$host a refusé la demande ($status).');
      }
      if (attempt == _tries) {
        throw ServiceException('$host ne répond pas. Réessayez plus tard.');
      }
      await Future<void>.delayed(retryDelay * attempt);
    }
  }

  /// Lit une réponse ; une forme inattendue devient une [ServiceException].
  T readJson<T>(T Function() read) {
    try {
      return read();
    } on ServiceException {
      rethrow;
    } catch (_) {
      throw const ServiceException('Réponse inattendue du service.');
    }
  }
}

final publicHttpProvider = Provider<http.Client>((ref) {
  final client = PublicHttpClient();
  ref.onDispose(client.close);
  return client;
});
