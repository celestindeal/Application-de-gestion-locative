import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../listing_providers.dart';
import '../logic/listing_import.dart';
import '../logic/listing_merge.dart';
import '../logic/study.dart';
import '../logic/zone.dart';
import '../models/listing.dart';
import '../models/study_settings.dart';
import 'listing_actions.dart';
import 'listing_compare_page.dart';
import 'listing_queue_page.dart';
import 'listing_study_view.dart';
import 'mailbox_page.dart';
import 'prospection_actions.dart';
import 'zone_bar.dart';

/// Annonces à trier : curseur de temps, étape, puis les annonces de la zone,
/// celles juste à côté et celles dont le temps est inconnu.
class ListingsView extends ConsumerStatefulWidget {
  const ListingsView({super.key});

  @override
  ConsumerState<ListingsView> createState() => _ListingsViewState();
}

class _ListingsViewState extends ConsumerState<ListingsView> {
  ListingStage _stage = ListingStage.nouvelle;
  bool _showOutside = false;
  bool _showWeakMargin = false;

  @override
  Widget build(BuildContext context) => AsyncView(
    value: ref.watch(listingsProvider),
    builder: (all) {
      if (all.isEmpty) {
        return EmptyState(
          icon: AppIcons.prospection,
          title: 'Aucune annonce',
          message:
              'Collez le lien ou le texte d’une annonce. Une annonce se trie '
              'ici ; « À visiter » en fait une piste.',
          action: Wrap(
            alignment: WrapAlignment.center,
            spacing: AppSpace.s,
            runSpacing: AppSpace.s,
            children: [
              OutlinedButton(
                onPressed: () => context.go('/prospection/annonces/nouvelle'),
                child: const Text('Ajouter une annonce'),
              ),
              TextButton(
                onPressed: () => context.go(prospectSettingsPath),
                child: const Text('Régler la zone'),
              ),
            ],
          ),
        );
      }
      return _content(context, all);
    },
  );

  Widget _content(BuildContext context, List<Listing> all) {
    final zone = ref.watch(zoneProvider);
    final minutes = ref.watch(zoneMinutesProvider);
    final analyses = ref.watch(analysesProvider);
    final incomplete = ref.watch(incompleteListingsProvider).length;
    // Une fiche trop incomplète n'a pas de note comparable.
    double score(Listing l) => switch (analyses[l.id]) {
      final a? when a.opinion.verdict != Verdict.completer => a.score ?? -1,
      _ => -1,
    };
    final active = [
      for (final l in all)
        if (l.stage != ListingStage.ecartee) l,
    ];
    final now = DateTime.now();
    int urgent(Listing l) => switch (analyses[l.id]) {
      final a? when signalOf(a, now) != null => 0,
      _ => 1,
    };
    // À regarder tout de suite, puis la mieux notée, puis la plus récente.
    final shown = all.where((l) => l.stage == _stage).toList()
      ..sort((a, b) {
        final u = urgent(a).compareTo(urgent(b));
        if (u != 0) return u;
        final c = score(b).compareTo(score(a));
        return c != 0 ? c : b.createdAt.compareTo(a.createdAt);
      });
    // Une annonce déjà choisie ou écartée se montre quelle que soit la zone.
    final byZone =
        zone.table != null &&
        (_stage == ListingStage.nouvelle || _stage == ListingStage.aCreuser);
    List<Listing> of(Set<ZoneState> states) => [
      for (final l in shown)
        if (states.contains(zone.stateOf(l, maxMinutes: minutes))) l,
    ];
    final inside = byZone ? of({ZoneState.inside}) : shown;
    final nearby = byZone ? of({ZoneState.margin}) : const <Listing>[];
    final goodScore =
        (ref.watch(studySettingsProvider).value ??
        StudySettings())[StudyParam.marginScore];
    final margin = _showWeakMargin
        ? nearby
        : [
            for (final l in nearby)
              if (score(l) > goodScore) l,
          ];
    final unknown = byZone ? of({ZoneState.unknown}) : const <Listing>[];
    final outside = byZone
        ? of({ZoneState.outside, ZoneState.excluded})
        : const <Listing>[];

    Widget rows(List<Listing> list) => Column(
      children: [
        for (final (i, l) in list.indexed)
          ListingRow(listing: l, zone: zone, first: i == 0),
      ],
    );
    return PageContent(
      spacing: AppSpace.xl,
      children: [
        const MailboxNotice(),
        ZoneBar(listings: active),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            spacing: AppSpace.s,
            children: [
              for (final s in ListingStage.values)
                ChoiceChip(
                  label: Text(
                    '${s.plural} ${all.where((l) => l.stage == s).length}',
                  ),
                  selected: _stage == s,
                  onSelected: (_) => setState(() => _stage = s),
                ),
              if (incomplete > 0)
                TextButton.icon(
                  onPressed: () => context.go(listingQueuePath),
                  icon: const Icon(AppIcons.edit),
                  label: Text('À compléter $incomplete'),
                ),
              if (zone.table != null)
                TextButton.icon(
                  onPressed: () => context.go('/prospection/annonces/carte'),
                  icon: const Icon(AppIcons.map),
                  label: const Text('Carte'),
                ),
              if (active.length > 1)
                TextButton(
                  onPressed: () => context.go(listingComparePath),
                  child: const Text('Comparer'),
                ),
              if (active.length < all.length)
                TextButton(
                  onPressed: () => context.go(refusalsPath),
                  child: const Text('Refus'),
                ),
            ],
          ),
        ),
        if (inside.isNotEmpty)
          rows(inside)
        else
          AppHint(
            shown.isEmpty
                ? 'Aucune annonce à cette étape.'
                : 'Aucune annonce de cette étape à moins de $minutes min.',
          ),
        if (margin.isNotEmpty)
          AppSection(
            title: 'Juste à côté',
            trailing: Text(
              'jusqu’à ${minutes + zone.settings.marginMinutes} min',
              style: context.text.bodySmall,
            ),
            child: rows(margin),
          ),
        if (nearby.length > margin.length || _showWeakMargin)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () =>
                  setState(() => _showWeakMargin = !_showWeakMargin),
              child: Text(
                _showWeakMargin
                    ? 'Masquer les moins bien notées juste à côté'
                    : 'Voir ${nearby.length - margin.length} juste à côté, '
                          'sous ${goodScore.round()} points',
              ),
            ),
          ),
        if (unknown.isNotEmpty)
          AppSection(title: 'Temps inconnu', child: rows(unknown)),
        if (outside.isNotEmpty)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => setState(() => _showOutside = !_showOutside),
                  child: Text(
                    '${_showOutside ? 'Masquer' : 'Voir'} '
                    '${outside.length} hors zone ou en commune exclue',
                  ),
                ),
              ),
              if (_showOutside) rows(outside),
            ],
          ),
      ],
    );
  }
}

