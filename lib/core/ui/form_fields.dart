import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../format.dart';
import 'app_icons.dart';
import 'theme.dart';
import 'tokens.dart';

/// Champs de formulaire réutilisables, homogènes dans toute l'application :
/// libellé au-dessus, champ de la hauteur d'un bouton.

/// Libellé et champ.
class AppField extends StatelessWidget {
  const AppField({
    super.key,
    required this.label,
    required this.child,
    this.required = false,
  });
  final String label;
  final Widget child;
  final bool required;

  @override
  Widget build(BuildContext context) {
    final text = required ? '$label *' : label;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.s),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(child: Text(text, style: context.text.labelMedium)),
          const SizedBox(height: AppSpace.xs),
          Semantics(label: text, child: child),
        ],
      ),
    );
  }
}

class AppTextField extends StatelessWidget {
  const AppTextField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.required = false,
    this.keyboardType,
    this.maxLines = 1,
    this.validator,
    this.inputFormatters,
    this.suffixText,
    this.suffixIcon,
    this.helper,
    this.obscure = false,
    this.autofillHints,
    this.onChanged,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final bool required;
  final TextInputType? keyboardType;
  final int maxLines;
  final String? Function(String?)? validator;
  final List<TextInputFormatter>? inputFormatters;
  final String? suffixText;
  final Widget? suffixIcon;

  /// Aide permanente sous le champ.
  final String? helper;

  /// Saisie masquée (clé, mot de passe).
  final bool obscure;
  final Iterable<String>? autofillHints;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) => AppField(
    label: label,
    required: required,
    child: TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      maxLines: maxLines,
      minLines: maxLines > 1 ? 2 : 1,
      inputFormatters: inputFormatters,
      autofillHints: autofillHints,
      obscureText: obscure,
      autocorrect: !obscure,
      enableSuggestions: !obscure,
      onChanged: onChanged,
      decoration: InputDecoration(
        hintText: hint,
        hintMaxLines: maxLines,
        suffixText: suffixText,
        suffixIcon: suffixIcon,
        helperText: helper,
        helperMaxLines: 3,
      ),
      validator: (v) {
        if (required && (v == null || v.trim().isEmpty)) {
          return 'Champ obligatoire';
        }
        return validator?.call(v);
      },
    ),
  );
}

class MoneyField extends StatelessWidget {
  const MoneyField({
    super.key,
    required this.controller,
    required this.label,
    this.required = false,
  });

  final TextEditingController controller;
  final String label;
  final bool required;

  @override
  Widget build(BuildContext context) => AppTextField(
    controller: controller,
    label: label,
    required: required,
    suffixText: '€',
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9,. ]'))],
    validator: (v) {
      if (v == null || v.trim().isEmpty) return null;
      return Money.parse(v) == null ? 'Montant invalide' : null;
    },
  );
}

class DateField extends StatelessWidget {
  const DateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.required = false,
    this.clearable = false,
  });

  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;
  final bool required;
  final bool clearable;

  @override
  Widget build(BuildContext context) => AppField(
    label: label,
    required: required,
    child: InkWell(
      borderRadius: BorderRadius.circular(AppSize.radius),
      onTap: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: value ?? DateTime.now(),
          firstDate: DateTime(1900),
          lastDate: DateTime(2100),
        );
        if (picked != null) onChanged(picked);
      },
      child: InputDecorator(
        decoration: InputDecoration(
          suffixIcon: clearable && value != null
              ? IconButton(
                  tooltip: 'Effacer',
                  icon: const Icon(AppIcons.close),
                  onPressed: () => onChanged(null),
                )
              : const Icon(AppIcons.date),
        ),
        child: Text(
          value == null ? '—' : Dates.day(value!),
          style: context.text.bodyMedium?.copyWith(
            fontFeatures: AppTheme.tabular,
          ),
        ),
      ),
    ),
  );
}

/// Champs côte à côte sur grand écran, empilés sur téléphone.
class FieldRow extends StatelessWidget {
  const FieldRow({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      if (c.maxWidth < AppSize.fieldRow) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(width: AppSpace.l),
            Expanded(child: children[i]),
          ],
        ],
      );
    },
  );
}

