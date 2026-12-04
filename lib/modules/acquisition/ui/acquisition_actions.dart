import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../../prospection/models/opportunity.dart';
import '../../prospection/prospection_providers.dart';
import '../acquisition_providers.dart';
import '../models/acquisition.dart';

/// Démarre le suivi d'achat d'un immeuble, pré-rempli depuis la piste.
Future<Acquisition> startAcquisition(WidgetRef ref, Building b) async {
  final opps = await ref.read(opportunityRepositoryProvider).getAll();
  final o = opps.where((o) => o.buildingId == b.id).firstOrNull;
  final offerAccepted =
      o != null && o.status.index >= OpportunityStatus.offre.index;
  final a = Acquisition(
    id: const Uuid().v4(),
    buildingId: b.id,
    opportunityId: o?.id,
    priceCents: b.purchasePriceCents ?? o?.offerPriceCents,
    agent: o?.contactName ?? '',
    steps: [
      if (offerAccepted)
        AcquisitionStep(
          kind: AcquisitionStepKind.offre,
          doneDate: o.statusChangedAt,
        ),
    ],
  );
  await ref.read(acquisitionRepositoryProvider).save(a);
  return a;
}

/// Coche / décoche un jalon. À la signature de l'acte, propose de mettre
/// l'immeuble à jour (date, prix, frais, étape suivante).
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
  await ref.read(acquisitionRepositoryProvider).save(updated);
  if (!context.mounted) return;
  if (s.kind == AcquisitionStepKind.acte && !s.done) {
    await finalizePurchase(context, ref, updated);
  }
}

/// Fin de l'achat : l'immeuble reçoit la date d'acte, le prix et les frais,
/// et passe à l'étape Travaux ou En location. La piste passe à « Acquis ».
Future<void> finalizePurchase(
  BuildContext context,
  WidgetRef ref,
  Acquisition a,
) async {
  final b = await ref.read(buildingRepositoryProvider).getById(a.buildingId);
  if (b == null || !context.mounted) return;
  final next = await showDialog<BuildingStatus>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('Achat terminé 🎉'),
      content: Text(
        "L'immeuble « ${b.name} » reçoit la date de l'acte, le prix "
        '(${a.priceCents == null ? '—' : Money.format(a.priceCents!)}) et les '
        'frais (${Money.format((a.agencyFeesCents ?? 0) + (a.notaryFeesCents ?? 0))}). '
        'Quelle est la suite ?',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Plus tard'),
        ),
        FilledButton.tonal(
          onPressed: () => Navigator.pop(dialog, BuildingStatus.travaux),
          child: const Text('Des travaux'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog, BuildingStatus.location),
          child: const Text('La mise en location'),
        ),
      ],
    ),
  );
  if (next == null) return;
  final fees = (a.agencyFeesCents ?? 0) + (a.notaryFeesCents ?? 0);
  await ref
      .read(buildingRepositoryProvider)
      .save(
        b.copyWith(
          status: next,
          purchaseDate: a.step(AcquisitionStepKind.acte).doneDate,
          purchasePriceCents: a.priceCents,
          acquisitionCostsCents: fees == 0 ? null : fees,
        ),
      );
  if (a.opportunityId != null) {
    final o = await ref
        .read(opportunityRepositoryProvider)
        .getById(a.opportunityId!);
    if (o != null) {
      await ref
          .read(opportunityRepositoryProvider)
          .save(o.copyWith(status: OpportunityStatus.acquis));
    }
  }
  if (context.mounted) {
    showMessage(context, 'Immeuble mis à jour : ${next.label}');
  }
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
  await ref.read(acquisitionRepositoryProvider).save(updated);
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
