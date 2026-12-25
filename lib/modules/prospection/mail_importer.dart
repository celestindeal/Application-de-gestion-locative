import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../data/repository.dart';
import 'listing_providers.dart';
import 'listing_service.dart';
import 'logic/listing_merge.dart';
import 'logic/listing_text.dart';
import 'logic/mail_inbox.dart';
import 'logic/mail_reader.dart';
import 'logic/zone.dart';
import 'models/listing.dart';
import 'models/received_mail.dart';

/// Fait des annonces à partir des mails d'alerte, après une synchronisation.
/// Une annonce déjà connue (même numéro) est mise à jour, jamais recréée ;
/// relancer ne change rien.
class MailImporter {
  MailImporter({required this.mails, required this.store});

  final Repository<ReceivedMail> mails;
  final ListingStore store;
  bool _running = false;

  /// Nombre d'annonces nouvelles.
  Future<int> run() async {
    if (_running) return 0;
    _running = true;
    try {
      return await _run();
    } finally {
      _running = false;
    }
  }

  Future<int> _run() async {
    final waiting = [
      for (final m in await mails.getAll())
        if (!m.handled && m.readerVersion < mailReaderVersion) m,
    ]..sort((a, b) => a.receivedAt.compareTo(b.receivedAt));
    if (waiting.isEmpty) return 0;
    final zone = await store.zone();
    final added = <String>[];
    for (final m in waiting) {
      final reading = readMail(
        m,
        knownCity: (c) => zone.findCommune(c) != null,
      );
      final ids = <String>[];
      for (final (i, l) in reading.listings.indexed) {
        final (:id, :isNew) = await _record(m, l, i);
        if (!ids.contains(id)) ids.add(id);
        if (isNew) added.add(id);
      }
      await mails.save(
        m.copyWith(
          readerVersion: mailReaderVersion,
          listingIds: ids,
          others: reading.others,
          moreUrl: reading.moreUrl,
          handled: ids.isNotEmpty && reading.others == 0,
        ),
      );
    }
    // Contrôles extérieurs : seulement pour ce qui peut intéresser.
    for (final id in added) {
      final l = await store.listings.getById(id);
      final state = l == null ? null : zone.stateOf(l);
      if (state == ZoneState.inside || state == ZoneState.margin) {
        await store.refresh(id);
      }
    }
    return added.length;
  }

  Future<({String id, bool isNew})> _record(
    ReceivedMail m,
    MailListing l,
    int index,
  ) async {
    final site = mailSite(m);
    final source = ListingSource(
      url: l.url,
      site: site,
      reference: l.reference,
      firstSeen: m.receivedAt,
      lastSeen: m.receivedAt,
    );
    // Sans numéro d'annonce, l'identifiant vient du mail et du rang.
    final id = const Uuid().v5(
      Namespace.url.value,
      'gestion-locative:annonce:$site:'
      '${l.reference.isEmpty ? '${m.id}:$index' : l.reference}',
    );
    final fresh = Listing(
      id: id,
      sources: [source],
      createdAt: m.receivedAt,
      notes: l.details.isEmpty ? '' : 'Mail : ${withoutContacts(l.details)}',
    );
    final known = await store.listings.getById(id) ?? await store.twinOf(fresh);
    if (known == null) {
      await store.save(
        fresh.withValues(
          l.values,
          origin: ValueOrigin.annonce,
          now: m.receivedAt,
        ),
      );
      return (id: id, isNew: true);
    }
    await store.save(_updated(known, fresh, l, m.receivedAt));
    return (id: known.id, isNew: false);
  }

  /// Nouveau prix à sa date, et valeurs encore inconnues. Rien de ce qui est
  /// saisi ou déjà lu n'est remplacé.
  Listing _updated(Listing known, Listing fresh, MailListing l, DateTime at) {
    final lastPrice = known.prices.lastOrNull?.date;
    final day = DateTime(at.year, at.month, at.day);
    return known
        .withValues(
          {
            for (final e in l.values.entries)
              if (e.key == 'priceCents' && lastPrice != null
                  ? day.isAfter(lastPrice)
                  : known.valueOf(e.key) == null &&
                        known.origins[e.key] != ValueOrigin.utilisateur)
                e.key: e.value,
          },
          origin: ValueOrigin.annonce,
          now: at,
        )
        .withValues({
          'sources': [
            for (final s in known.sources)
              (sameSource(Listing(id: '', sources: [s]), fresh) &&
                          s.lastSeen.isBefore(at)
                      ? s.copyWith(lastSeen: at)
                      : s)
                  .toJson(),
          ],
        });
  }
}

final mailImporterProvider = Provider<MailImporter>(
  (ref) => MailImporter(
    mails: ref.watch(receivedMailRepositoryProvider),
    store: ref.watch(listingStoreProvider),
  ),
);
