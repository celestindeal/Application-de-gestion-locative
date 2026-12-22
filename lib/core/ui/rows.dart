import 'package:flutter/material.dart';

import 'app_icons.dart';
import 'theme.dart';

/// Sens d'un statut : seul usage du vert, de l'orange et du rouge.
enum AppTone {
  neutral,
  ok,
  warn,
  bad;

  Color color(BuildContext context) => switch (this) {
    neutral => context.colors.muted,
    ok => context.colors.ok,
    warn => context.colors.warn,
    bad => context.colors.bad,
  };
}

/// Statut : pastille de couleur, libellé, précision grise.
class StatusText extends StatelessWidget {
  const StatusText(
    this.label, {
    super.key,
    required this.tone,
    this.detail,
    this.stacked = false,
  });

  final String label;
  final AppTone tone;
  final String? detail;

  /// Précision sous le libellé plutôt qu'à côté.
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final name = Text(label, style: context.text.bodyMedium);
    final more = detail == null
        ? null
        : Text(
            detail!,
            style: context.text.bodySmall?.copyWith(
              fontFeatures: AppTheme.tabular,
            ),
          );
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          // Centre la pastille sur la première ligne de texte (20 px).
          padding: const EdgeInsets.only(top: (20 - AppSize.dot) / 2),
          child: Container(
            width: AppSize.dot,
            height: AppSize.dot,
            decoration: BoxDecoration(
              color: tone.color(context),
              shape: BoxShape.circle,
            ),
          ),
        ),
        const SizedBox(width: AppSpace.s),
        Flexible(
          child: more == null
              ? name
              : stacked
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [name, more],
                )
              : Wrap(spacing: AppSpace.s, children: [name, more]),
        ),
      ],
    );
  }
}

/// Ligne de liste ou de tableau : filet fin, fond au survol.
class AppRow extends StatelessWidget {
  const AppRow({
    super.key,
    required this.child,
    this.onTap,
    this.minHeight = AppSize.row,
    this.topLine = false,
    this.padding = const EdgeInsets.symmetric(
      horizontal: AppSpace.s,
      vertical: AppSpace.xs,
    ),
  });

  final Widget child;
  final VoidCallback? onTap;
  final double minHeight;

  /// Filet aussi au-dessus (première ligne d'une liste sans en-tête).
  final bool topLine;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final line = BorderSide(color: context.colors.line);
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border(top: topLine ? line : BorderSide.none, bottom: line),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          // Sans action, la ligne réagit quand même au survol.
          onTap: onTap ?? () {},
          canRequestFocus: onTap != null,
          excludeFromSemantics: onTap == null,
          mouseCursor: onTap == null ? SystemMouseCursors.basic : null,
          hoverColor: context.colors.hover,
          hoverDuration: AppMotion.fast,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minHeight),
            child: Padding(
              padding: padding,
              child: Align(
                alignment: Alignment.centerLeft,
                heightFactor: 1,
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Ligne simple : icône facultative, titre, précision, élément à droite.
class AppListRow extends StatelessWidget {
  const AppListRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.trailing,
    this.onTap,
    this.first = false,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool first;

  @override
  Widget build(BuildContext context) => AppRow(
    onTap: onTap,
    topLine: first,
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpace.s,
      vertical: AppSpace.s,
    ),
    child: Row(
      children: [
        if (icon != null) ...[Icon(icon), const SizedBox(width: AppSpace.m)],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: context.text.titleSmall),
              if (subtitle != null)
                Text(subtitle!, style: context.text.bodySmall),
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: AppSpace.l), trailing!],
      ],
    ),
  );
}

/// Montant ou nombre dans une colonne : à droite, chiffres tabulaires.
class AmountText extends StatelessWidget {
  const AmountText(this.value, {super.key, this.style});
  final String value;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Text(
    value,
    textAlign: TextAlign.right,
    softWrap: false,
    style: (style ?? context.text.bodyMedium)?.copyWith(
      fontFeatures: AppTheme.tabular,
    ),
  );
}

/// Entrée de menu compacte : icône fine et libellé.
class AppMenuItem<T> extends PopupMenuItem<T> {
  AppMenuItem({
    super.key,
    required T super.value,
    required IconData icon,
    required String label,
  }) : super(
         height: AppSize.control + AppSpace.xs,
         child: Row(
           mainAxisSize: MainAxisSize.min,
           children: [
             Icon(icon, size: AppSize.icon),
             const SizedBox(width: AppSpace.m),
             Flexible(child: Text(label)),
           ],
         ),
       );
}

/// Bouton « … » d'une ligne.
const appMenuIcon = Icon(AppIcons.more, size: AppSize.icon);
