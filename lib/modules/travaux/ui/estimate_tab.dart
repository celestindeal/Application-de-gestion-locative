import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../models/work_expense.dart';
import '../models/work_project.dart';
import '../models/work_task.dart';
import '../travaux_providers.dart';
import '../works_catalog.dart';
import 'task_editor.dart';

/// Imprévus proposés, en % des postes.
const _contingencies = <double>[0, 5, 10, 15, 20, 25];

/// Imprévus d'un chantier créé en chiffrant.
const _defaultContingency = 10.0;

/// Chantier « Travaux » d'un immeuble, prêt à être chiffré.
Future<WorkProject> _newEstimate(WidgetRef ref, String buildingId) async {
  final p = WorkProject(
    id: const Uuid().v4(),
    buildingId: buildingId,
    name: 'Travaux',
    contingencyPct: _defaultContingency,
  );
  await ref.read(workProjectRepositoryProvider).save(p);
  return p;
}

/// « Chiffrer les travaux » : crée le chantier et ouvre son chiffrage.
Future<void> startEstimate(
  BuildContext context,
  WidgetRef ref,
  Building building,
) async {
  final p = await _newEstimate(ref, building.id);
  if (context.mounted) context.go('/travaux/${p.id}?onglet=chiffrage');
}

/// Ajoute un poste depuis la grille de visite : au premier chantier en
/// préparation de l'immeuble, créé s'il n'y en a pas. Vrai si enregistré.
Future<bool> estimateFromVisit(
  BuildContext context,
  WidgetRef ref,
  Building building, {
  WorkItem? suggestion,
  String notes = '',
}) async {
  // Le chantier n'est créé qu'à l'enregistrement du premier poste, une fois.
  var id = (await ref.read(workProjectRepositoryProvider).getAll())
      .where(
        (p) =>
            p.buildingId == building.id &&
            p.status == WorkProjectStatus.preparation,
      )
      .firstOrNull
      ?.id;
  if (!context.mounted) return false;
  return editEstimateLine(
    context,
    ref,
    projectId: () async => id ??= (await _newEstimate(ref, building.id)).id,
    suggestion: suggestion,
    notes: notes,
  );
}

/// Onglet « Chiffrage » d'un chantier : les postes par corps de métier,
/// quantité × prix, les imprévus et le total.
class EstimateTab extends ConsumerWidget {
  const EstimateTab({super.key, required this.project});
  final WorkProject project;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = project;
    final tasks = ref.watch(tasksOfProjectProvider(p.id));
    final expenses = ref.watch(expensesOfProjectProvider(p.id));
    void add() => editEstimateLine(context, ref, projectId: () async => p.id);
    if (tasks.isEmpty) {
      return EmptyState(
        icon: AppIcons.simulation,
        title: 'Rien de chiffré',
        message:
            'Ajoutez les postes un par un : quantité et prix unitaire, avec '
            'une fourchette de prix courante pour démarrer. Le total sert aux '
            'simulations de rentabilité.',
        action: FilledButton(
          onPressed: add,
          child: const Text('Ajouter un poste'),
        ),
      );
    }
    String tradeOf(WorkTask t) =>
        t.trade.isEmpty ? 'Sans corps de métier' : t.trade;
    int rank(String trade) {
      final i = worksTrades.indexOf(trade);
      return i < 0 ? worksTrades.length : i;
    }

