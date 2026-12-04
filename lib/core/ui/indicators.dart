import 'package:flutter/material.dart';

import 'tokens.dart';

/// Chiffre clé : libellé, valeur, et une précision facultative.
class StatCard extends StatelessWidget {
  const StatCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.caption,
    this.color,
    this.progress,
    this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final String? caption;
  final Color? color;

  /// Jauge facultative entre 0 et 1.
  final double? progress;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = color ?? theme.colorScheme.primary;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(icon, size: 18, color: accent),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      label,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                value,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (progress != null) ...[
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: progress!.clamp(0.0, 1.0),
                    minHeight: 6,
                    color: accent,
                    backgroundColor: accent.withValues(alpha: 0.15),
                  ),
                ),
              ],
              if (caption != null) ...[
                const SizedBox(height: 6),
                Text(
                  caption!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Grille de [StatCard] : 4 colonnes sur ordinateur, 2 sur iPhone.
class StatGrid extends StatelessWidget {
  const StatGrid({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final columns = c.maxWidth >= 900
          ? 4
          : c.maxWidth >= 560
          ? 3
          : 2;
      const gap = 12.0;
      final width = (c.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final child in children) SizedBox(width: width, child: child),
        ],
      );
    },
  );
}

/// Petite étiquette colorée (statut, type…).
class StatusChip extends StatelessWidget {
  const StatusChip(this.label, {super.key, this.color, this.icon});

  final String label;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppTokens.neutral;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: c),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: c, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

/// Une étape de la frise du cycle de vie.
class LifecycleStep {
  const LifecycleStep(this.label, this.icon, this.color);
  final String label;
  final IconData icon;
  final Color color;
}

/// Frise horizontale : étapes passées cochées, étape courante mise en avant.
class LifecycleStepper extends StatelessWidget {
  const LifecycleStepper({
    super.key,
    required this.steps,
    required this.current,
  });

  final List<LifecycleStep> steps;

  /// Index de l'étape courante (au-delà de la dernière = toutes terminées).
  final int current;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.outlineVariant;
    return Row(
      children: [
        for (var i = 0; i < steps.length; i++) ...[
          if (i > 0)
            Expanded(
              child: Container(
                height: 2,
                margin: const EdgeInsets.symmetric(horizontal: 6),
                color: i <= current ? steps[i].color : muted,
              ),
            ),
          _StepDot(
            step: steps[i],
            state: i < current
                ? _StepState.done
                : i == current
                ? _StepState.current
                : _StepState.todo,
          ),
        ],
      ],
    );
  }
}

enum _StepState { done, current, todo }

class _StepDot extends StatelessWidget {
  const _StepDot({required this.step, required this.state});
  final LifecycleStep step;
  final _StepState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active = state != _StepState.todo;
    final color = active ? step.color : theme.colorScheme.outline;
    final compact = !context.isWide;
    return Tooltip(
      message: step.label,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: state == _StepState.current
                  ? color
                  : color.withValues(alpha: active ? 0.15 : 0.08),
            ),
            child: Icon(
              state == _StepState.done ? Icons.check : step.icon,
              size: 16,
              color: state == _StepState.current ? Colors.white : color,
            ),
          ),
          if (!compact || state == _StepState.current) ...[
            const SizedBox(width: 6),
            Text(
              step.label,
              style: theme.textTheme.labelLarge?.copyWith(
                color: active ? color : theme.colorScheme.onSurfaceVariant,
                fontWeight: state == _StepState.current
                    ? FontWeight.w700
                    : FontWeight.w500,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
