import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../../services/public_http.dart';
import '../listing_providers.dart';
import '../listing_service.dart';
import '../logic/zone.dart';
import '../models/listing.dart';
import 'listing_actions.dart';
import 'zone_bar.dart';

/// Plan IGN, libre et sans clé.
const _tiles =
    'https://data.geopf.fr/wmts?SERVICE=WMTS&REQUEST=GetTile&VERSION=1.0.0'
    '&LAYER=GEOGRAPHICALGRIDSYSTEMS.PLANIGNV2&STYLE=normal&TILEMATRIXSET=PM'
    '&FORMAT=image/png&TILEMATRIX={z}&TILEROW={y}&TILECOL={x}';

/// Carte des annonces, avec le contour de la zone accessible.
class ListingsMapPage extends ConsumerStatefulWidget {
  const ListingsMapPage({super.key});

  @override
  ConsumerState<ListingsMapPage> createState() => _ListingsMapPageState();
}

class _ListingsMapPageState extends ConsumerState<ListingsMapPage> {
  late final _tileProvider = NetworkTileProvider(
    httpClient: ref.read(publicHttpProvider),
    cachingProvider: const DisabledMapCachingProvider(),
    silenceExceptions: true,
  );
  bool _loadingOutline = false;

  @override
  void dispose() {
    _tileProvider.dispose();
    super.dispose();
  }

  Future<void> _loadOutline(int minutes) async {
    setState(() => _loadingOutline = true);
    final error = await ref
        .read(travelProgressProvider.notifier)
        .addOutline(minutes);
    if (!mounted) return;
    setState(() => _loadingOutline = false);
    if (error != null) showMessage(context, error, error: true);
  }

  @override
  Widget build(BuildContext context) {
    final zone = ref.watch(zoneProvider);
    final minutes = ref.watch(zoneMinutesProvider);
    final listings = [
      for (final l in ref.watch(listingsProvider).value ?? const <Listing>[])
        if (l.stage != ListingStage.ecartee) l,
    ];
    final table = zone.table;
    final outline = table?.outlines[minutes];
    return PageScaffold(
      title: 'Carte des annonces',
      breadcrumbs: const [('Prospection', '/prospection')],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              context.pageSide,
              0,
              context.pageSide,
              AppSpace.l,
            ),
            child: ZoneBar(listings: listings),
          ),
          if (table != null)
            Expanded(
              child: Stack(
                children: [
                  _map(context, zone, minutes, listings, outline),
                  if (outline == null)
                    Positioned(
                      top: AppSpace.m,
                      left: AppSpace.m,
                      child: OutlinedButton(
                        onPressed: _loadingOutline
                            ? null
                            : () => _loadOutline(minutes),
                        child: Text(
                          _loadingOutline
                              ? 'Chargement…'
                              : 'Afficher le contour à $minutes min',
                        ),
                      ),
                    ),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: ColoredBox(
                      color: context.colors.background,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpace.xs,
                        ),
                        child: Text('© IGN', style: context.text.labelSmall),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _map(
    BuildContext context,
    Zone zone,
    int minutes,
    List<Listing> listings,
    List<(double, double)>? outline,
  ) {
    final table = zone.table!;
    final colors = context.colors;
    // Plusieurs annonces au même point : un seul repère, avec leur nombre.
    final groups = <LatLng, List<Listing>>{};
    for (final l in listings) {
      final p = l.currentPlace, c = zone.communeOf(l);
      final at = p != null && p.hasPoint
          ? LatLng(p.lat!, p.lon!)
          : c == null
          ? null
          : LatLng(c.lat, c.lon);
      if (at != null) (groups[at] ??= []).add(l);
    }
    bool inside(Listing l) =>
        zone.stateOf(l, maxMinutes: minutes) == ZoneState.inside;
    return FlutterMap(
      options: MapOptions(
        initialCenter: LatLng(table.originLat, table.originLon),
        initialZoom: 11,
        minZoom: 7,
        maxZoom: 18,
        backgroundColor: colors.hover,
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
        ),
      ),
      children: [
        TileLayer(
          urlTemplate: _tiles,
          tileProvider: _tileProvider,
          maxNativeZoom: 18,
        ),
        if (outline != null && outline.length > 2)
          PolygonLayer(
            polygons: [
              Polygon(
                points: [for (final (lon, lat) in outline) LatLng(lat, lon)],
                color: colors.accent.withValues(alpha: 0.1),
                borderColor: colors.accent,
                borderStrokeWidth: 2,
              ),
            ],
          ),
        MarkerLayer(
          markers: [
            Marker(
              point: LatLng(table.originLat, table.originLon),
              width: AppSize.control,
              height: AppSize.control,
              // La pointe sur le lieu, visible même sous une annonce.
              alignment: Alignment.topCenter,
              child: Tooltip(
                message: 'Départ : ${zone.settings.originLabel}',
                child: Icon(AppIcons.pin, size: AppSpace.xl, color: colors.ink),
              ),
            ),
            for (final e in groups.entries)
              Marker(
                point: e.key,
                width: AppSize.controlTouch,
                height: AppSize.controlTouch,
                child: _Pin(
                  listings: e.value,
                  inside: e.value.any(inside),
                  onTap: () => _open(e.value),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Future<void> _open(List<Listing> list) async {
    if (list.length == 1) return context.go(listingPath(list.single.id));
    final id = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('${list.length} annonces ici'),
        content: SizedBox(
          width: AppSize.reading,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (i, l) in list.indexed)
                  AppListRow(
                    first: i == 0,
                    icon: listingIcon(l.type),
                    title: l.title,
                    trailing: AmountText(
                      l.priceCents == null
                          ? 'Prix inconnu'
                          : moneyShort(l.priceCents!),
                    ),
                    onTap: () => Navigator.pop(dialog, l.id),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Fermer'),
          ),
        ],
      ),
    );
    if (id != null && mounted) context.go(listingPath(id));
  }
}

/// Repère : plein dans la zone, clair en dehors ; nombre si plusieurs.
class _Pin extends StatelessWidget {
  const _Pin({
    required this.listings,
    required this.inside,
    required this.onTap,
  });
  final List<Listing> listings;
  final bool inside;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final content = inside ? colors.onAccent : colors.ink;
    final name = listings.length == 1
        ? listings.single.title
        : '${listings.length} annonces';
    return Semantics(
      button: true,
      label: name,
      child: Tooltip(
        message: name,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Center(
            child: Container(
              width: AppSize.control,
              height: AppSize.control,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: inside ? colors.accent : colors.background,
                shape: BoxShape.circle,
                border: Border.all(
                  color: inside ? colors.background : colors.muted,
                  width: 2,
                ),
              ),
              child: listings.length == 1
                  ? Icon(listingIcon(listings.single.type), color: content)
                  : Text(
                      '${listings.length}',
                      style: context.text.labelLarge?.copyWith(color: content),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
