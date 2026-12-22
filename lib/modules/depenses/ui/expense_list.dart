import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/models/property.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../depenses_providers.dart';
import '../models/expense.dart';
import 'expense_links.dart';

/// Nom du bien d'une ligne.
final placeNameProvider = Provider<String Function(ExpenseLine)>((ref) {
  final buildings = {
    for (final b in ref.watch(buildingsProvider).value ?? const <Building>[])
      b.id: b.name,
  };
  final lots = {
    for (final p in ref.watch(propertiesProvider).value ?? const <Property>[])
      p.id: p.name,
  };
  return (l) => l.general
      ? 'Général'
      : l.buildingId == null
      ? 'Bien à préciser'
      : [
          buildings[l.buildingId] ?? 'Immeuble supprimé',
          if (l.propertyId != null) lots[l.propertyId] ?? 'lot supprimé',
        ].join(' · ');
});

AppTone expenseTone(ExpenseState s) => switch (s) {
  ExpenseState.aCompleter => AppTone.warn,
  ExpenseState.validee || ExpenseState.comptabilisee => AppTone.ok,
  ExpenseState.annulee => AppTone.neutral,
};

class ExpenseRow extends ConsumerWidget {
  const ExpenseRow({
    super.key,
    required this.expense,
    this.first = false,
    this.showMissing = false,
    this.amountCents,
    this.returnTo,
  });
  final Expense expense;
  final bool first;

  /// Dit ce qui manque plutôt que le bien et la catégorie.
  final bool showMissing;

  /// Part à afficher (dépense répartie sur plusieurs immeubles).
  final int? amountCents;
  final String? returnTo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = expense;
    final place = ref.watch(placeNameProvider);
    final places = e.lines.map(place).toSet();
    final categories = e.lines
        .map((l) => l.category?.label ?? 'Catégorie à préciser')
        .toSet();
    final wide = MediaQuery.sizeOf(context).width >= AppSize.narrowContent;
    final status = StatusText(e.state.label, tone: expenseTone(e.state));
    final cents = amountCents ?? e.totalCents;
    return AppListRow(
      first: first,
      icon: e.lines.firstOrNull?.category?.icon ?? AppIcons.charges,
      title: e.title,
      subtitle: [
        Dates.day(e.effectiveDate),
        if (e.paymentDate == null) 'non payée',
        if (showMissing)
          'manque ${e.missing.join(', ')}'
        else ...[
          places.length > 2 ? '${places.length} biens' : places.join(' et '),
          categories.length > 2
              ? '${categories.length} catégories'
              : categories.join(' et '),
        ],
      ].join(' · '),
      below: wide || showMissing ? null : status,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (wide && !showMissing)
            SizedBox(width: AppSize.statusColumn, child: status),
          SizedBox(
            width: wide ? AppSize.amountColumn : null,
            child: AmountText(
              Money.format(cents),
              style: context.text.titleSmall,
            ),
          ),
        ],
      ),
      onTap: () =>
          context.go(expenseFormUrl(expenseId: e.id, returnTo: returnTo)),
    );
  }
}

/// Dépenses groupées par année, avec le total hors dépenses annulées.
class ExpenseYears extends StatelessWidget {
  const ExpenseYears({
    super.key,
    required this.expenses,
    this.buildingId,
    this.returnTo,
  });
  final List<Expense> expenses;

  /// Ne compte que la part de cet immeuble.
  final String? buildingId;
  final String? returnTo;

  int _cents(Expense e) => buildingId == null
      ? e.totalCents
      : e.lines
            .where((l) => l.buildingId == buildingId)
            .fold(0, (s, l) => s + l.amountCents);

  @override
  Widget build(BuildContext context) {
    final years = <int, List<Expense>>{};
    for (final e in expenses) {
      (years[e.effectiveDate.year] ??= []).add(e);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, y) in years.entries.indexed) ...[
          if (i > 0) SizedBox(height: context.sectionGap),
          AppSection(
            title: '${y.key}',
            action: Padding(
              padding: const EdgeInsets.only(right: AppSpace.s),
              child: AmountText(
                Money.format(
                  y.value
                      .where((e) => !e.isCancelled)
                      .fold<int>(0, (s, e) => s + _cents(e)),
                ),
                style: context.text.titleMedium,
              ),
            ),
            child: Column(
              children: [
                for (final (n, e) in y.value.indexed)
                  ExpenseRow(
                    expense: e,
                    first: n == 0,
                    amountCents: _cents(e),
                    returnTo: returnTo,
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Onglet « Dépenses » de la fiche immeuble.
class BuildingExpensesTab extends ConsumerWidget {
  const BuildingExpensesTab({super.key, required this.building});
  final Building building;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final here = '/patrimoine/${building.id}?onglet=dépenses';
    final expenses = ref.watch(expensesOfBuildingProvider(building.id));
    void add() =>
        context.go(expenseFormUrl(buildingId: building.id, returnTo: here));
    if (expenses.isEmpty) {
      return EmptyState(
        icon: AppIcons.charges,
        title: 'Aucune dépense',
        message:
            'Syndic, taxe foncière, assurance, travaux… Elles alimentent le '
            "bilan annuel de l'onglet Rentabilité.",
        action: OutlinedButton(
          onPressed: add,
          child: const Text('Ajouter une dépense'),
        ),
      );
    }
    return PageContent(
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: add,
            icon: const Icon(AppIcons.add),
            label: const Text('Ajouter une dépense'),
          ),
        ),
        const SizedBox(height: AppSpace.l),
        ExpenseYears(
          expenses: expenses,
          buildingId: building.id,
          returnTo: here,
        ),
      ],
    );
  }
}
