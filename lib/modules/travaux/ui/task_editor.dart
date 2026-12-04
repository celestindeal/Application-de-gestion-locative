import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../annuaire/annuaire_providers.dart';
import '../models/work_task.dart';
import '../travaux_providers.dart';

/// Ajoute ([task] null) ou modifie une tâche du planning, dans un dialogue.
Future<void> editTask(
  BuildContext context,
  WidgetRef ref, {
  required String projectId,
  WorkTask? task,
}) async {
  // Lecture directe : le flux des contacts n'est pas forcément actif ici.
  final contacts = await ref.read(contactRepositoryProvider).getAll()
    ..sort((a, b) => a.displayName.compareTo(b.displayName));
  if (!context.mounted) return;
  final name = TextEditingController(text: task?.name ?? '');
  final trade = TextEditingController(text: task?.trade ?? '');
  final budget = TextEditingController(
    text: task?.budgetCents == null ? '' : Money.toInput(task!.budgetCents!),
  );
  final notes = TextEditingController(text: task?.notes ?? '');
  var start = task?.startDate;
  var end = task?.endDate;
  var progress = (task?.progress ?? 0).toDouble();
  String? contactId = contacts.any((c) => c.id == task?.contactId)
      ? task?.contactId
      : null;
  final formKey = GlobalKey<FormState>();

  final result = await showDialog<String>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (dialog, setState) => AlertDialog(
        title: Text(task == null ? 'Nouvelle tâche' : 'Tâche'),
        scrollable: true,
        content: SizedBox(
          width: 520,
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppTextField(
                  controller: name,
                  label: 'Tâche',
                  hint: 'Ex. Salle de bains, tableau électrique…',
                  required: true,
                ),
                AppTextField(
                  controller: trade,
                  label: 'Corps de métier',
                  hint: 'Plomberie, électricité, peinture…',
                ),
                AppDropdown<String?>(
                  label: 'Artisan',
                  value: contactId,
                  items: {
                    null: 'Non attribuée',
                    for (final c in contacts) c.id: c.displayName,
                  },
                  onChanged: (v) => setState(() {
                    contactId = v;
                    final c = contacts.where((c) => c.id == v).firstOrNull;
                    if (trade.text.isEmpty && c != null) trade.text = c.trades;
                  }),
                ),
                Row(
                  children: [
                    Expanded(
                      child: DateField(
                        label: 'Début',
                        value: start,
                        clearable: true,
                        onChanged: (d) => setState(() => start = d),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: DateField(
                        label: 'Fin',
                        value: end,
                        clearable: true,
                        onChanged: (d) => setState(() => end = d),
                      ),
                    ),
                  ],
                ),
                MoneyField(controller: budget, label: 'Budget TTC'),
                Row(
                  children: [
                    const Text('Avancement'),
                    Expanded(
                      child: Slider(
                        value: progress,
                        max: 100,
                        divisions: 10,
                        label: '${progress.round()} %',
                        onChanged: (v) => setState(() => progress = v),
                      ),
                    ),
                    SizedBox(width: 48, child: Text('${progress.round()} %')),
                  ],
                ),
                AppTextField(controller: notes, label: 'Notes', maxLines: 3),
              ],
            ),
          ),
        ),
        actions: [
          if (task != null)
            TextButton(
              onPressed: () => Navigator.pop(dialog, 'delete'),
              child: const Text('Supprimer'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () {
              if (!formKey.currentState!.validate()) return;
              if (start != null && end != null && end!.isBefore(start!)) {
                showMessage(dialog, 'La fin précède le début', error: true);
                return;
              }
              Navigator.pop(dialog, 'save');
            },
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    ),
  );
  final repo = ref.read(workTaskRepositoryProvider);
  if (result == 'save') {
    await repo.save(
      WorkTask(
        id: task?.id ?? const Uuid().v4(),
        projectId: projectId,
        name: name.text.trim(),
        trade: trade.text.trim(),
        contactId: contactId,
        startDate: start,
        endDate: end,
        progress: progress.round(),
        budgetCents: Money.parse(budget.text),
        notes: notes.text.trim(),
        createdAt: task?.createdAt,
      ),
    );
  } else if (result == 'delete' && task != null) {
    await repo.delete(task.id);
  }
  for (final c in [name, trade, budget, notes]) {
    c.dispose();
  }
}
