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
    void add() => context.go(chargeFormUrl());
    return PageScaffold(
      title: 'Charges',
      primary: PrimaryAction(label: 'Ajouter une charge', onPressed: add),
      children: [
        AsyncView(
          value: charges,
          builder: (list) => list.isEmpty
              ? EmptyState(
                  icon: AppIcons.charges,
                  title: 'Aucune charge',
                  message:
                      'Copropriété, taxe foncière, assurance, impôts, '
                      'gestion… Saisissez ce que vous payez chaque année pour '
                      'obtenir le cash-flow et le rendement net réels.',
                  action: OutlinedButton(
                    onPressed: add,
                    child: const Text('Ajouter une charge'),
                  ),
                )
              : ChargeList(charges: list, showBuilding: true),
        ),
      ],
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
        for (final (i, y) in years.indexed) ...[
          if (i > 0) SizedBox(height: context.sectionGap),
          _YearSection(
            year: y,
            charges: charges.where((c) => c.year == y).toList(),
            where: where,
            returnTo: returnTo,
          ),
        ],
      ],
    );
  }
}

class _YearSection extends StatelessWidget {
  const _YearSection({
    required this.year,
    required this.charges,
    required this.where,
    required this.returnTo,
  });
  final int year;
  final List<Charge> charges;
  final String Function(Charge) where;
  final String? returnTo;

  @override
  Widget build(BuildContext context) => AppSection(
    title: '$year',
    action: Padding(
      padding: const EdgeInsets.only(right: AppSpace.s),
      child: AmountText(
        Money.format(charges.fold<int>(0, (s, c) => s + c.amountCents)),
        style: context.text.titleMedium,
      ),
    ),
    child: Column(
      children: [
        for (final (i, c) in charges.indexed)
          AppListRow(
            first: i == 0,
            icon: c.category.icon,
            title: c.title,
            subtitle:
                '${Dates.day(c.date)} · ${where(c)}'
                '${c.label.isEmpty ? '' : ' · ${c.category.label}'}',
            trailing: AmountText(Money.format(c.amountCents)),
            onTap: () =>
                context.go(chargeFormUrl(chargeId: c.id, returnTo: returnTo)),
          ),
      ],
    ),
  );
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
    void add() =>
        context.go(chargeFormUrl(buildingId: building.id, returnTo: _here));
    if (charges.isEmpty) {
      return EmptyState(
        icon: AppIcons.charges,
        title: 'Aucune charge',
        message:
            'Copropriété, taxe foncière, assurance, impôts, gestion… '
            "Elles alimentent le bilan annuel de l'onglet Rentabilité.",
        action: FilledButton(
          onPressed: add,
          child: const Text('Ajouter une charge'),
        ),
      );
    }
    return PageContent(
      children: [
        Wrap(
          spacing: AppSpace.s,
          runSpacing: AppSpace.s,
          children: [
            OutlinedButton.icon(
              onPressed: add,
              icon: const Icon(AppIcons.add),
              label: const Text('Ajouter une charge'),
            ),
            if (last.isNotEmpty && !hasThisYear)
              OutlinedButton.icon(
                onPressed: () => _copyLastYear(context, ref, last, year),
                icon: const Icon(AppIcons.copy),
                label: Text('Reprendre ${year - 1}'),
              ),
          ],
        ),
        const SizedBox(height: AppSpace.l),
        ChargeList(charges: charges, returnTo: _here),
      ],
    );
  }
}
