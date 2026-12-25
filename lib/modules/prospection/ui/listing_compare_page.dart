import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../listing_providers.dart';
import '../logic/listing_compare.dart';
import '../logic/study.dart';
import '../models/listing.dart';
import '../models/study_settings.dart';
import 'compare_view.dart';
import 'listing_actions.dart';
import 'listings_view.dart';

const listingComparePath = '/prospection/annonces/comparer';
const refusalsPath = '/prospection/annonces/refus';

/// Deux à quatre annonces en colonnes.
class ListingComparePage extends ConsumerStatefulWidget {
  const ListingComparePage({super.key});

  @override
  ConsumerState<ListingComparePage> createState() => _ListingComparePageState();
}

class _ListingComparePageState extends ConsumerState<ListingComparePage> {
  /// Null : les mieux notées, tant que l'utilisateur n'a rien choisi.
  List<String>? _ids;

  @override
  Widget build(BuildContext context) {
    final analyses = [
      for (final a in ref.watch(analysesProvider).values)
        if (a.listing.stage != ListingStage.ecartee) a,
    ]..sort((a, b) => _rank(b).compareTo(_rank(a)));
    final ids =
        _ids ?? [for (final a in analyses.take(compareLimit)) a.listing.id];
    final shown = [
      for (final a in analyses)
        if (ids.contains(a.listing.id)) a,
    ];
    return PageScaffold(
      title: 'Comparer des annonces',
      breadcrumbs: const [('Prospection', '/prospection')],
      children: [
        if (analyses.length < 2)
          const EmptyState(
            icon: AppIcons.prospection,
            title: 'Rien à comparer',
            message: 'Il faut au moins deux annonces non écartées.',
          )
        else ...[
          Wrap(
            spacing: AppSpace.s,
            runSpacing: AppSpace.s,
            children: [
              for (final a in analyses)
                FilterChip(
                  label: Text(
                    [
                      a.listing.title,
                      if (a.listing.priceCents != null)
                        moneyShort(a.listing.priceCents!),
                    ].join(' · '),
                  ),
                  selected: ids.contains(a.listing.id),
                  // Quatre au plus : au-delà, il faut d'abord en retirer une.
                  onSelected:
                      ids.contains(a.listing.id) || shown.length < compareLimit
                      ? (on) => setState(
                          () => _ids = on
                              ? [...ids, a.listing.id]
                              : [...ids.where((i) => i != a.listing.id)],
                        )
                      : null,
                ),
            ],
          ),
          if (shown.length < 2)
            const AppHint('Choisissez deux à quatre annonces.')
          else
            CompareTable(
              titles: [for (final a in shown) a.listing.title],
              rows: compareListings(shown),
              onOpen: (i) => context.go(listingPath(shown[i].listing.id)),
              hint:
                  'En gras : le meilleur. Avant impôt, avec les hypothèses des '
                  'réglages ; une étude figée garde les siennes.',
            ),
        ],
      ],
    );
  }

  static double _rank(ListingAnalysis a) =>
      a.opinion.verdict == Verdict.completer ? -1 : a.score ?? -1;
}

/// Raisons de refus, mois par mois : pour ajuster les réglages soi-même.
class RefusalsPage extends ConsumerWidget {
  const RefusalsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(studySettingsProvider).value ?? StudySettings();
    final months = refusalsByMonth(
      ref.watch(analysesProvider).values,
      goodScore: settings[StudyParam.visitScore],
    );
    final zone = ref.watch(zoneProvider);
    return PageScaffold(
      title: 'Annonces refusées',
      breadcrumbs: const [('Prospection', '/prospection')],
      maxWidth: AppTokens.formWidth,
      children: [
        if (months.isEmpty)
          const EmptyState(
            icon: AppIcons.prospection,
            title: 'Aucun refus',
            message: 'Les annonces écartées et leurs raisons s’affichent ici.',
          )
        else
          const AppHint(
            'Si de bonnes notes sont souvent refusées pour la même raison, '
            'ajustez les hypothèses. Aucun réglage ne change tout seul.',
          ),
        for (final m in months)
          AppSection(
            title: Dates.monthYearCapitalized(m.month.year, m.month.month),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final r in m.reasons) InfoRow(r.label, '${r.count}'),
                if (m.wellRated.isNotEmpty) ...[
                  const SectionTitle('Bien notées, mais refusées'),
                  for (final (i, a) in m.wellRated.indexed)
                    ListingRow(listing: a.listing, zone: zone, first: i == 0),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
