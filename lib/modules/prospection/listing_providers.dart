import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../data/repository.dart';
import 'logic/listing_merge.dart';
import 'logic/study.dart';
import 'logic/zone.dart';
import 'models/listing.dart';
import 'models/opportunity.dart';
import 'models/prospect_settings.dart';
import 'models/market_sales.dart';
import 'models/public_rents.dart';
import 'models/received_mail.dart';
import 'models/study_settings.dart';
import 'models/travel_table.dart';
import 'prospection_providers.dart';

final listingRepositoryProvider = typedRepository(listingType);
final prospectSettingsRepositoryProvider = typedRepository(
  prospectSettingsType,
);
final travelTableRepositoryProvider = typedRepository(travelTableType);
final studySettingsRepositoryProvider = typedRepository(studySettingsType);
final publicRentsRepositoryProvider = typedRepository(publicRentsType);
final marketSalesRepositoryProvider = typedRepository(marketSalesType);
final receivedMailRepositoryProvider = typedRepository(receivedMailType);
final mailboxStatusRepositoryProvider = typedRepository(mailboxStatusType);

final studySettingsProvider = StreamProvider<StudySettings>(
  (ref) => ref
      .watch(studySettingsRepositoryProvider)
      .watchAll()
      .map((l) => l.firstOrNull ?? StudySettings()),
);

final publicRentsProvider = StreamProvider<PublicRents?>(
  (ref) => ref
      .watch(publicRentsRepositoryProvider)
      .watchAll()
      .map((l) => l.firstOrNull),
);

/// Ventes réelles, par code de commune.
final marketSalesProvider = StreamProvider<Map<String, MarketSales>>(
  (ref) => ref
      .watch(marketSalesRepositoryProvider)
      .watchAll()
      .map((l) => {for (final s in l) s.cityCode: s}),
);

/// Hypothèses actuelles de l'étude des annonces.
final studyContextProvider = Provider<StudyContext>(
  (ref) => StudyContext(
    settings: ref.watch(studySettingsProvider).value ?? StudySettings(),
    publicRents: ref.watch(publicRentsProvider).value,
    sales: ref.watch(marketSalesProvider).value ?? const {},
  ),
);

/// Étude de chaque annonce, par identifiant.
final analysesProvider = Provider<Map<String, ListingAnalysis>>((ref) {
  final context = ref.watch(studyContextProvider);
  final zone = ref.watch(zoneProvider);
  return {
    for (final l in ref.watch(listingsProvider).value ?? const <Listing>[])
      l.id: ListingAnalysis(l, context, zone),
  };
});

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

/// Mails d'alerte, les plus récents d'abord.
final receivedMailsProvider = StreamProvider<List<ReceivedMail>>(
  (ref) => ref
      .watch(receivedMailRepositoryProvider)
      .watchAll()
      .map((l) => l..sort((a, b) => b.receivedAt.compareTo(a.receivedAt))),
);

final mailboxStatusProvider = StreamProvider<MailboxStatus?>(
  (ref) => ref
      .watch(mailboxStatusRepositoryProvider)
      .watchAll()
      .map((l) => l.firstOrNull),
);

/// Annonces qui sont peut-être le même bien, par identifiant.
final duplicatesProvider = Provider<Map<String, List<Listing>>>((ref) {
  final all = ref.watch(listingsProvider).value ?? const <Listing>[];
  final out = <String, List<Listing>>{};
  for (final (i, a) in all.indexed) {
    for (final b in all.skip(i + 1)) {
      if (!maybeSame(a, b)) continue;
      (out[a.id] ??= []).add(b);
      (out[b.id] ??= []).add(a);
    }
  }
  return out;
});

/// Annonces encore à trier dont le texte manque, les plus récentes d'abord.
final incompleteListingsProvider = Provider<List<Listing>>(
  (ref) => [
    for (final l in ref.watch(listingsProvider).value ?? const <Listing>[])
      if (!l.hasText &&
          (l.stage == ListingStage.nouvelle ||
              l.stage == ListingStage.aCreuser))
        l,
  ],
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

Future<void> updateStudySettings(
  Repository<StudySettings> repository,
  StudySettings Function(StudySettings s) change,
) async => repository.save(
  change(await repository.getById(StudySettings.settingsId) ?? StudySettings()),
);