/// Une annonce dans la liste : bien, trajet, surface, prix, ce qui manque.
class ListingRow extends ConsumerWidget {
  const ListingRow({
    super.key,
    required this.listing,
    required this.zone,
    this.first = false,
  });
  final Listing listing;
  final Zone zone;
  final bool first;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = listing;
    final o = l.stage == ListingStage.aVisiter
        ? ref.watch(opportunityOfListingProvider(l.id))
        : null;
    final excluded = zone.stateOf(l) == ZoneState.excluded;
    final a = ref.watch(analysesProvider)[l.id];
    final open =
        l.stage == ListingStage.nouvelle || l.stage == ListingStage.aCreuser;
    final facts = [
      if (excluded) ZoneState.excluded.label,
      if (!excluded && zone.table != null) travelLabel(zone.travelOf(l)),
      if (l.livingArea != null)
        a != null && a.extraArea > 0
            ? '${areaText(l.livingArea!)} + ${areaText(a.extraArea)} possibles'
            : areaText(l.livingArea!),
      if (l.landArea != null) 'terrain ${areaText(l.landArea!)}',
      if (l.condition != ListingCondition.inconnu) l.condition.label,
      if (a?.marketGap case final gap?) gapText(gap),
    ];
    final signal = a == null ? null : signalOf(a, DateTime.now());
    final twins = ref.watch(duplicatesProvider)[l.id];
    final notes = [
      ?signal,
      ?priceTrend(l.prices),
      if (twins != null) 'Doublon possible',
      if (a?.maxPriceCents != null)
        a!.maxPriceCents! <= 0
            ? 'Aucun prix ne convient'
            : 'Prix max ${roundPrice(a.maxPriceCents!)}',
      if (a?.reliesOnPotential ?? false) 'Repose sur le potentiel',
      if (l.dismissalReason != null) l.dismissalReason!.label,
      if (l.stage == ListingStage.nouvelle && l.missing.isNotEmpty)
        'À compléter : ${l.missing.join(', ')}',
      if (needsSpaceCheck(l, zone.settings.smallAreaSqm))
        'Vérifier les dépendances',
      if (l.currentPlace?.failed ?? false) 'Trajet à refaire',
    ];
    return AppListRow(
      first: first,
      icon: listingIcon(l.type),
      title: l.title,
      subtitle: [
        facts.join(' · '),
        notes.join(' · '),
      ].where((s) => s.isNotEmpty).join('\n'),
      below: o != null
          ? StatusText(o.status.label, tone: opportunityTone(o.status))
          : !open || a == null
          ? null
          : StatusText(
              a.opinion.verdict.label,
              tone: verdictTone(a.opinion.verdict),
              detail: a.score == null || a.opinion.verdict == Verdict.completer
                  ? null
                  : 'score ${a.score!.round()}',
            ),
      trailing: AmountStack(
        l.priceCents == null ? 'Prix inconnu' : moneyShort(l.priceCents!),
        detail: l.pricePerSqmCents == null
            ? null
            : '${moneyShort(l.pricePerSqmCents!)}/m²',
      ),
      onTap: () => context.go(listingPath(l.id)),
    );
  }
}

/// Petite surface affichée sans espace en plus connu : à vérifier, jamais une
/// raison d'écarter.
bool needsSpaceCheck(Listing l, int smallAreaSqm) =>
    l.livingArea != null &&
    l.livingArea! < smallAreaSqm &&
    l.spaces.isEmpty &&
    l.type != ListingType.appartement &&
    l.type != ListingType.terrain;
