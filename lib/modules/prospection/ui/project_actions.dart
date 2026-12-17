import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../acquisition/models/acquisition.dart';
import '../../patrimoine/models/building.dart';
import '../../societes/models/company.dart';
import '../../societes/societes_providers.dart';
import '../models/opportunity.dart';
import '../project_service.dart';

/// Change l'étape d'une piste. « Acquis » ouvre la fenêtre du passage au
/// patrimoine ; une piste déjà acquise ne revient pas en arrière.
Future<void> moveOpportunity(
  BuildContext context,
  WidgetRef ref,
  Opportunity o,
  OpportunityStatus s,
) async {
  if (s == o.status) return;
  final store = ref.read(projectStoreProvider);
  final b = o.buildingId == null
      ? null
      : await store.buildings.getById(o.buildingId!);
  if (b != null && !b.isProject) {
    if (context.mounted) {
      showMessage(
        context,
        '« ${o.title} » est déjà au patrimoine : son étape ne change plus.',
        error: true,
      );
    }
    return;
  }
  if (s == OpportunityStatus.acquis) {
    if (b != null && context.mounted) await acquireProject(context, ref, b);
    return;
  }
  await store.setStatus(o, s);
}

/// « Passer en acquis » : choix de la société, date d'acte, prix et frais,
/// étape suivante ; l'immeuble rejoint alors le patrimoine.
Future<void> acquireProject(
  BuildContext context,
  WidgetRef ref,
  Building b,
) async {
  final store = ref.read(projectStoreProvider);
  final companies = await ref.read(companyRepositoryProvider).getAll();
  final a = await store.acquisitionOf(b.id);
  final o = await store.opportunityOf(b.id);
  final firstWork = await store.earliestWorkStart(b.id);
  final hasWorks = (await store.workProjects.getAll()).any(
    (p) => p.buildingId == b.id,
  );
  if (!context.mounted) return;

  String? companyId = b.hasCompany
      ? b.companyId
      : ref.read(scopeProvider) ??
            (companies.any((c) => c.isPersonal)
                ? Company.personalId
                : companies.firstOrNull?.id);
  var deed =
      a?.step(AcquisitionStepKind.acte).doneDate ??
      a?.step(AcquisitionStepKind.acte).plannedDate ??
      DateUtils.dateOnly(DateTime.now());
  var next = hasWorks ? BuildingStatus.travaux : BuildingStatus.location;
  // Planning des travaux imaginé avant l'achat : on propose de le recaler
  // pour qu'il commence à la date de l'acte.
  var shift = firstWork != null && firstWork.isBefore(deed);
  var worksStart = deed;
  String money(int? c) => c == null ? '' : Money.toInput(c);
  final price = TextEditingController(
    text: money(
      a?.priceCents ??
          b.purchasePriceCents ??
          o?.offerPriceCents ??
          o?.askingPriceCents,
    ),
  );
  final notary = TextEditingController(text: money(a?.notaryFeesCents));
  final agency = TextEditingController(text: money(a?.agencyFeesCents));
  if (a == null && b.acquisitionCostsCents != null) {
    notary.text = money(b.acquisitionCostsCents);
  }

  final ok = await showDialog<bool>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (dialog, setState) => AlertDialog(
        title: const Text('Passer en acquis'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '« ${b.name} » rejoint le patrimoine avec ses lots, '
                  'simulations, emprunts et travaux envisagés.',
                ),
                const SizedBox(height: 12),
                AppDropdown<String?>(
                  label: 'Société acquéreuse',
                  value: companyId,
                  items: {
                    if (companies.isEmpty) null: 'Nom propre',
                    for (final c in companies) c.id: c.name,
                  },
                  onChanged: (v) => setState(() => companyId = v),
                ),
                DateField(
                  label: "Date de l'acte authentique",
                  value: deed,
                  required: true,
                  onChanged: (d) => setState(() {
                    deed = d ?? deed;
                    worksStart = deed;
                  }),
                ),
                MoneyField(controller: price, label: 'Prix net vendeur'),
                FieldRow(
                  children: [
                    MoneyField(controller: notary, label: 'Frais de notaire'),
                    MoneyField(controller: agency, label: "Frais d'agence"),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Et ensuite ?',
                  style: Theme.of(dialog).textTheme.titleSmall,
                ),
                const SizedBox(height: 6),
                SegmentedButton<BuildingStatus>(
                  segments: const [
                    ButtonSegment(
                      value: BuildingStatus.travaux,
                      icon: Icon(Icons.construction),
                      label: Text('Des travaux'),
                    ),
                    ButtonSegment(
                      value: BuildingStatus.location,
                      icon: Icon(Icons.key_outlined),
                      label: Text('La location'),
                    ),
                  ],
                  selected: {next},
                  onSelectionChanged: (v) => setState(() => next = v.first),
                ),
                if (firstWork != null) ...[
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: shift,
                    onChanged: (v) => setState(() => shift = v ?? false),
                    title: const Text('Recaler le planning des travaux'),
                    subtitle: Text(
                      'Il commence aujourd’hui le ${Dates.day(firstWork)} : '
                      'tout le planning est décalé pour démarrer à la date '
                      'choisie.',
                    ),
                  ),
                  if (shift)
                    DateField(
                      label: 'Début des travaux',
                      value: worksStart,
                      onChanged: (d) =>
                          setState(() => worksStart = d ?? worksStart),
                    ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Annuler'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dialog, true),
            icon: const Icon(Icons.domain_add_outlined),
            label: const Text('Ajouter au patrimoine'),
          ),
        ],
      ),
    ),
  );
  final values = (
    price: Money.parse(price.text),
    notary: Money.parse(notary.text),
    agency: Money.parse(agency.text),
  );
  for (final c in [price, notary, agency]) {
    c.dispose();
  }
  if (ok != true) return;

  if (companyId == null) {
    companyId = Company.personalId;
    if (!companies.any((c) => c.id == Company.personalId)) {
      await ref
          .read(companyRepositoryProvider)
          .save(
            Company(
              id: Company.personalId,
              name: 'Nom propre',
              kind: CompanyKind.personal,
            ),
          );
    }
  }
  final acquired = await store.acquire(
    building: b,
    companyId: companyId!,
    deedDate: deed,
    next: next,
    priceCents: values.price,
    notaryFeesCents: values.notary,
    agencyFeesCents: values.agency,
    worksStart: shift ? worksStart : null,
  );
  if (!context.mounted) return;
  final company = companies.where((c) => c.id == companyId).firstOrNull;
  showMessage(
    context,
    '« ${b.name} » est au patrimoine${company == null ? '' : ' de ${company.name}'} 🎉',
  );
  context.go(
    '/patrimoine/${acquired.id}'
    '${next == BuildingStatus.travaux ? '?onglet=travaux' : ''}',
  );
}

/// Supprime un projet (après confirmation) et revient à la prospection.
Future<void> deleteProject(
  BuildContext context,
  WidgetRef ref,
  Building b,
) async {
  final ok = await confirmDialog(
    context,
    title: 'Supprimer le projet « ${b.name} » ?',
    message:
        'La piste, ses visites, ses lots, simulations, suivi d’achat, '
        'travaux envisagés (tâches, devis) et emprunts seront supprimés. '
        'Pour garder une trace, préférez « Abandonner ».',
    confirmLabel: 'Supprimer',
    destructive: true,
  );
  if (!ok) return;
  await ref.read(projectStoreProvider).deleteProject(b);
  if (context.mounted) context.go('/prospection');
}
