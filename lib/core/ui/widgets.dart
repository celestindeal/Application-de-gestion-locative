import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'rows.dart';
import 'theme.dart';

/// Écran ou section sans contenu : une phrase utile et une action discrète.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.l,
        vertical: AppSpace.section,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: AppSize.reading),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: AppSpace.xl),
            const SizedBox(height: AppSpace.m),
            Text(
              title,
              style: context.text.titleMedium,
              textAlign: TextAlign.center,
            ),
            if (message != null) ...[
              const SizedBox(height: AppSpace.xs),
              Text(
                message!,
                style: context.text.bodyMedium?.copyWith(
                  color: context.colors.muted,
                ),
                textAlign: TextAlign.center,
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: AppSpace.l),
              action!,
            ],
          ],
        ),
      ),
    ),
  );
}

/// Attente de données : discrète, au centre.
class AppLoading extends StatelessWidget {
  const AppLoading({super.key});

  @override
  Widget build(BuildContext context) => const Center(
    child: Padding(
      padding: EdgeInsets.all(AppSpace.xl),
      child: SizedBox.square(
        dimension: AppSpace.xl,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
    ),
  );
}

/// Affiche chargement / erreur / données d'un AsyncValue.
class AsyncView<T> extends StatelessWidget {
  const AsyncView({super.key, required this.value, required this.builder});
  final AsyncValue<T> value;
  final Widget Function(T data) builder;

  @override
  Widget build(BuildContext context) => value.when(
    data: builder,
    loading: () => const AppLoading(),
    error: (e, _) => Padding(
      padding: const EdgeInsets.all(AppSpace.xl),
      child: AppNotice('Erreur : $e', tone: AppTone.bad),
    ),
  );
}

/// Titre de section dans un formulaire ou une longue liste.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing, this.first = false});
  final String text;
  final Widget? trailing;

  /// En tête de page : sans espace au-dessus.
  final bool first;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(
      top: first ? 0 : AppSpace.xl + AppSpace.s,
      bottom: AppSpace.xs,
    ),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(text, style: context.text.titleMedium),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

/// Ligne « libellé, valeur » des fiches. Rien si la valeur est vide.
class InfoRow extends StatelessWidget {
  const InfoRow(this.label, this.value, {super.key});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: AppSize.infoLabel,
            child: Text(
              label,
              style: context.text.bodyMedium?.copyWith(
                color: context.colors.muted,
              ),
            ),
          ),
          const SizedBox(width: AppSpace.m),
          Expanded(
            child: Text(
              value,
              style: context.text.bodyMedium?.copyWith(
                fontFeatures: AppTheme.tabular,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Texte d'aide ou précision, en gris.
class AppHint extends StatelessWidget {
  const AppHint(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
    child: Text(text, style: context.text.bodySmall),
  );
}

Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Confirmer',
  bool destructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: AppSize.reading),
        child: Text(message),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Annuler'),
        ),
        FilledButton(
          style: destructive
              ? FilledButton.styleFrom(
                  backgroundColor: context.colors.bad,
                  foregroundColor: context.colors.background,
                )
              : null,
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

void showMessage(BuildContext context, String message, {bool error = false}) {
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        message,
        style: error
            ? context.text.bodyMedium?.copyWith(
                color: context.colors.background,
              )
            : null,
      ),
      backgroundColor: error ? context.colors.bad : null,
      closeIconColor: error ? context.colors.background : null,
      duration: Duration(seconds: error ? 8 : 4),
      showCloseIcon: true,
    ),
  );
}
