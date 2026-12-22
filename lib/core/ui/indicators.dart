import 'package:flutter/material.dart';

import 'app_icons.dart';
import 'rows.dart';
import 'theme.dart';

/// Un chiffre clé de [MetricsLine].
class Metric {
  const Metric(
    this.label,
    this.value, {
    this.caption,
    this.onTap,
    this.tone = AppTone.neutral,
  });
  final String label;
  final String value;
  final String? caption;
  final VoidCallback? onTap;

  /// Colore la valeur, seulement si elle signale un problème.
  final AppTone tone;
}

/// Indicateurs sur une ligne sobre, entre deux filets (deux par ligne sur
/// iPhone, quatre au plus sur ordinateur).
class MetricsLine extends StatelessWidget {
  const MetricsLine(this.metrics, {super.key});
  final List<Metric> metrics;

  static const _maxPerRow = 4;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final line = BorderSide(color: context.colors.line);
      final narrow = box.maxWidth < AppSize.narrowContent;
      // Trois indicateurs tiennent sur une ligne dans une demi-page.
      final perRow =
          narrow && !(metrics.length == 3 && box.maxWidth >= AppSize.reading)
          ? 2
          : metrics.length.clamp(1, _maxPerRow);
      Widget cell(Metric m, {required bool first}) {
        final content = Padding(
          padding: EdgeInsets.fromLTRB(
            first
                ? 0
                : narrow
                ? AppSpace.s
                : box.maxWidth >= AppSize.wideContent
                ? AppSpace.xl
                : AppSpace.m,
            AppSpace.m,
            0,
            AppSpace.m,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(m.label, style: context.text.bodySmall),
              Text(
                m.value,
                style: context.text.titleLarge?.copyWith(
                  fontFeatures: AppTheme.tabular,
                  color: m.tone == AppTone.neutral
                      ? null
                      : m.tone.color(context),
                ),
              ),
              if (m.caption != null)
                Text(m.caption!, style: context.text.bodySmall),
            ],
          ),
        );
        return DecoratedBox(
          decoration: BoxDecoration(
            border: first || narrow ? null : Border(left: line),
          ),
          child: m.onTap == null
              ? content
              : Material(
                  type: MaterialType.transparency,
                  child: InkWell(onTap: m.onTap, child: content),
                ),
        );
      }

      return Container(
        decoration: BoxDecoration(
          border: Border(top: line, bottom: line),
        ),
        child: Column(
          children: [
            for (var i = 0; i < metrics.length; i += perRow)
              DecoratedBox(
                decoration: BoxDecoration(
                  border: i == 0 || narrow ? null : Border(top: line),
                ),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var k = i; k < i + perRow; k++)
                        Expanded(
                          child: k < metrics.length
                              ? cell(metrics[k], first: k == i)
                              : const SizedBox.shrink(),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}

/// Jauge fine entre 0 et 1 (avancement, part engagée).
class AppProgress extends StatelessWidget {
  const AppProgress(this.value, {super.key, this.tone = AppTone.neutral});
  final double value;
  final AppTone tone;

  @override
  Widget build(BuildContext context) => LinearProgressIndicator(
    value: value.clamp(0, 1).toDouble(),
    color: tone == AppTone.neutral ? null : tone.color(context),
    borderRadius: BorderRadius.circular(AppSpace.xs),
  );
}

/// Avancement par étapes : un trait par étape, l'étape courante en gras.
/// [current] au-delà de la dernière = tout est terminé.
class AppSteps extends StatelessWidget {
  const AppSteps(this.labels, {super.key, required this.current});
  final List<String> labels;
  final int current;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final colors = context.colors;
      // Libellés seulement s'ils tiennent ; sinon l'étape courante seule.
      final roomy = box.maxWidth / labels.length >= 96;
      final now = current.clamp(0, labels.length - 1);
      return Semantics(
        label: 'Étape ${now + 1} sur ${labels.length} : ${labels[now]}',
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, label) in labels.indexed) ...[
                  if (i > 0) const SizedBox(width: AppSpace.xs),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          height: AppSpace.xs - 1,
                          decoration: BoxDecoration(
                            color: i <= current ? colors.accent : colors.line,
                            borderRadius: BorderRadius.circular(AppSpace.xs),
                          ),
                        ),
                        if (roomy) ...[
                          const SizedBox(height: AppSpace.xs),
                          Text(
                            label,
                            style: i == current
                                ? context.text.labelLarge
                                : context.text.bodySmall,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
            if (!roomy) ...[
              const SizedBox(height: AppSpace.xs),
              Text(
                '${labels[now]} · étape ${now + 1} sur ${labels.length}',
                style: context.text.bodySmall,
              ),
            ],
          ],
        ),
      );
    },
  );
}

/// Appréciation sur 5. Avec [onChanged], chaque étoile est un bouton
/// (recliquer la note l'efface).
class AppRating extends StatelessWidget {
  const AppRating(this.value, {super.key, this.onChanged});
  final int value;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) {
    if (onChanged == null) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(AppIcons.star, semanticLabel: 'Appréciation'),
          const SizedBox(width: AppSpace.xs),
          Text(
            '$value/5',
            style: context.text.bodySmall?.copyWith(
              fontFeatures: AppTheme.tabular,
            ),
          ),
        ],
      );
    }
    Widget star(int k) => Icon(
      AppIcons.star,
      size: AppSize.iconTouch,
      color: k <= value ? context.colors.accent : context.colors.lineStrong,
    );
    return Semantics(
      label: '$value sur 5',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var k = 1; k <= 5; k++)
            IconButton(
              tooltip: '$k / 5',
              onPressed: () => onChanged!(value == k ? 0 : k),
              icon: star(k),
            ),
        ],
      ),
    );
  }
}
