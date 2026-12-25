import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/platform/file_io.dart';
import '../../../core/ui/ui.dart';
import '../listing_providers.dart';
import '../listing_service.dart';
import '../logic/listing_import.dart';
import '../logic/listing_merge.dart';
import '../logic/listing_text.dart';
import '../logic/zone.dart';
import '../models/listing.dart';
import 'listing_actions.dart';
import 'listing_findings.dart';
import 'listing_market_view.dart';
import 'listing_study_view.dart';
import 'listing_urban_view.dart';
import 'listing_visit_view.dart';
import 'listings_view.dart';

/// Fiche d'une annonce : ce qu'on en sait, d'où ça vient, et la décision.
class ListingPage extends ConsumerStatefulWidget {
  const ListingPage({super.key, required this.listingId});
  final String listingId;

  @override
  ConsumerState<ListingPage> createState() => _ListingPageState();
}

class _ListingPageState extends ConsumerState<ListingPage> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import(Listing l) async {
    final updated = await importListingJson(context, l);
    if (updated == null) return;
    final store = ref.read(listingStoreProvider);
    await store.save(updated);
    if (mounted) showMessage(context, 'Annonce complétée');
    await store.refresh(l.id);
  }

  Future<void> _delete(Listing l) async {
    final ok = await confirmDialog(
      context,
      title: 'Supprimer l’annonce ?',
      message:
          'La fiche et son texte sont effacés. Pour garder une trace, '
          'écartez-la plutôt.',
      confirmLabel: 'Supprimer',
      destructive: true,
    );
    if (!ok) return;
    await ref.read(listingRepositoryProvider).delete(l.id);
    if (mounted) context.go('/prospection');
  }

  @override
  Widget build(BuildContext context) {
    final l = ref.watch(listingProvider(widget.listingId));
    if (l == null) {
      return PageScaffold(
        title: 'Annonce',
        breadcrumbs: const [('Prospection', '/prospection')],
        body: ref.watch(listingsProvider).isLoading
            ? const AppLoading()
            : const EmptyState(
                icon: AppIcons.notFound,
                title: 'Annonce introuvable',
                message: 'Elle a peut-être été supprimée.',
              ),
      );
    }
    final opportunity = ref.watch(opportunityOfListingProvider(l.id));
    final store = ref.read(listingStoreProvider);
    return PageScaffold(
      title: l.title,
      breadcrumbs: const [('Prospection', '/prospection')],
      actions: [
        if (webLink(l.url) != null)
          IconButton(
            tooltip: 'Ouvrir l’annonce',
            icon: const Icon(AppIcons.external),
            onPressed: () => FileIO.openUrl(l.url),
          ),
        IconButton(
          tooltip: 'Modifier',
          icon: const Icon(AppIcons.edit),
          onPressed: () => context.go('${listingPath(l.id)}/modifier'),
        ),
        AppMenuButton<String>(
          onSelected: (v) => switch (v) {
            'demande' => copyClaudeRequest(
              context,
              url: l.url,
              text: l.sources.map((s) => s.text).join('\n\n').trim(),
            ),
            'import' => _import(l),
            'figer' => freezeStudy(context, ref, l),
            'creuser' => store.setStage(l, ListingStage.aCreuser),
            'nouvelle' => store.setStage(l, ListingStage.nouvelle),
            'ecarter' => dismissListing(context, ref, l),
            _ => _delete(l),
          },
          items: [
            AppMenuItem(
              value: 'demande',
              icon: AppIcons.copy,
              label: 'Copier la demande pour Claude',
            ),
            AppMenuItem(
              value: 'import',
              icon: AppIcons.paste,
              label: 'Importer la réponse de Claude',
            ),
            if (l.study.frozen == null)
              AppMenuItem(
                value: 'figer',
                icon: AppIcons.done,
                label: 'Figer l’étude',
              ),
            if (l.stage != ListingStage.aCreuser)
              AppMenuItem(
                value: 'creuser',
                icon: AppIcons.search,
                label: 'Mettre « À creuser »',
              ),
            if (l.stage != ListingStage.nouvelle)
              AppMenuItem(
                value: 'nouvelle',
                icon: AppIcons.undo,
                label: 'Remettre dans les nouvelles',
              ),
            if (l.stage != ListingStage.ecartee)
              AppMenuItem(
                value: 'ecarter',
                icon: AppIcons.close,
                label: 'Écarter…',
              ),
            AppMenuItem(
              value: 'supprimer',
              icon: AppIcons.delete,
              label: 'Supprimer',
            ),
          ],
        ),
      ],
      primary: opportunity != null
          ? PrimaryAction(
              label: 'Ouvrir la piste',
              icon: AppIcons.forward,
              onPressed: () =>
                  context.go('/prospection/projets/${opportunity.buildingId}'),
            )
          : PrimaryAction(
              label: 'À visiter',
              icon: AppIcons.visit,
              onPressed: _busy
                  ? null
                  : () => _run(() => promoteListing(context, ref, l)),
            ),
      header: StatusText(
        l.stage.label,
        tone: stageTone(l.stage),
        detail: l.dismissalReason?.label,
      ),
      children: [
        for (final twin
            in ref.watch(duplicatesProvider)[l.id] ?? const <Listing>[])
          _Twin(l, twin),
        ListingStudyView(l),
        SideBySide(
          left: [ListingFindings(l), _Summary(l), ListingVisitView(l)],
          right: [
            ListingMarketView(l),
            ListingUrbanView(l),
            _Travel(l),
            if (l.prices.length > 1) _Prices(l),
            if (l.notes.isNotEmpty)
              AppSection(title: 'Notes', child: Text(l.notes)),
            if (l.hasText) _SourceText(l),
          ],
        ),
      ],
    );
  }
}

