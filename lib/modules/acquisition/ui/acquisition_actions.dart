import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../../prospection/project_service.dart';
import '../../prospection/ui/project_actions.dart';
import '../acquisition_providers.dart';
import '../models/acquisition.dart';

/// Démarre le suivi d'achat d'un immeuble, pré-rempli depuis la piste.
Future<Acquisition> startAcquisition(WidgetRef ref, Building b) =>
    ref.read(projectStoreProvider).ensureAcquisition(b);

/// Coche / décoche un jalon. La piste suit (offre, compromis) ; à la
/// signature de l'acte, propose le passage au patrimoine.
Future<void> toggleStep(
  BuildContext context,
  WidgetRef ref,
  Acquisition a,
  AcquisitionStep s,
) async {
  final updated = a.withStep(
    s.done
        ? s.copyWith(clearDone: true)
        : s.copyWith(doneDate: DateUtils.dateOnly(DateTime.now())),
  );
  await _saveSteps(ref, updated);
  if (!context.mounted) return;
  if (s.kind == AcquisitionStepKind.acte && !s.done) {
    await finalizePurchase(context, ref, updated);
  }
}

Future<void> _saveSteps(WidgetRef ref, Acquisition a) async {
  await ref.read(acquisitionRepositoryProvider).save(a);
  await ref.read(projectStoreProvider).onStepsChanged(a);
}

/// Fin de l'achat. Projet : passage au patrimoine (société, prix, frais,
/// travaux). Immeuble déjà au patrimoine (suivi démarré à la main) : il
/// reçoit la date d'acte, le prix et les frais.
Future<void> finalizePurchase(
  BuildContext context,
  WidgetRef ref,
  Acquisition a,
) async {
  final b = await ref.read(buildingRepositoryProvider).getById(a.buildingId);
  if (b == null || !context.mounted) return;
  if (b.isProject) return acquireProject(context, ref, b);
  final fees = (a.agencyFeesCents ?? 0) + (a.notaryFeesCents ?? 0);
  final ok = await confirmDialog(
    context,
    title: 'Achat terminé 🎉',
    message:
        "L'immeuble « ${b.name} » reçoit la date de l'acte, le prix "
        '(${a.priceCents == null ? '—' : Money.format(a.priceCents!)}) et les '
        'frais (${Money.format(fees)}).',
    confirmLabel: 'Mettre à jour',
  );
  if (!ok) return;
  await ref
      .read(buildingRepositoryProvider)
      .save(
        b.copyWith(
          purchaseDate: a.step(AcquisitionStepKind.acte).doneDate,
          purchasePriceCents: a.priceCents,
          acquisitionCostsCents: fees == 0 ? null : fees,
        ),
      );
  if (context.mounted) showMessage(context, 'Immeuble mis à jour');
}

/// Modifie les dates et notes d'un jalon.
Future<void> editStep(
  BuildContext context,
  WidgetRef ref,
  Acquisition a,
  AcquisitionStep s,
) async {
  var planned = s.plannedDate;
  var done = s.doneDate;
  final notes = TextEditingController(text: s.notes);
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (dialog, setState) => AlertDialog(
        title: Text(s.kind.label),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DateField(
                label: 'Date prévue',
                value: planned,
                clearable: true,
                onChanged: (d) => setState(() => planned = d),
              ),
              DateField(
                label: 'Fait le',
                value: done,
                clearable: true,
                onChanged: (d) => setState(() => done = d),
              ),
              AppTextField(controller: notes, label: 'Notes', maxLines: 3),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    ),
  );
  final text = notes.text.trim();
  notes.dispose();
  if (ok != true) return;
  final updated = a.withStep(
    AcquisitionStep(
      kind: s.kind,
      plannedDate: planned,
      doneDate: done,
      notes: text,
    ),
  );
  await _saveSteps(ref, updated);
  if (!context.mounted) return;
  if (s.kind == AcquisitionStepKind.acte && !s.done && done != null) {
    await finalizePurchase(context, ref, updated);
  }
}

/// « dans 5 j », « aujourd'hui », « en retard de 3 j ».
String relativeDays(DateTime d) {
  final today = DateUtils.dateOnly(DateTime.now());
  // Arrondi : une journée peut durer 23 ou 25 h au changement d'heure.
  final n = (DateUtils.dateOnly(d).difference(today).inHours / 24).round();
  if (n == 0) return "aujourd'hui";
  return n > 0 ? 'dans $n j' : 'en retard de ${-n} j';
}
