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
    this.subtitleTone = AppTone.neutral,
    this.icon,
    this.leading,
    this.below,
    this.trailing,
    this.onTap,
    this.first = false,
  });

  final String title;
  final String? subtitle;

  /// Retard, manque : colore la précision.
  final AppTone subtitleTone;
  final IconData? icon;

  /// À la place de [icon] : case à cocher…
  final Widget? leading;

  /// Sous le texte (jauge d'avancement…).
  final Widget? below;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// Première ligne d'une liste : filet au-dessus.
  final bool first;

  @override
  Widget build(BuildContext context) {
    final lead = leading ?? (icon == null ? null : Icon(icon));
    return AppRow(
      onTap: onTap,
      topLine: first,
      padding: const EdgeInsets.all(AppSpace.s),
      child: Row(
        children: [
          if (lead != null) ...[lead, const SizedBox(width: AppSpace.m)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.text.titleSmall),
                if (subtitle != null && subtitle!.isNotEmpty)
                  Text(
                    subtitle!,
                    style: context.text.bodySmall?.copyWith(
                      color: subtitleTone.color(context),
                      fontFeatures: AppTheme.tabular,
                    ),
                  ),
                if (below != null) ...[
                  const SizedBox(height: AppSpace.s),
                  below!,
                ],
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: AppSpace.l),
            trailing!,
          ],
        ],
      ),
    );
  }
}

/// Montant et précision, à droite d'une ligne.
class AmountStack extends StatelessWidget {
  const AmountStack(this.value, {super.key, this.detail, this.below});
  final String value;
  final String? detail;
  final Widget? below;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      AmountText(value, style: context.text.titleSmall),
      if (detail != null) AmountText(detail!, style: context.text.bodySmall),
      ?below,
    ],
  );
}

/// Addition détaillée : une ligne par montant, puis le total sous un filet.
class AppSum extends StatelessWidget {
  const AppSum({super.key, required this.rows, required this.total});
  final List<(String, String)> rows;
  final (String, String) total;

  @override
  Widget build(BuildContext context) {
    Widget line((String, String) row, TextStyle? style, Color? label) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(row.$1, style: style?.copyWith(color: label)),
              ),
              const SizedBox(width: AppSpace.m),
              AmountText(row.$2, style: style),
            ],
          ),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.s),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final r in rows)
            line(r, context.text.bodyMedium, context.colors.muted),
          const Divider(height: AppSpace.s),
          line(total, context.text.titleSmall, null),
        ],
      ),
    );
  }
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

/// Entrée de menu compacte : icône fine facultative et libellé.
class AppMenuItem<T> extends PopupMenuItem<T> {
  AppMenuItem({
    super.key,
    required T super.value,
    required String label,
    IconData? icon,
  }) : super(
         height: AppSize.control + AppSpace.xs,
         child: Row(
           mainAxisSize: MainAxisSize.min,
           children: [
             if (icon != null) ...[
               Icon(icon, size: AppSize.icon),
               const SizedBox(width: AppSpace.m),
             ],
             Flexible(child: Text(label)),
           ],
         ),
       );
}

/// Bouton « … » d'une ligne ou d'une page, et son menu.
class AppMenuButton<T> extends StatelessWidget {
  const AppMenuButton({
    super.key,
    required this.items,
    required this.onSelected,
    this.tooltip = 'Actions',
  });
  final List<PopupMenuEntry<T>> items;
  final ValueChanged<T> onSelected;
  final String tooltip;

  @override
  Widget build(BuildContext context) => PopupMenuButton<T>(
    tooltip: tooltip,
    icon: const Icon(AppIcons.more, size: AppSize.icon),
    onSelected: onSelected,
    itemBuilder: (_) => items,
  );
}