    final trades = {for (final t in tasks) tradeOf(t)}.toList()
      ..sort((a, b) {
        final r = rank(a).compareTo(rank(b));
        return r != 0 ? r : a.compareTo(b);
      });
    final subtotal = tasks.fold<int>(0, (s, t) => s + (t.budgetCents ?? 0));
    final contingency = p.contingencyCents(subtotal);
    final total = subtotal + contingency;
    final missing = tasks.where((t) => t.budgetCents == null).length;
    final surface = _surface(ref);
    return PageContent(
      spacing: context.sectionGap,
      maxWidth: AppTokens.formWidth,
      children: [
        if (p.budgetCents != null)
          AppNotice(
            'Le budget saisi à la main (${Money.format(p.budgetCents!)}) '
            'remplace ce chiffrage (${Money.format(total)}).',
            tone: AppTone.warn,
            action: TextButton(
              onPressed: () => ref
                  .read(workProjectRepositoryProvider)
                  .save(p.copyWith(clearBudget: true)),
              child: const Text('Utiliser le chiffrage'),
            ),
          ),
        AppSection(
          title: 'Postes',
          action: OutlinedButton.icon(
            onPressed: add,
            icon: const Icon(AppIcons.add),
            label: const Text('Ajouter un poste'),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final trade in trades) ...[
                _TradeHeading(
                  trade,
                  tasks
                      .where((t) => tradeOf(t) == trade)
                      .fold<int>(0, (s, t) => s + (t.budgetCents ?? 0)),
                ),
                for (final t in tasks.where((t) => tradeOf(t) == trade))
                  _LineRow(
                    task: t,
                    quotes: expenses
                        .where((e) => e.isQuote && e.taskId == t.id)
                        .toList(),
                  ),
              ],
            ],
          ),
        ),
        AppSection(
          title: 'Total',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InfoRow('Postes', Money.format(subtotal)),
              AppDropdown<double>(
                key: ValueKey(p.contingencyPct),
                label: 'Imprévus',
                value: p.contingencyPct,
                items: {
                  for (final c in {
                    ..._contingencies,
                    p.contingencyPct,
                  }.toList()..sort())
                    c: c == 0
                        ? 'Aucun'
                        : '${Pct.toInput(c)} % · '
                              '${Money.format((subtotal * c / 100).round())}',
                },
                onChanged: (c) => ref
                    .read(workProjectRepositoryProvider)
                    .save(p.copyWith(contingencyPct: c)),
              ),
              MetricsLine([
                Metric(
                  'Total TTC',
                  Money.format(total),
                  caption: missing == 0
                      ? null
                      : '$missing poste${missing > 1 ? 's' : ''} sans prix',
                ),
                if (surface != null)
                  Metric(
                    'Au m² habitable',
                    Money.format((total / surface).round()),
                    caption: 'pour ${surface.round()} m²',
                  ),
              ]),
              const SizedBox(height: AppSpace.s),
              const AppHint(
                'Les prix proposés sont des ordres de grandeur, fourniture et '
                'pose. Remplacez-les par vos devis dès que vous en avez.',
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Surface du lot du chantier, ou de tous les lots de l'immeuble (null si
  /// l'une manque).
  double? _surface(WidgetRef ref) {
    final lots = ref
        .watch(lotsOfBuildingProvider(project.buildingId))
        .where((l) => project.propertyId == null || l.id == project.propertyId)
        .toList();
    if (lots.isEmpty || lots.any((l) => (l.surface ?? 0) <= 0)) return null;
    return lots.fold<double>(0, (s, l) => s + l.surface!);
  }
}

class _TradeHeading extends StatelessWidget {
  const _TradeHeading(this.trade, this.cents);
  final String trade;
  final int cents;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppSpace.s,
      AppSpace.l,
      AppSpace.s,
      AppSpace.xs,
    ),
    child: Row(
      children: [
        Expanded(child: Text(trade, style: context.text.labelLarge)),
        AmountText(Money.format(cents), style: context.text.labelLarge),
      ],
    ),
  );
}

class _LineRow extends ConsumerWidget {
  const _LineRow({required this.task, required this.quotes});
  final WorkTask task;
  final List<WorkExpense> quotes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = task;
    final accepted = quotes
        .where((q) => q.status == ExpenseStatus.accepte)
        .toList();
    final open = quotes.where((q) => q.status != ExpenseStatus.refuse).toList()
      ..sort((a, b) => a.amountCents.compareTo(b.amountCents));
    return AppListRow(
      first: true,
      title: t.name,
      subtitle: [
        if (t.isMeasured)
          '${Pct.toInput(t.quantity!)} ${t.unit} × '
              '${Money.format(t.unitPriceCents!)}',
        if (accepted.isNotEmpty)
          'devis accepté '
              '${Money.format(accepted.fold(0, (s, q) => s + q.amountCents))}'
        else if (open.isNotEmpty)
          '${open.length} devis, dès ${Money.format(open.first.amountCents)}',
        if (t.notes.isNotEmpty) t.notes,
      ].join(' · '),
      trailing: AmountText(
        t.budgetCents == null ? 'À chiffrer' : Money.format(t.budgetCents!),
      ),
      // Même fenêtre que le planning : artisan, dates, avancement compris.
      onTap: () => editTask(context, ref, projectId: t.projectId, task: t),
    );
  }
}

/// Nouveau poste : choisi dans le catalogue ou libre, quantité et prix.
/// [projectId] donne le chantier au moment d'enregistrer. Vrai si au moins un
/// poste a été enregistré.
Future<bool> editEstimateLine(
  BuildContext context,
  WidgetRef ref, {
  required Future<String> Function() projectId,
  WorkItem? suggestion,
  String notes = '',
}) async {
  final repo = ref.read(workTaskRepositoryProvider);
  final known = await repo.getAll()
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  if (!context.mounted) return false;
  var saved = false;
  await showDialog<void>(
    context: context,
    builder: (_) => _LineDialog(
      known: known,
      suggestion: suggestion,
      notes: notes,
      onSave: (build) async {
        await repo.save(build(await projectId()));
        saved = true;
      },
    ),
  );
  return saved;
}

class _LineDialog extends StatefulWidget {
  const _LineDialog({
    required this.known,
    required this.suggestion,
    required this.notes,
    required this.onSave,
  });

  /// Postes déjà saisis, tous chantiers confondus, le plus récent d'abord :
  /// leur prix passe devant celui du catalogue.
  final List<WorkTask> known;
  final WorkItem? suggestion;
  final String notes;
  final Future<void> Function(WorkTask Function(String projectId) build) onSave;

  @override
  State<_LineDialog> createState() => _LineDialogState();
}

