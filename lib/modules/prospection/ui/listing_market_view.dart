import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../listing_providers.dart';
import '../listing_service.dart';
import '../logic/market.dart';
import '../logic/study.dart';
import '../models/listing.dart';
import '../models/market_sales.dart';

/// Moins cher de plus de 10 % : vert ; plus cher de plus de 10 % : rouge.
AppTone gapTone(double gap) => gap < -0.1
    ? AppTone.ok
    : gap > 0.1
    ? AppTone.bad
    : AppTone.neutral;

/// Le prix face aux ventes réelles du secteur.
class ListingMarketView extends ConsumerStatefulWidget {
  const ListingMarketView(this.listing, {super.key});
  final Listing listing;

  @override
  ConsumerState<ListingMarketView> createState() => _ListingMarketViewState();
}

class _ListingMarketViewState extends ConsumerState<ListingMarketView> {
  bool _running = false;

  Future<void> _load() async {
    setState(() => _running = true);
    final ok = await ref
        .read(listingStoreProvider)
        .loadMarket(widget.listing.id);
    if (!mounted) return;
    setState(() => _running = false);
    if (!ok) {
      showMessage(
        context,
        'Les ventes ne répondent pas. Réessayez plus tard.',
        error: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = ref.watch(analysesProvider)[widget.listing.id];
    if (a == null) return const SizedBox.shrink();
    final l = a.listing, m = a.market;
    final loaded = ref.watch(marketSalesProvider).value?[a.cityCode];
    final missing = a.context.frozenAt == null
        ? switch (l) {
            _ when comparableHouse(l.type) == null =>
              'Seules les ventes de maisons et d’appartements se comparent.',
            _ when a.cityCode.isEmpty =>
              'Il manque la commune pour chercher les ventes.',
            _ when l.livingArea == null => 'Il manque la surface habitable.',
            _ when loaded == null => 'Ventes pas encore chargées.',
            _ when a.comparison.needsNearby =>
              '${a.comparison.count} ventes comparables, trop peu : communes '
                  'voisines à charger.',
            _ =>
              '${a.comparison.count} ventes comparables, trop peu pour un '
                  'repère.',
          }
        : 'Aucun repère dans l’étude figée.';
    final canLoad =
        a.context.frozenAt == null &&
        a.cityCode.isNotEmpty &&
        comparableHouse(l.type) != null &&
        (loaded == null || a.comparison.needsNearby);
    String sqm(num cents) => '${moneyShort(cents.round())}/m²';
    return AppSection(
      title: 'Prix face au marché',
      action: canLoad
          ? TextButton(
              onPressed: _running ? null : _load,
              child: Text(_running ? 'Chargement…' : 'Charger les ventes'),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (m == null)
            AppHint(missing)
          else ...[
            if (a.marketGap case final gap?)
              StatusText(
                'Prix affiché : ${gapText(gap)}',
                tone: gapTone(gap),
                detail: sqm(l.pricePerSqmCents!),
                stacked: true,
              ),
            if (a.suspiciouslyLow)
              const AppNotice(
                'Prix très bas : chercher pourquoi.',
                tone: AppTone.warn,
              ),
            if (a.extraArea > 0 && a.usefulGap != null)
              StatusText(
                'Avec les espaces : ${gapText(a.usefulGap!)}',
                tone: gapTone(a.usefulGap!),
                detail: sqm(a.usefulPricePerSqm!),
                stacked: true,
              ),
            if (a.finishedGap case final gap?)
              StatusText(
                'Coût fini : ${Pct.ratio(gap.abs(), digits: 0)} '
                '${gap <= 0 ? 'sous' : 'au-dessus d'}'
                '${gap <= 0 ? ' le' : 'u'} quart haut',
                tone: gapTone(gap),
                detail: '${sqm(a.finishedPricePerSqm!)}, travaux compris',
                stacked: true,
              ),
            const SizedBox(height: AppSpace.s),
            InfoRow('Médiane', sqm(m.medianCents)),
            if (m.lowCents != null && m.highCents != null)
              InfoRow(
                'La moitié des ventes',
                'entre ${sqm(m.lowCents!)} et ${sqm(m.highCents!)}',
              ),
            if (m.from != null && m.to != null)
              InfoRow(
                'Ventes comparables',
                '${m.count}, du ${Dates.day(m.from!)} au ${Dates.day(m.to!)}',
              ),
            if (m.widened.isNotEmpty)
              InfoRow('Recherche élargie', m.widened.join(', ')),
            const AppHint(
              'Ordre de grandeur : les ventes ont plusieurs mois de retard, '
              'ne disent pas l’état du logement et n’incluent pas toujours '
              'les honoraires. Source : ${MarketSales.credit}.',
            ),
          ],
        ],
      ),
    );
  }
}
