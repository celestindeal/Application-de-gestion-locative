import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../../domain/compta/accounts.dart';
import '../../depenses/ui/expenses_page.dart' show ReasonDialog;
import '../comptabilite_providers.dart';
import '../logic/ledger_build.dart';
import '../models/journal_entry.dart';

/// Annule une écriture validée, après avoir demandé pourquoi.
Future<void> reverseEntry(
  BuildContext context,
  WidgetRef ref,
  JournalEntry e,
) async {
  final reason = await showDialog<String>(
    context: context,
    builder: (_) => ReasonDialog(
      title: "Annuler l'écriture ${e.reference} ?",
      label: 'Motif',
    ),
  );
  if (reason == null || reason.isEmpty || !context.mounted) return;
  await _guard(
    context,
    () => ref
        .read(ledgerServiceProvider)
        .reverse(e, reason: reason, date: DateUtils.dateOnly(DateTime.now())),
    'Écriture annulée par une écriture inverse',
  );
}

Future<void> _guard(
  BuildContext context,
  Future<void> Function() run,
  String success,
) async {
  try {
    await run();
    if (context.mounted) showMessage(context, success);
  } catch (e) {
    if (context.mounted) showMessage(context, '$e', error: true);
  }
}

/// Détail d'une écriture, en débit et crédit.
Future<void> showEntry(
  BuildContext context,
  WidgetRef ref,
  JournalEntry e, {
  required bool cancelled,
}) async {
  final action = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(e.label),
      content: SizedBox(
        width: AppSize.reading,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppHint(
                [
                  e.isValidated ? e.reference : 'Brouillard',
                  e.journal.label,
                  Dates.day(e.date),
                  if (e.piece.isNotEmpty) 'pièce ${e.piece}',
                ].join(' · '),
              ),
              if (e.note.isNotEmpty) AppHint('Motif : ${e.note}'),
              AppDataTable(
                columns: const ['Compte', 'Débit', 'Crédit'],
                rows: [
                  for (final l in e.lines)
                    [
                      AppCell(
                        '${l.account} ${Accounts.label(l.account)}'
                        '${l.auxLabel.isEmpty ? '' : ' · ${l.auxLabel}'}',
                      ),
                      AppCell(
                        l.debitCents == 0 ? '' : Money.format(l.debitCents),
                      ),
                      AppCell(
                        l.creditCents == 0 ? '' : Money.format(l.creditCents),
                      ),
                    ],
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (e.isValidated &&
            !cancelled &&
            e.reversesId.isEmpty &&
            e.origin != EntryOrigin.cloture)
          TextButton(
            onPressed: () => Navigator.pop(context, 'annuler'),
            child: const Text("Annuler l'écriture"),
          ),
        if (!e.isValidated && e.origin == EntryOrigin.manuelle) ...[
          TextButton(
            onPressed: () => Navigator.pop(context, 'supprimer'),
            child: const Text('Supprimer'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'modifier'),
            child: const Text('Modifier'),
          ),
        ],
        if (sourceRoute(e) != null)
          TextButton(
            onPressed: () => Navigator.pop(context, 'source'),
            child: const Text("Voir l'origine"),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Fermer'),
        ),
      ],
    ),
  );
  if (action == null || !context.mounted) return;
  switch (action) {
    case 'annuler':
      await reverseEntry(context, ref, e);
    case 'supprimer':
      await ref.read(manualEntryRepositoryProvider).delete(e.id);
    case 'modifier':
      context.go('/comptabilite/${e.companyId}/ecriture?modifier=${e.id}');
    case 'source':
      context.go(sourceRoute(e)!);
  }
}

/// Fiche à l'origine d'une écriture.
String? sourceRoute(JournalEntry e) => switch (e.origin) {
  EntryOrigin.depense ||
  EntryOrigin.depensePaiement => '/depenses/${e.originId}',
  EntryOrigin.ouverture => '/comptabilite/${e.companyId}/ouverture',
  EntryOrigin.loyer => '/location?onglet=loyers',
  EntryOrigin.miseEnService || EntryOrigin.dotation || EntryOrigin.sortie =>
    '/comptabilite/${e.companyId}/immobilisations/'
        '${e.originId.split(':').first}',
  EntryOrigin.regularisation => '/comptabilite/${e.companyId}/cloture',
  _ => null,
};

/// Validation du brouillard, avec sa progression.
class ValidateDialog extends ConsumerStatefulWidget {
  const ValidateDialog({
    super.key,
    required this.companyId,
    required this.drafts,
    required this.issues,
  });
  final String companyId;
  final List<JournalEntry> drafts;
  final List<LedgerIssue> issues;

  @override
  ConsumerState<ValidateDialog> createState() => _ValidateDialogState();
}

class _ValidateDialogState extends ConsumerState<ValidateDialog> {
  DateTime _until = DateUtils.dateOnly(DateTime.now());
  bool _busy = false;
  (int, int)? _progress;
  String? _error;

  Future<void> _run() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final n = await ref
          .read(ledgerServiceProvider)
          .validate(
            widget.companyId,
            until: _until,
            onProgress: (done, total) {
              if (mounted) setState(() => _progress = (done, total));
            },
          );
      if (!mounted) return;
      showMessage(context, '$n écriture(s) validée(s)');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.drafts.where((d) => !d.date.isAfter(_until)).length;
    final blocking = widget.issues.where((i) => i.blocking).length;
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: const Text('Valider les écritures'),
        content: SizedBox(
          width: AppSize.reading,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DateField(
                label: "Jusqu'au",
                value: _until,
                onChanged: (d) {
                  if (!_busy && d != null) setState(() => _until = d);
                },
              ),
              Text(
                '$count écriture${count > 1 ? 's' : ''} recevront un numéro '
                'définitif. Elles ne pourront plus être modifiées, seulement '
                'annulées par une écriture inverse.',
                style: context.text.bodyMedium,
              ),
              if (blocking > 0)
                AppIssue(
                  '$blocking point(s) restent à traiter : ce qui en dépend '
                  "n'est pas dans ces écritures.",
                ),
              if (_progress case (final done, final total))
                AppHint('Validation : $done sur $total'),
              if (_error != null) AppIssue(_error!, blocking: true),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: const Text('Fermer'),
          ),
          FilledButton(
            onPressed: _busy || count == 0 ? null : _run,
            child: Text(_busy ? 'Validation…' : 'Valider $count'),
          ),
        ],
      ),
    );
  }
}
