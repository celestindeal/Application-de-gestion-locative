import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format.dart';
import '../../../core/platform/file_io.dart';
import '../../../core/ui/ui.dart';
import '../../../data/providers.dart';
import '../../../data/sync/sync_service.dart';
import '../depenses_providers.dart';
import '../expense_migration.dart';
import '../models/expense.dart';

/// Reprise des anciennes charges et factures de chantier, avec sauvegarde
/// avant, rapport avant/après et retour arrière.
class MigrationPage extends ConsumerStatefulWidget {
  const MigrationPage({super.key});

  @override
  ConsumerState<MigrationPage> createState() => _MigrationPageState();
}

class _MigrationPageState extends ConsumerState<MigrationPage> {
  MigrationReport? _report;
  bool _saved = false;
  bool _busy = false;

  Future<void> _backup() async {
    final json = await ref.read(backupServiceProvider).exportJson();
    await FileIO.saveOrShare(
      Uint8List.fromList(utf8.encode(json)),
      'gestion-locative-avant-reprise-${Dates.isoDate(DateTime.now())}.json',
      'application/json',
    );
    if (mounted) setState(() => _saved = true);
  }

  Future<void> _run() async {
    if (ref.read(syncServiceProvider).current.state == SyncState.syncing) {
      showMessage(context, 'Synchronisation en cours, réessayez');
      return;
    }
    setState(() => _busy = true);
    try {
      final report = await ref.read(expenseMigrationProvider).run();
      if (mounted) setState(() => _report = report);
    } catch (e) {
      if (mounted) showMessage(context, 'Reprise arrêtée : $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _undo(int count) async {
    final ok = await confirmDialog(
      context,
      title: 'Annuler la reprise ?',
      message:
          '$count dépense(s) reprise(s) seront retirées, avec ce que vous y '
          'avez complété depuis. Les anciennes charges et factures '
          'réapparaissent telles quelles.',
      confirmLabel: 'Annuler la reprise',
      destructive: true,
    );
    if (!ok) return;
    await ref.read(expenseMigrationProvider).undo();
    if (!mounted) return;
    setState(() => _report = null);
    showMessage(context, 'Reprise annulée');
  }

  @override
  Widget build(BuildContext context) {
    final left = ref.watch(legacyCountProvider);
    final done = (ref.watch(expensesProvider).value ?? const <Expense>[])
        .where(ExpenseMigration.isMigrated)
        .length;
    final r = _report;
    return PageScaffold(
      title: 'Reprise des charges',
      breadcrumbs: const [('Dépenses', '/depenses')],
      children: [
        AppSection(
          title: left == 0 ? 'Tout est repris' : '$left élément(s) à reprendre',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const AppHint(
                'Les anciennes charges et les factures de chantier deviennent '
                'des dépenses « à compléter ». Les originaux sont conservés, '
                'les devis restent dans les chantiers. Les totaux sont '
                'comparés au centime : au moindre écart, rien n’est gardé.',
              ),
              const AppHint(
                'Faites-la une fois tous vos appareils à jour. La date de '
                "paiement d'une facture payée n'était pas connue : celle de "
                'la facture est reprise, à vérifier.',
              ),
              const SizedBox(height: AppSpace.m),
              if (left > 0)
                Wrap(
                  spacing: AppSpace.s,
                  runSpacing: AppSpace.s,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _backup,
                      icon: Icon(_saved ? AppIcons.check : AppIcons.download),
                      label: const Text('1. Sauvegarder'),
                    ),
                    FilledButton(
                      onPressed: _saved && !_busy ? _run : null,
                      child: const Text('2. Reprendre'),
                    ),
                  ],
                ),
              if (done > 0)
                TextButton.icon(
                  onPressed: _busy ? null : () => _undo(done),
                  icon: const Icon(AppIcons.undo),
                  label: Text('Annuler la reprise ($done)'),
                ),
            ],
          ),
        ),
        if (r != null)
          AppSection(
            title: 'Rapport',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppNotice(
                  r.isExact
                      ? 'Aucun écart : ${r.countAfter} éléments, '
                            '${Money.format(r.centsAfter)}.'
                      : "Écart détecté : la reprise n'a pas été gardée.",
                  tone: r.isExact ? AppTone.ok : AppTone.bad,
                ),
                const SizedBox(height: AppSpace.m),
                AppDataTable(
                  columns: const [
                    '',
                    'Avant',
                    'Après',
                    'Total avant',
                    'Total après',
                  ],
                  rows: [
                    for (final x in r.rows)
                      [
                        AppCell(x.label),
                        AppCell('${x.countBefore}'),
                        AppCell('${x.countAfter}'),
                        AppCell(Money.format(x.centsBefore)),
                        AppCell(
                          Money.format(x.centsAfter),
                          tone: x.isExact ? AppTone.neutral : AppTone.bad,
                        ),
                      ],
                    [
                      const AppCell('Total', strong: true),
                      AppCell('${r.countBefore}', strong: true),
                      AppCell('${r.countAfter}', strong: true),
                      AppCell(Money.format(r.centsBefore), strong: true),
                      AppCell(Money.format(r.centsAfter), strong: true),
                    ],
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}
