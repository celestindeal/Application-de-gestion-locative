import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/ui/ui.dart';
import '../listing_providers.dart';
import '../listing_service.dart';
import '../models/listing.dart';
import '../models/prospect_settings.dart';

const prospectSettingsPath = '/prospection/annonces/reglages';

/// Curseur de temps en voiture : filtre la table des trajets déjà calculée,
/// sans aucun appel réseau, et dit ce qu'on gagne ou perd à chaque cran.
class ZoneBar extends ConsumerWidget {
  const ZoneBar({super.key, required this.listings});

  /// Annonces comptées (non écartées).
  final List<Listing> listings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final zone = ref.watch(zoneProvider);
    final s = zone.settings;
    final progress = ref.watch(travelProgressProvider);
    if (!s.hasOrigin || zone.table == null) {
      if (progress.running) return TravelProgressView(progress);
      return AppNotice(
        s.hasOrigin
            ? 'Calculez les temps de trajet pour trier les annonces par '
                  'distance.'
            : 'Choisissez un point de départ pour trier les annonces par temps '
                  'de trajet.',
        icon: AppIcons.options,
        action: OutlinedButton(
          onPressed: () => context.go(prospectSettingsPath),
          child: const Text('Régler la zone'),
        ),
      );
    }
    final minutes = ref.watch(zoneMinutesProvider);
    final cursor = ref.read(zoneCursorProvider.notifier);
    final here = zone.countInside(listings, minutes);
    String step(int to) {
      if (to < ProspectSettings.minMinutes ||
          to > ProspectSettings.topMinutes) {
        return '';
      }
      final d = zone.countInside(listings, to) - here;
      return '$to\u00a0min\u00a0: ${d > 0
          ? '+'
          : d < 0
          ? '−'
          : '±'}${d.abs()}';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Jusqu’à $minutes min en voiture',
                style: context.text.titleSmall?.copyWith(
                  fontFeatures: AppTheme.tabular,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: () => context.go(prospectSettingsPath),
              icon: const Icon(AppIcons.options),
              label: const Text('Réglages'),
            ),
          ],
        ),
        LayoutBuilder(
          builder: (context, box) {
            final slider = Slider(
              min: ProspectSettings.minMinutes.toDouble(),
              max: ProspectSettings.topMinutes.toDouble(),
              divisions:
                  ProspectSettings.topMinutes - ProspectSettings.minMinutes,
              value: minutes.toDouble(),
              semanticFormatterCallback: (v) => '${v.round()} minutes',
              onChanged: (v) => cursor.move(v.round()),
              onChangeEnd: (v) => cursor.save(v.round()),
            );
            final shortcuts = Row(
              mainAxisSize: MainAxisSize.min,
              spacing: AppSpace.s,
              children: [
                for (final m in ProspectSettings.shortcuts)
                  ChoiceChip(
                    label: Text('$m min'),
                    selected: minutes == m,
                    onSelected: (_) => cursor.save(m),
                  ),
              ],
            );
            return box.maxWidth < AppSize.narrowContent
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [slider, shortcuts],
                  )
                : Row(
                    children: [
                      Expanded(child: slider),
                      const SizedBox(width: AppSpace.l),
                      shortcuts,
                    ],
                  );
          },
        ),
        const SizedBox(height: AppSpace.xs),
        Text(
          [
            '$here annonce${here > 1 ? 's' : ''} à suivre dans la zone',
            step(minutes - 1),
            step(minutes + 1),
            if (s.excluded.isNotEmpty)
              '${s.excluded.length} commune${s.excluded.length > 1 ? 's' : ''} '
                  'exclue${s.excluded.length > 1 ? 's' : ''}',
          ].where((t) => t.isNotEmpty).join(' · '),
          style: context.text.bodySmall?.copyWith(
            fontFeatures: AppTheme.tabular,
          ),
        ),
      ],
    );
  }
}

/// Avancement ou résultat du calcul des trajets.
class TravelProgressView extends StatelessWidget {
  const TravelProgressView(this.progress, {super.key});
  final TravelProgress progress;

  @override
  Widget build(BuildContext context) {
    final p = progress;
    if (!p.running) {
      return p.message.isEmpty
          ? const SizedBox.shrink()
          : AppNotice(p.message, tone: p.failed ? AppTone.warn : AppTone.ok);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          p.total == 0 ? p.message : '${p.message} ${p.done} sur ${p.total}',
          style: context.text.bodySmall?.copyWith(
            fontFeatures: AppTheme.tabular,
          ),
        ),
        const SizedBox(height: AppSpace.s),
        AppProgress(p.total == 0 ? 0 : p.done / p.total),
      ],
    );
  }
}
