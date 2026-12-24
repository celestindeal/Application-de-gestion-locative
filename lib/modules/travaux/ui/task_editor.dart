import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../annuaire/annuaire_providers.dart';
import '../models/work_task.dart';
import '../travaux_providers.dart';
import '../works_catalog.dart';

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
  final quantity = TextEditingController(
    text: task?.quantity == null ? '' : Pct.toInput(task!.quantity!),
  );
  final price = TextEditingController(
    text: task?.unitPriceCents == null
        ? ''
        : Money.toInput(task!.unitPriceCents!),
  );
  var unit = task?.unit ?? '';
  final notes = TextEditingController(text: task?.notes ?? '');
  var start = task?.startDate;
  var end = task?.endDate;
  var progress = (task?.progress ?? 0).toDouble();
  String? contactId = contacts.any((c) => c.id == task?.contactId)
      ? task?.contactId
      : null;
  final formKey = GlobalKey<FormState>();
  final numbers = [FilteringTextInputFormatter.allow(RegExp(r'[0-9,. ]'))];
  // Quantité et prix connus : le budget est leur produit.
  void measure() {
    final cents = WorkTask.measuredCents(
      Pct.parse(quantity.text),
      Money.parse(price.text),
    );
    if (cents != null) budget.text = Money.toInput(cents);
  }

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
                FieldRow(
                  children: [
                    DateField(
                      label: 'Début',
                      value: start,
                      clearable: true,
                      onChanged: (d) => setState(() => start = d),
                    ),
                    DateField(
                      label: 'Fin',
                      value: end,
                      clearable: true,
                      onChanged: (d) => setState(() => end = d),
                    ),
                  ],
                ),
                FieldRow(
                  children: [
                    AppTextField(
                      controller: quantity,
                      label: 'Quantité',
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: numbers,
                      onChanged: (_) => measure(),
                    ),
                    AppDropdown<String>(
                      label: 'Unité',
                      value: unit,
                      items: {
                        '': '—',
                        for (final u in {...workUnits, unit})
                          if (u.isNotEmpty) u: u,
                      },
                      onChanged: (v) => unit = v ?? unit,
                    ),
                    AppTextField(
                      controller: price,
                      label: 'Prix unitaire TTC',
                      suffixText: '€',
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: numbers,
                      onChanged: (_) => measure(),
                    ),
                  ],
                ),
                AppTextField(
                  controller: budget,
                  label: 'Budget TTC',
                  suffixText: '€',
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: numbers,
                  validator: (v) =>
                      v == null || v.trim().isEmpty || Money.parse(v) != null
                      ? null
                      : 'Montant invalide',
                  // Un budget saisi à la main n'est plus quantité × prix.
                  onChanged: (_) => price.clear(),
                ),
                AppField(
                  label: 'Avancement',
                  child: Row(
                    children: [
                      Expanded(
                        child: Slider(
                          value: progress,
                          max: 100,
                          divisions: 10,
                          label: '${progress.round()} %',
                          onChanged: (v) => setState(() => progress = v),
                        ),
                      ),
                      const SizedBox(width: AppSpace.m),
                      AmountText('${progress.round()} %'),
                    ],
                  ),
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
        quantity: Pct.parse(quantity.text),
        unit: unit,
        unitPriceCents: Money.parse(price.text),
        notes: notes.text.trim(),
        createdAt: task?.createdAt,
      ),
    );
  } else if (result == 'delete' && task != null) {
    await repo.delete(task.id);
  }
  for (final c in [name, trade, budget, quantity, price, notes]) {
    c.dispose();
  }
}
