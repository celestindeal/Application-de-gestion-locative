import 'package:flutter/material.dart';

import 'theme.dart';
import 'tokens.dart';

/// Page de la refonte : titre, précision grise, actions, contenu défilant sur
/// fond blanc. Remplacera [PageScaffold] écran par écran.
class AppPage extends StatelessWidget {
  const AppPage({
    super.key,
    required this.title,
    required this.children,
    this.subtitle,
    this.actions = const [],
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;

  /// Sections, séparées par [AppSpace.section].
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final wide = context.isWide;
    final side = !wide
        ? AppSpace.l
        : MediaQuery.sizeOf(context).width >= 1200
        ? AppSpace.section
        : AppSpace.xl;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            side,
            wide ? AppSpace.xl + AppSpace.s : AppSpace.l,
            side,
            AppSpace.section + AppSpace.xl,
          ),
          child: Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: AppTokens.pageWidth),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: AppSpace.m,
                          crossAxisAlignment: WrapCrossAlignment.end,
                          children: [
                            Semantics(
                              header: true,
                              child: Text(
                                title,
                                style: context.text.headlineSmall,
                              ),
                            ),
                            if (subtitle != null)
                              Padding(
                                padding: const EdgeInsets.only(
                                  bottom: AppSpace.xs - 1,
                                ),
                                child: Text(
                                  subtitle!,
                                  style: context.text.bodySmall,
                                ),
                              ),
                          ],
                        ),
                      ),
                      ...actions,
                    ],
                  ),
                  const SizedBox(height: AppSpace.xl),
                  for (final (i, child) in children.indexed) ...[
                    if (i > 0)
                      SizedBox(
                        height: wide
                            ? AppSpace.section
                            : AppSpace.xl + AppSpace.s,
                      ),
                    child,
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Section d'une page : un titre et son contenu, sans carte ni bordure.
class AppSection extends StatelessWidget {
  const AppSection({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
    this.controls,
  });

  final String title;
  final Widget child;

  /// Précision alignée à droite (sous le titre sur iPhone).
  final Widget? trailing;

  /// Commandes accolées au titre (mois précédent / suivant…).
  final Widget? controls;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final narrow = box.maxWidth < AppSize.narrowContent;
      final heading = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Semantics(
              header: true,
              child: Text(title, style: context.text.titleMedium),
            ),
          ),
          if (controls != null) ...[
            const SizedBox(width: AppSpace.s),
            controls!,
          ],
        ],
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppSize.control),
            child: Row(
              children: [
                Expanded(child: heading),
                if (trailing != null && !narrow) trailing!,
              ],
            ),
          ),
          if (trailing != null && narrow)
            Align(alignment: Alignment.centerLeft, child: trailing),
          const SizedBox(height: AppSpace.xs),
          child,
        ],
      );
    },
  );
}

/// Un chiffre clé de [MetricsLine].
class Metric {
  const Metric(this.label, this.value, {this.caption, this.onTap});
  final String label;
  final String value;
  final String? caption;
  final VoidCallback? onTap;
}

/// Indicateurs sur une ligne sobre, entre deux filets (2 × 2 sur iPhone).
class MetricsLine extends StatelessWidget {
  const MetricsLine(this.metrics, {super.key});
  final List<Metric> metrics;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final line = BorderSide(color: context.colors.line);
      final narrow = box.maxWidth < AppSize.narrowContent;
      final perRow = narrow ? 2 : metrics.length;
      Widget cell(Metric m, {required bool first}) {
        final content = Padding(
          padding: EdgeInsets.fromLTRB(
            first || narrow
                ? 0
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
              IntrinsicHeight(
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
          ],
        ),
      );
    },
  );
}