/// Les valeurs de la fiche ; une valeur inconnue s'affiche « Inconnu ».
class _Summary extends ConsumerWidget {
  const _Summary(this.listing);
  final Listing listing;

  static const _always = [
    'priceCents',
    'livingArea',
    'landArea',
    'rooms',
    'condition',
    'dpe',
    'existingUnits',
    'propertyTaxCents',
  ];
  static const _ifKnown = [
    'address',
    'levels',
    'year',
    'ges',
    'heating',
    'coOwnership',
    'currentRentCents',
    'feesCents',
    'feesPaidBy',
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = listing;
    final small = ref.watch(zoneProvider).settings.smallAreaSqm;
    String text(String key) {
      final v = l.valueOf(key);
      if (v == null) return 'Inconnu';
      final typed = l.origins[key] == ValueOrigin.utilisateur;
      return '${listingValueText(key, v)}${typed ? ' (saisi)' : ''}';
    }

    return AppSection(
      title: 'Le bien',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (l.missing.isNotEmpty) ...[
            AppNotice(
              'À compléter : ${l.missing.join(', ')}.',
              tone: AppTone.warn,
              action: TextButton(
                onPressed: () => context.go('${listingPath(l.id)}/modifier'),
                child: const Text('Compléter'),
              ),
            ),
            const SizedBox(height: AppSpace.s),
          ],
          if (needsSpaceCheck(l, small)) ...[
            const AppNotice(
              'Petite surface affichée : vérifier les dépendances, combles, '
              'garage et sous-sol.',
              icon: AppIcons.search,
            ),
            const SizedBox(height: AppSpace.s),
          ],
          for (final key in _always)
            InfoRow(listingFieldLabels[key]!, text(key)),
          if (l.pricePerSqmCents != null)
            InfoRow('Prix au m²', '${moneyShort(l.pricePerSqmCents!)}/m²'),
          for (final key in _ifKnown)
            if (l.valueOf(key) != null)
              InfoRow(listingFieldLabels[key]!, text(key)),
          for (final s in l.sources) ...[
            if (s.site.isNotEmpty) InfoRow('Vue sur', s.site),
            InfoRow('Référence', s.reference),
          ],
          InfoRow('Ajoutée le', Dates.long(l.createdAt)),
        ],
      ),
    );
  }
}

class _Travel extends ConsumerStatefulWidget {
  const _Travel(this.listing);
  final Listing listing;

  @override
  ConsumerState<_Travel> createState() => _TravelState();
}

class _TravelState extends ConsumerState<_Travel> {
  bool _running = false;

