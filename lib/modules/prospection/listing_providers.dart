import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../data/repository.dart';
import 'logic/zone.dart';
import 'models/listing.dart';
import 'models/opportunity.dart';
import 'models/prospect_settings.dart';
import 'models/travel_table.dart';
import 'prospection_providers.dart';

final listingRepositoryProvider = typedRepository(listingType);
final prospectSettingsRepositoryProvider = typedRepository(
  prospectSettingsType,
);
final travelTableRepositoryProvider = typedRepository(travelTableType);

/// Annonces, les plus récentes en premier.
final listingsProvider = StreamProvider<List<Listing>>(
  (ref) => ref
      .watch(listingRepositoryProvider)
      .watchAll()
      .map((l) => l..sort((a, b) => b.createdAt.compareTo(a.createdAt))),
);

final listingProvider = Provider.family<Listing?, String>(
  (ref, id) => (ref.watch(listingsProvider).value ?? const <Listing>[])
      .where((l) => l.id == id)
      .firstOrNull,
);

final prospectSettingsProvider = StreamProvider<ProspectSettings>(
  (ref) => ref
      .watch(prospectSettingsRepositoryProvider)
      .watchAll()
      .map((l) => l.firstOrNull ?? ProspectSettings()),
);

final _travelTablesProvider = StreamProvider<List<TravelTable>>(
  (ref) => ref.watch(travelTableRepositoryProvider).watchAll(),
);

/// Temps de trajet depuis le point de départ actuel, null s'ils ne sont pas
/// calculés.
final travelTableProvider = Provider<TravelTable?>((ref) {
  final s = ref.watch(prospectSettingsProvider).value;
  if (s == null || !s.hasOrigin) return null;
  final id = TravelTable.idOf(s.originLon!, s.originLat!);
  return (ref.watch(_travelTablesProvider).value ?? const <TravelTable>[])
      .where((t) => t.id == id)
      .firstOrNull;
});

final zoneProvider = Provider<Zone>(
  (ref) => Zone(
    ref.watch(prospectSettingsProvider).value ?? ProspectSettings(),
    ref.watch(travelTableProvider),
  ),
);

/// Piste née d'une annonce, null si elle n'existe pas ou plus.
final opportunityOfListingProvider = Provider.family<Opportunity?, String>((
  ref,
  id,
) {
  final o = ref.watch(listingProvider(id))?.opportunityId;
  if (o == null) return null;
  return (ref.watch(listedOpportunitiesProvider).value ?? const <Opportunity>[])
      .where((x) => x.id == o)
      .firstOrNull;
});

/// Annonce d'où vient une piste, null si elle a été saisie directement.
final listingOfOpportunityProvider = Provider.family<Listing?, String>(
  (ref, id) => (ref.watch(listingsProvider).value ?? const <Listing>[])
      .where((l) => l.opportunityId == id)
      .firstOrNull,
);

/// Position du curseur pendant qu'on le déplace ; null : celle des réglages.
class ZoneCursor extends Notifier<int?> {
  @override
  int? build() {
    // L'enregistrement est arrivé : les réglages font de nouveau foi.
    ref.listen(prospectSettingsProvider, (_, _) => state = null);
    return null;
  }

  void move(int minutes) => state = minutes;

  Future<void> save(int minutes) {
    state = minutes;
    return updateProspectSettings(
      ref.read(prospectSettingsRepositoryProvider),
      (s) => s.copyWith(maxMinutes: minutes),
    );
  }
}

final zoneCursorProvider = NotifierProvider<ZoneCursor, int?>(ZoneCursor.new);

/// Temps maximum affiché : curseur en mouvement, sinon réglage.
final zoneMinutesProvider = Provider<int>(
  (ref) =>
      ref.watch(zoneCursorProvider) ??
      ref.watch(zoneProvider).settings.maxMinutes,
);

Future<void> updateProspectSettings(
  Repository<ProspectSettings> repository,
  ProspectSettings Function(ProspectSettings s) change,
) async => repository.save(
  change(
    await repository.getById(ProspectSettings.settingsId) ?? ProspectSettings(),
  ),
);