/// Information importante dans une page : fond gris clair, icône colorée.
class AppNotice extends StatelessWidget {
  const AppNotice(
    this.text, {
    super.key,
    this.tone = AppTone.neutral,
    this.icon,
    this.action,
  });
  final String text;
  final AppTone tone;
  final IconData? icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpace.m,
      vertical: AppSpace.s + 2,
    ),
    decoration: BoxDecoration(
      color: context.colors.hover,
      borderRadius: BorderRadius.circular(AppSize.radius),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (icon != null || tone != AppTone.neutral) ...[
          Padding(
            // Centre l'icône sur la première ligne de texte (20 px).
            padding: const EdgeInsets.only(top: (20 - AppSize.icon) / 2),
            child: Icon(
              icon ??
                  switch (tone) {
                    AppTone.ok => AppIcons.done,
                    AppTone.bad => AppIcons.blocked,
                    _ => AppIcons.warning,
                  },
              color: tone.color(context),
            ),
          ),
          const SizedBox(width: AppSpace.m),
        ],
        Expanded(child: Text(text, style: context.text.bodyMedium)),
        if (action != null) ...[const SizedBox(width: AppSpace.s), action!],
      ],
    ),
  );
}

/// Carte blanche à filet fin. Réservée à ce qui se déplace (kanban) : le
/// reste des écrans se passe de carte.
class AppCard extends StatefulWidget {
  const AppCard({super.key, required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  State<AppCard> createState() => _AppCardState();
}

class _AppCardState extends State<AppCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final radius = BorderRadius.circular(AppSize.radius);
    return AnimatedContainer(
      duration: AppMotion.fast,
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: radius,
        border: Border.all(color: _hovered ? colors.muted : colors.lineStrong),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: radius,
          hoverColor: Colors.transparent,
          onTap: widget.onTap,
          onHover: (h) => setState(() => _hovered = h),
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.m),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// Une cellule de [AppDataTable].
class AppCell {
  const AppCell(this.text, {this.tone = AppTone.neutral, this.strong = false});
  final String text;
  final AppTone tone;
  final bool strong;
}

/// Tableau de chiffres : première colonne à gauche, les autres à droite,
/// chiffres tabulaires ; défile en largeur si besoin.
class AppDataTable extends StatelessWidget {
  const AppDataTable({
    super.key,
    required this.columns,
    required this.rows,
    this.selected,
    this.onColumnTap,
  });
  final List<String> columns;
  final List<List<AppCell>> rows;

  /// Ligne à mettre en avant (échéance en cours…).
  final int? selected;

  /// Titres de colonnes cliquables (sauf le premier) : ouvre ce qu'ils nomment.
  final ValueChanged<int>? onColumnTap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: box.maxWidth),
        child: DataTable(
          columns: [
            for (final (i, c) in columns.indexed)
              DataColumn(
                numeric: i > 0,
                label: i > 0 && onColumnTap != null
                    ? TextButton(
                        onPressed: () => onColumnTap!(i),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxWidth: AppSize.statusColumn,
                          ),
                          child: Text(c, overflow: TextOverflow.ellipsis),
                        ),
                      )
                    : Text(c),
              ),
          ],
          rows: [
            for (final (i, r) in rows.indexed)
              DataRow(
                selected: i == selected,
                cells: [
                  for (final c in r)
                    DataCell(
                      Text(
                        c.text,
                        style: TextStyle(
                          color: c.tone == AppTone.neutral
                              ? null
                              : c.tone.color(context),
                          fontWeight: c.strong ? FontWeight.w600 : null,
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    ),
  );
}

/// Un point à régler avant de générer un document : bloquant ou à vérifier.
class AppIssue extends StatelessWidget {
  const AppIssue(this.text, {super.key, this.blocking = false});
  final String text;
  final bool blocking;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          blocking ? AppIcons.blocked : AppIcons.warning,
          color: (blocking ? AppTone.bad : AppTone.warn).color(context),
          semanticLabel: blocking ? 'Bloquant' : 'À vérifier',
        ),
        const SizedBox(width: AppSpace.s),
        Expanded(child: Text(text, style: context.text.bodyMedium)),
      ],
    ),
  );
}