class _LineDialogState extends State<_LineDialog> {
  static const _free = 'Autre corps de métier';

  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _quantity = TextEditingController();
  final _price = TextEditingController();
  late final _notes = TextEditingController(text: widget.notes);
  final _customTrade = TextEditingController();
  late String _trade = widget.suggestion?.trade ?? worksTrades.first;
  WorkItem? _item;
  String _unit = workUnits.first;
  int _added = 0;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.suggestion != null) _choose(widget.suggestion);
  }

  @override
  void dispose() {
    for (final c in [_name, _quantity, _price, _notes, _customTrade]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Dernier prix de l'utilisateur pour ce poste et cette unité.
  int? _ownPrice(WorkItem i) => widget.known
      .where((t) => t.isMeasured && t.name == i.label && t.unit == i.unit)
      .firstOrNull
      ?.unitPriceCents;

  void _choose(WorkItem? i) {
    _item = i;
    if (i == null) return;
    _name.text = i.label;
    _unit = i.unit;
    _price.text = Money.toInput(_ownPrice(i) ?? i.middleCents);
    if (i.unit == 'u' && _quantity.text.isEmpty) _quantity.text = '1';
  }

  int? get _total => WorkTask.measuredCents(
    Pct.parse(_quantity.text),
    Money.parse(_price.text),
  );

  Future<void> _save({required bool another}) async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    try {
      await widget.onSave(
        (projectId) => WorkTask(
          id: const Uuid().v4(),
          projectId: projectId,
          name: _name.text.trim(),
          trade: _trade == _free ? _customTrade.text.trim() : _trade,
          quantity: Pct.parse(_quantity.text),
          unit: _unit,
          unitPriceCents: Money.parse(_price.text),
          budgetCents: _total,
          notes: _notes.text.trim(),
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showMessage(context, 'Enregistrement impossible : $e', error: true);
      }
      return;
    }
    if (!mounted) return;
    if (!another) {
      navigator.pop();
      return;
    }
    setState(() {
      _saving = false;
      _added++;
      _item = null;
      for (final c in [_name, _quantity, _price, _notes]) {
        c.clear();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final own = _item == null ? null : _ownPrice(_item!);
    final numbers = [FilteringTextInputFormatter.allow(RegExp(r'[0-9,. ]'))];
    return AlertDialog(
      title: const Text('Nouveau poste'),
      scrollable: true,
      content: SizedBox(
        width: AppSize.fieldRow,
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_added > 0)
                AppNotice(
                  '$_added poste${_added > 1 ? 's' : ''} '
                  'ajouté${_added > 1 ? 's' : ''}',
                  tone: AppTone.ok,
                ),
              FieldRow(
                children: [
                  AppDropdown<String>(
                    label: 'Corps de métier',
                    value: _trade,
                    items: {for (final t in worksTrades) t: t, _free: _free},
                    onChanged: (v) => setState(() {
                      _trade = v ?? _trade;
                      _item = null;
                    }),
                  ),
                  if (_trade == _free)
                    AppTextField(
                      controller: _customTrade,
                      label: 'Lequel ?',
                      hint: 'Ex. Ascenseur',
                    )
                  else
                    AppDropdown<WorkItem?>(
                      key: ValueKey('$_trade$_added'),
                      label: 'Poste courant',
                      value: _item,
                      items: {
                        null: 'Saisie libre',
                        for (final i in worksCatalog)
                          if (i.trade == _trade) i: i.label,
                      },
                      onChanged: (v) => setState(() => _choose(v)),
                    ),
                ],
              ),
              AppTextField(
                controller: _name,
                label: 'Poste',
                hint: 'Ex. Peinture du T2, 1er étage',
                required: true,
              ),
              FieldRow(
                children: [
                  AppTextField(
                    controller: _quantity,
                    label: 'Quantité',
                    required: true,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: numbers,
                    validator: (v) =>
                        Pct.parse(v) == null ? 'Quantité invalide' : null,
                    onChanged: (_) => setState(() {}),
                  ),
                  AppDropdown<String>(
                    key: ValueKey('unité $_unit'),
                    label: 'Unité',
                    value: _unit,
                    items: {for (final u in workUnits) u: u},
                    onChanged: (v) => setState(() => _unit = v ?? _unit),
                  ),
                  AppTextField(
                    controller: _price,
                    label: 'Prix unitaire TTC',
                    required: true,
                    suffixText: '€',
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: numbers,
                    validator: (v) =>
                        Money.parse(v) == null ? 'Montant invalide' : null,
                    onChanged: (_) => setState(() {}),
                  ),
                ],
              ),
              if (_item case final i?)
                AppHint(
                  'Courant : ${moneyShort(i.low * 100)} à '
                  '${moneyShort(i.high * 100)} par ${i.unit}, pose comprise.'
                  '${own == null ? '' : ' Repris : votre dernier prix.'}',
                ),
              AppTextField(controller: _notes, label: 'Notes', maxLines: 3),
              InfoRow('Total', _total == null ? '—' : Money.format(_total!)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(_added == 0 ? 'Annuler' : 'Fermer'),
        ),
        TextButton(
          onPressed: _saving ? null : () => _save(another: true),
          child: const Text('Ajouter un autre'),
        ),
        FilledButton(
          onPressed: _saving ? null : () => _save(another: false),
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}
