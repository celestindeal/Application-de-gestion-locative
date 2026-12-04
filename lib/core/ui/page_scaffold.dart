import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'tokens.dart';

/// Un élément du fil d'Ariane : libellé + route (null = page courante).
typedef Crumb = (String label, String? route);

/// Squelette commun des pages : titre, fil d'Ariane, actions, largeur
/// maximale du contenu. Toutes les nouvelles pages l'utilisent.
class PageScaffold extends StatelessWidget {
  const PageScaffold({
    super.key,
    required this.title,
    required this.body,
    this.breadcrumbs = const [],
    this.actions = const [],
    this.floatingActionButton,
    this.bottom,
    this.maxWidth = AppTokens.pageWidth,
    this.scrollable = false,
  });

  final String title;
  final Widget body;
  final List<Crumb> breadcrumbs;
  final List<Widget> actions;
  final Widget? floatingActionButton;
  final PreferredSizeWidget? bottom;
  final double maxWidth;

  /// Enveloppe [body] dans un défilement vertical.
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget content = Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: body,
      ),
    );
    if (scrollable) {
      content = SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 96),
        child: content,
      );
    }
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: breadcrumbs.isEmpty ? kToolbarHeight : 64,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (breadcrumbs.isNotEmpty)
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final (label, route) in breadcrumbs) ...[
                    InkWell(
                      onTap: route == null ? null : () => context.go(route),
                      child: Text(
                        label,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right,
                      size: 14,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ],
                ],
              ),
            Text(title, overflow: TextOverflow.ellipsis),
          ],
        ),
        actions: [...actions, const SizedBox(width: 8)],
        bottom: bottom,
      ),
      floatingActionButton: floatingActionButton,
      body: content,
    );
  }
}

/// Carte à titre, pour regrouper un bloc d'informations.
class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(16, 0, 16, 16),
  });

  final String title;
  final Widget child;
  final Widget? trailing;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (trailing != null) trailing! else const SizedBox(height: 40),
              ],
            ),
          ),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}
