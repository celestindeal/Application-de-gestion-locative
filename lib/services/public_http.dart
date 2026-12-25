import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

/// Services publics autorisés. Aucun site d'annonces n'est jamais appelé par
/// l'application : elle affiche leurs liens, l'utilisateur les ouvre.
const publicServiceHosts = {'geo.api.gouv.fr', 'data.geopf.fr'};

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

final publicHttpProvider = Provider<http.Client>((ref) {
  final client = PublicHttpClient();
  ref.onDispose(client.close);
  return client;
});
