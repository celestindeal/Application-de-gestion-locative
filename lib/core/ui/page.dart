import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'app_icons.dart';
import 'theme.dart';
import 'tokens.dart';

/// Un élément du fil d'Ariane : libellé + route.
typedef Crumb = (String label, String route);

extension PageInsets on BuildContext {
  /// Marge gauche et droite d'une page.
  double get pageSide => !isWide
      ? AppSpace.l
      : hasColumns
      ? AppSpace.section
      : AppSpace.xl;

  /// Espace entre deux sections d'une page.
  double get sectionGap => isWide ? AppSpace.section : AppSpace.xl + AppSpace.s;
}

/// Page de l'application : fil d'Ariane, titre, actions, contenu sur fond
/// blanc. Tous les écrans l'utilisent.
///
/// - [children] : des sections espacées, toute la page défile ;
/// - [body] : l'en-tête reste en place, le contenu gère son défilement
///   (formulaires, onglets, kanban), en général avec [PageContent].
class PageScaffold extends StatelessWidget {
  const PageScaffold({
    super.key,
    required this.title,
    this.subtitle,
    this.breadcrumbs = const [],
    this.actions = const [],
    this.primary,
    this.header,
    this.tabs = const [],
    this.body,
    this.children,
    this.maxWidth = AppTokens.pageWidth,
  }) : assert((body == null) != (children == null));

  final String title;

  /// Précision grise à côté du titre.
  final String? subtitle;
  final List<Crumb> breadcrumbs;

  /// Actions secondaires : boutons texte, icônes, menu « … ».
  final List<Widget> actions;

  /// Action principale de l'écran (une seule).
  final Widget? primary;

  /// Informations sous le titre (statut, adresse…).
  final Widget? header;

  /// Libellés d'onglets, sous l'en-tête. Demande un [DefaultTabController].
  final List<String> tabs;
  final Widget? body;
  final List<Widget>? children;

  /// Largeur maximale de [children].
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final side = context.pageSide;
    final heading = _Heading(
      title: title,
      subtitle: subtitle,
      breadcrumbs: breadcrumbs,
      actions: [...actions, ?primary],
      header: header,
    );
    final top = context.isWide ? AppSpace.xl + AppSpace.s : AppSpace.l;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: children != null
            ? PageContent(
                top: top,
                maxWidth: maxWidth,
                heading: heading,
                spacing: context.sectionGap,
                children: children!,
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      side,
                      top,
                      side,
                      tabs.isEmpty ? AppSpace.l : AppSpace.s,
                    ),
                    child: heading,
                  ),
                  if (tabs.isNotEmpty) AppTabBar(tabs),
                  Expanded(child: body!),
                ],
              ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading({
    required this.title,
    required this.subtitle,
    required this.breadcrumbs,
    required this.actions,
    required this.header,
  });
  final String title;
  final String? subtitle;
  final List<Crumb> breadcrumbs;
  final List<Widget> actions;
  final Widget? header;

  @override
  Widget build(BuildContext context) {
    final wide = context.isWide;
    final buttons = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, a) in actions.indexed) ...[
          if (i > 0) SizedBox(width: wide ? AppSpace.s : AppSpace.xs),
          a,
        ],
      ],
    );
    final heading = Wrap(
      spacing: AppSpace.m,
      crossAxisAlignment: WrapCrossAlignment.end,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: context.text.headlineSmall),
        ),
        if (subtitle != null)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.xs - 1),
            child: Text(subtitle!, style: context.text.bodySmall),
          ),
      ],
    );
    // iPhone : actions à la hauteur du fil d'Ariane, titre sur toute la
    // largeur.
    final onCrumbs = !wide && breadcrumbs.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (breadcrumbs.isNotEmpty)
          Row(
            children: [
              Expanded(child: _Breadcrumbs(breadcrumbs)),
              if (onCrumbs) buttons,
            ],
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: heading),
            if (!onCrumbs && actions.isNotEmpty) ...[
              const SizedBox(width: AppSpace.l),
              buttons,
            ],
          ],
        ),
        if (header != null) ...[const SizedBox(height: AppSpace.xs), header!],
      ],
    );
  }
}

class _Breadcrumbs extends StatelessWidget {
  const _Breadcrumbs(this.crumbs);
  final List<Crumb> crumbs;