  Future<void> _retry() async {
    setState(() => _running = true);
    final ok = await ref.read(listingStoreProvider).locate(widget.listing.id);
    if (!mounted) return;
    setState(() => _running = false);
    if (!ok) {
      showMessage(context, 'Le service de l’IGN ne répond pas.', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.listing;
    final zone = ref.watch(zoneProvider);
    final state = zone.stateOf(l, maxMinutes: ref.watch(zoneMinutesProvider));
    final travel = zone.travelOf(l);
    final place = l.currentPlace;
    final needsWork =
        l.placeQuery.isNotEmpty &&
        zone.settings.hasOrigin &&
        (place == null ||
            place.failed ||
            (place.hasPoint && place.originKey != zone.table?.originKey));
    final detail = !zone.settings.hasOrigin
        ? 'Choisissez un point de départ dans les réglages de la zone.'
        : place != null && place.failed
        ? 'Service indisponible : trajet exact à refaire.'
        : l.placeQuery.isNotEmpty && place != null && !place.hasPoint
        ? 'Adresse non reconnue : temps jusqu’à la mairie.'
        : travel == null
        ? 'Commune absente de la table des trajets : vérifiez son nom.'
        : place?.precision == PlacePrecision.exacte
        ? 'Trajet jusqu’à ${place!.label}'
        : place != null && place.hasPoint
        ? 'Temps approximatif, jusqu’à ${place.label}'
        : 'Temps approximatif, jusqu’à la mairie : une grande commune peut '
              'être à cheval sur la limite.';
    return AppSection(
      title: 'Trajet',
      action: needsWork
          ? TextButton(
              onPressed: _running ? null : _retry,
              child: Text(_running ? 'Calcul…' : 'Calculer'),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StatusText(
            state.label,
            tone: switch (state) {
              ZoneState.inside => AppTone.ok,
              ZoneState.margin => AppTone.warn,
              ZoneState.excluded => AppTone.bad,
              _ => AppTone.neutral,
            },
            detail: travel == null ? null : travelLabel(travel),
          ),
          AppHint(detail),
        ],
      ),
    );
  }
}

/// Peut-être le même bien : réunir ou séparer, au choix de l'utilisateur.
class _Twin extends ConsumerWidget {
  const _Twin(this.listing, this.twin);
  final Listing listing;
  final Listing twin;

  Future<void> _merge(BuildContext context, WidgetRef ref) async {
    // La fiche la plus ancienne reste.
    final (keep, other) = twin.createdAt.isBefore(listing.createdAt)
        ? (twin, listing)
        : (listing, twin);
    final ok = await confirmDialog(
      context,
      title: 'Réunir les deux annonces ?',
      message:
          'Une seule fiche reste, avec tous les liens et tous les prix. Les '
          'valeurs de la plus ancienne l’emportent.',
      confirmLabel: 'Réunir',
    );
    if (!ok) return;
    final done = await ref.read(listingStoreProvider).merge(keep.id, other.id);
    if (!context.mounted) return;
    showMessage(
      context,
      done
          ? 'Annonces réunies'
          : 'Chacune a déjà sa piste : supprimez d’abord l’une des deux.',
      error: !done,
    );
    if (done) context.go(listingPath(keep.id));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => AppSection(
    title: 'Peut-être le même bien',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListingRow(listing: twin, zone: ref.watch(zoneProvider), first: true),
        const SizedBox(height: AppSpace.s),
        Wrap(
          spacing: AppSpace.s,
          runSpacing: AppSpace.s,
          children: [
            OutlinedButton(
              onPressed: () => _merge(context, ref),
              child: const Text('Réunir'),
            ),
            TextButton(
              onPressed: () => ref
                  .read(listingStoreProvider)
                  .markDifferent(listing.id, twin.id),
              child: const Text('Ce sont deux biens'),
            ),
          ],
        ),
      ],
    ),
  );
}

class _Prices extends StatelessWidget {
  const _Prices(this.listing);
  final Listing listing;

  @override
  Widget build(BuildContext context) => AppSection(
    title: 'Prix relevés',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(priceTrend(listing.prices)!, style: context.text.bodyMedium),
        for (final p in listing.prices.reversed)
          InfoRow(Dates.day(p.date), moneyShort(p.priceCents)),
      ],
    ),
  );
}

class _SourceText extends StatelessWidget {
  const _SourceText(this.listing);
  final Listing listing;

  @override
  Widget build(BuildContext context) => AppSection(
    title: 'Texte de l’annonce',
    child: SelectableText(
      listing.sources
          .map((s) => s.text.trim())
          .where((t) => t.isNotEmpty)
          .join('\n\n'),
      style: context.text.bodyMedium,
    ),
  );
}