/// Dans une [FieldRow], aligne une commande sans libellé (bouton, case) sur
/// les champs voisins.
class FieldAligned extends StatelessWidget {
  const FieldAligned({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: MediaQuery.sizeOf(context).width < AppSize.narrowContent
        ? const EdgeInsets.symmetric(vertical: AppSpace.xs)
        // Hauteur du libellé (20 px) et de son espacement.
        : const EdgeInsets.only(top: AppSpace.s + 20 + AppSpace.xs),
    child: Align(alignment: Alignment.centerLeft, child: child),
  );
}

String? emailValidator(String? v) {
  if (v == null || v.trim().isEmpty) return null;
  final ok = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v.trim());
  return ok ? null : 'Adresse e-mail invalide';
}

/// Liste déroulante alignée sur les champs de saisie : [items] associe
/// chaque valeur à son libellé.
class AppDropdown<T> extends StatelessWidget {
  const AppDropdown({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.validator,
    this.required = false,
  });

  final String label;
  final T value;
  final Map<T, String> items;
  final ValueChanged<T?> onChanged;
  final String? Function(T?)? validator;
  final bool required;

  @override
  Widget build(BuildContext context) => AppField(
    label: label,
    required: required,
    child: DropdownButtonFormField<T>(
      initialValue: value,
      isExpanded: true,
      style: context.text.bodyMedium,
      icon: const Icon(AppIcons.expand),
      iconSize: AppSize.icon,
      borderRadius: BorderRadius.circular(AppSize.radiusLarge),
      decoration: appDropdownDecoration(context),
      validator: validator,
      items: [
        for (final e in items.entries)
          DropdownMenuItem(
            value: e.key,
            child: Text(e.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged,
    ),
  );
}

/// La liste réserve 24 px à son contenu : marges réduites pour garder la
/// hauteur d'un bouton.
InputDecoration appDropdownDecoration(BuildContext context) => InputDecoration(
  contentPadding: EdgeInsets.symmetric(
    horizontal: AppSpace.s,
    vertical: context.isWide ? AppSpace.xs : AppSpace.s + 2,
  ),
);

/// Interrupteur avec son libellé : toute la ligne est cliquable.
class AppSwitch extends StatelessWidget {
  const AppSwitch({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => _ToggleRow(
    title: title,
    subtitle: subtitle,
    onTap: () => onChanged(!value),
    control: SizedBox(
      width: AppSpace.xl + AppSpace.s,
      height: 20,
      child: FittedBox(
        child: Switch(value: value, onChanged: onChanged),
      ),
    ),
  );
}

/// Case à cocher avec son libellé : toute la ligne est cliquable.
class AppCheck extends StatelessWidget {
  const AppCheck({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => _ToggleRow(
    title: title,
    subtitle: subtitle,
    onTap: () => onChanged(!value),
    control: SizedBox.square(
      dimension: 20,
      child: Checkbox(value: value, onChanged: (v) => onChanged(v ?? false)),
    ),
  );
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    required this.title,
    required this.subtitle,
    required this.onTap,
    required this.control,
  });
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final Widget control;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        canRequestFocus: false,
        borderRadius: BorderRadius.circular(AppSize.radius),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
            vertical: context.isWide ? AppSpace.xs + 2 : AppSpace.m,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              control,
              const SizedBox(width: AppSpace.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: context.text.bodyMedium),
                    if (subtitle != null)
                      Text(subtitle!, style: context.text.bodySmall),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Choix court entre quelques valeurs, toutes visibles.
class AppSegments<T> extends StatelessWidget {
  const AppSegments({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
  });
  final T value;
  final Map<T, String> items;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => SegmentedButton<T>(
    showSelectedIcon: false,
    segments: [
      for (final e in items.entries)
        ButtonSegment(value: e.key, label: Text(e.value)),
    ],
    selected: {value},
    onSelectionChanged: (v) => onChanged(v.first),
  );
}

/// Champ de recherche d'une liste.
class AppSearchField extends StatelessWidget {
  const AppSearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.autofocus = false,
  });
  final TextEditingController controller;
  final String hint;

  /// Appelé à la saisie et à l'effacement.
  final VoidCallback onChanged;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    autofocus: autofocus,
    onChanged: (_) => onChanged(),
    decoration: InputDecoration(
      hintText: hint,
      prefixIcon: const Icon(AppIcons.search),
      suffixIcon: controller.text.isEmpty
          ? null
          : IconButton(
              tooltip: 'Effacer',
              onPressed: () {
                controller.clear();
                onChanged();
              },
              icon: const Icon(AppIcons.close),
            ),
    ),
  );
}