  @override
  Widget build(BuildContext context) {
    final wide = context.isWide;
    Widget link(Crumb c, {bool back = false}) => Flexible(
      child: TextButton(
        style: TextButton.styleFrom(
          // Le texte s'aligne sur le titre de la page.
          padding: const EdgeInsets.only(right: AppSpace.xs),
          minimumSize: Size(0, wide ? AppSpace.xl : AppSize.controlTouch),
          backgroundColor: Colors.transparent,
        ),
        onPressed: () => context.go(c.$2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (back) ...[
              const Icon(AppIcons.previous),
              const SizedBox(width: AppSpace.xs),
            ],
            Flexible(child: Text(c.$1, overflow: TextOverflow.ellipsis)),
          ],
        ),
      ),
    );
    // iPhone : un simple retour à la page parente.
    if (!wide) return Row(children: [link(crumbs.last, back: true)]);
    return Row(
      children: [
        for (final (i, c) in crumbs.indexed) ...[
          if (i > 0) ...[
            const Icon(AppIcons.next),
            const SizedBox(width: AppSpace.xs),
          ],
          link(c),
        ],
      ],
    );
  }
}

/// Action principale d'un écran : bouton plein sur ordinateur, bouton rond
/// d'icône dans l'en-tête sur iPhone (jamais de bouton flottant).
class PrimaryAction extends StatelessWidget {
  const PrimaryAction({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon = AppIcons.add,
  });
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => context.isWide
      ? FilledButton.icon(
          onPressed: onPressed,
          icon: Icon(icon),
          label: Text(label),
        )
      : Tooltip(
          message: label,
          child: FilledButton(
            style: FilledButton.styleFrom(padding: EdgeInsets.zero),
            onPressed: onPressed,
            child: Icon(icon, size: AppSize.iconTouch, semanticLabel: label),
          ),
        );
}

/// Contenu défilant d'une page ou d'un onglet, aligné sur le titre.
class PageContent extends StatelessWidget {
  const PageContent({
    super.key,
    required this.children,
    this.spacing = 0,
    this.top = AppSpace.l,
    this.maxWidth = AppTokens.pageWidth,
    this.heading,
  });

  /// Contenu à sections : espacées comme sur une page.
  final List<Widget> children;

  /// Espace entre deux éléments ([PageInsets.sectionGap] entre sections).
  final double spacing;
  final double top;
  final double maxWidth;

  /// En-tête qui défile avec le contenu.
  final Widget? heading;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(
      context.pageSide,
      top,
      context.pageSide,
      AppSpace.section + AppSpace.xl,
    ),
    child: Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (heading != null) ...[
              heading!,
              const SizedBox(height: AppSpace.xl),
            ],
            for (final (i, child) in children.indexed) ...[
              if (i > 0 && spacing > 0) SizedBox(height: spacing),
              child,
            ],
          ],
        ),
      ),
    ),
  );
}

/// Onglets d'une page : texte seul, trait d'accent sous l'onglet courant.
class AppTabBar extends StatelessWidget {
  const AppTabBar(this.labels, {super.key});
  final List<String> labels;

  @override
  Widget build(BuildContext context) => TabBar(
    isScrollable: true,
    tabAlignment: TabAlignment.start,
    padding: EdgeInsets.symmetric(horizontal: context.pageSide),
    tabs: [
      for (final l in labels)
        Tab(
          height: context.isWide ? AppSpace.section : AppSize.controlTouch,
          text: l,
        ),
    ],
  );
}

/// Section d'une page : un titre et son contenu, sans carte ni bordure.
class AppSection extends StatelessWidget {
  const AppSection({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
    this.controls,
    this.action,
  });

  final String title;
  final Widget child;

  /// Précision alignée à droite (sous le titre sur iPhone).
  final Widget? trailing;

  /// Commandes accolées au titre (mois précédent / suivant…).
  final Widget? controls;

  /// Bouton discret, toujours à droite du titre.
  final Widget? action;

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
                if (action != null) ...[
                  const SizedBox(width: AppSpace.s),
                  action!,
                ],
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

/// Sections côte à côte quand la place suffit, l'une sous l'autre sinon.
class SideBySide extends StatelessWidget {
  const SideBySide({
    super.key,
    required this.left,
    required this.right,
    this.leftFlex = 1,
    this.rightFlex = 1,
    this.minWidth = AppSize.wideContent,
  });
  final List<Widget> left;
  final List<Widget> right;
  final int leftFlex;
  final int rightFlex;

  /// Largeur disponible à partir de laquelle on passe côte à côte.
  final double minWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      Widget column(List<Widget> items) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, s) in items.indexed) ...[
            if (i > 0) SizedBox(height: context.sectionGap),
            s,
          ],
        ],
      );
      if (box.maxWidth < minWidth || left.isEmpty || right.isEmpty) {
        return column([...left, ...right]);
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: leftFlex, child: column(left)),
          const SizedBox(width: AppSpace.section),
          Expanded(flex: rightFlex, child: column(right)),
        ],
      );
    },
  );
}
