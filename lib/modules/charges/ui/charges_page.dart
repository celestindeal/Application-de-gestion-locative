import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/models/property.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../charges_providers.dart';
import '../models/charge.dart';

/// Adresse du formulaire de charge, avec l'écran où revenir.
String chargeFormUrl({
  String? chargeId,
  String? buildingId,
  String? propertyId,
  String? returnTo,
}) => Uri(
  path: chargeId == null ? '/charges/nouvelle' : '/charges/$chargeId',
  queryParameters: {
    'immeuble': ?buildingId,
    'lot': ?propertyId,
    'retour': ?returnTo,
  },
).toString();

/// Toutes les charges du périmètre, par année.
class ChargesPage extends ConsumerWidget {
  const ChargesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final charges = ref.watch(scopedChargesProvider);
    return PageScaffold(
      title: 'Charges',
      actions: [
        FilledButton.icon(
          onPressed: () => context.go(chargeFormUrl()),
          icon: const Icon(Icons.add),
          label: const Text('Ajouter'),
        ),
      ],
      body: AsyncView(
        value: charges,
        builder: (list) => list.isEmpty
            ? EmptyState(
                icon: Icons.receipt_long_outlined,
                title: 'Aucune charge',
                message:
                    'Copropriété, taxe foncière, assurance, impôts, gestion… '
                    'Saisissez ce que vous payez chaque année pour obtenir '
                    'le cash-flow et le rendement net réels.',
                action: FilledButton.tonalIcon(
                  onPressed: () => context.go(chargeFormUrl()),
                  icon: const Icon(Icons.add),
                  label: const Text('Ajouter une charge'),
                ),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
                children: [ChargeList(charges: list, showBuilding: true)],
              ),
      ),
    );
  }
}

/// Charges groupées par année, avec le total de chaque année.
class ChargeList extends ConsumerWidget {
  const ChargeList({
    super.key,
    required this.charges,
    this.showBuilding = false,
    this.returnTo,
  });
  final List<Charge> charges;
  final bool showBuilding;
  final String? returnTo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final buildings = ref.watch(buildingsProvider).value ?? const <Building>[];
    final lots = ref.watch(propertiesProvider).value ?? const <Property>[];
    final theme = Theme.of(context);
    final years = charges.map((c) => c.year).toSet().toList()
      ..sort((a, b) => b.compareTo(a));

    String where(Charge c) => [
      if (showBuilding)
        buildings.where((b) => b.id == c.buildingId).firstOrNull?.name ?? '?',
      c.propertyId == null
          ? "Tout l'immeuble"
          : lots.where((l) => l.id == c.propertyId).firstOrNull?.name ?? '?',
    ].join(' · ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final y in years) ...[
          Builder(
            builder: (context) {
              final ofYear = charges.where((c) => c.year == y).toList();
              final total = ofYear.fold<int>(0, (s, c) => s + c.amountCents);
              return SectionCard(
                title: '$y',
                trailing: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    Money.format(total),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                padding: const EdgeInsets.only(bottom: 4),
                child: Column(
                  children: [
                    for (final c in ofYear)
                      ListTile(
                        leading: Icon(c.category.icon),
                        title: Text(c.title),
                        subtitle: Text(
                          '${Dates.day(c.date)} · ${where(c)}'
                          '${c.label.isEmpty ? '' : ' · ${c.category.label}'}',
                        ),
                        trailing: Text(
                          Money.format(c.amountCents),
                          style: theme.textTheme.labelLarge,
                        ),
                        onTap: () => context.go(
                          chargeFormUrl(chargeId: c.id, returnTo: returnTo),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

/// Onglet « Charges » de la fiche immeuble.
class BuildingChargesTab extends ConsumerWidget {
  const BuildingChargesTab({super.key, required this.building});
  final Building building;

  String get _here => '/patrimoine/${building.id}?onglet=charges';

  /// Recopie les charges de l'année passée sur l'année en cours.
  Future<void> _copyLastYear(
    BuildContext context,
    WidgetRef ref,
    List<Charge> last,
    int year,
  ) async {
    final total = last.fold<int>(0, (s, c) => s + c.amountCents);
    final ok = await confirmDialog(
      context,
      title: 'Reprendre les charges de ${year - 1} ?',
      message:
          '${last.length} charge${last.length > 1 ? 's' : ''} '
          '(${Money.format(total)}) seront recopiées sur $year, mêmes '
          'montants, dates décalées d\'un an. Vous pourrez ensuite ajuster '
          'chaque montant.',
      confirmLabel: 'Recopier',
    );
    if (!ok) return;
    final repo = ref.read(chargeRepositoryProvider);
    for (final c in last) {
      await repo.save(c.nextYear(const Uuid().v4()));
    }
    if (context.mounted) showMessage(context, 'Charges de $year créées');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final charges = ref.watch(chargesOfBuildingProvider(building.id));
    final year = DateTime.now().year;
    final last = charges.where((c) => c.year == year - 1).toList();
    final hasThisYear = charges.any((c) => c.year == year);
    final add = FilledButton.tonalIcon(
      onPressed: () =>
          context.go(chargeFormUrl(buildingId: building.id, returnTo: _here)),
      icon: const Icon(Icons.add),
      label: const Text('Ajouter une charge'),
    );
    final copy = last.isEmpty || hasThisYear
        ? null
        : OutlinedButton.icon(
            onPressed: () => _copyLastYear(context, ref, last, year),
            icon: const Icon(Icons.content_copy_outlined),
            label: Text('Reprendre ${year - 1}'),
          );
    if (charges.isEmpty) {
      return EmptyState(
        icon: Icons.receipt_long_outlined,
        title: 'Aucune charge',
        message:
            'Copropriété, taxe foncière, assurance, impôts, gestion… '
            "Elles alimentent le bilan annuel de l'onglet Rentabilité.",
        action: add,
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
      children: [
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 8,
          children: [?copy, add],
        ),
        const SizedBox(height: 8),
        ChargeList(charges: charges, returnTo: _here),
      ],
    );
  }
}
