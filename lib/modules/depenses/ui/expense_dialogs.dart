import 'package:flutter/material.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../../domain/compta/allocation.dart';
import '../logic/capital_assistant.dart';
import '../models/expense.dart';
import '../models/expense_category.dart';

/// Montant signé : « -56,98 » -> -5698. Null si invalide ou vide.
int? parseSigned(String text) {
  final t = text.trim().replaceFirst('−', '-');
  final cents = Money.parse(t.startsWith('-') ? t.substring(1) : t);
  return cents == null ? null : (t.startsWith('-') ? -cents : cents);
}

/// Un bien sur lequel répartir une dépense.
typedef SplitTarget = ({
  String buildingId,
  String? propertyId,
  String name,
  double? surface,
  int rentCents,
});

Widget _dialog(
  BuildContext context, {
  required String title,
  required List<Widget> children,
  required VoidCallback? onApply,
  String apply = 'Appliquer',
}) => AlertDialog(
  title: Text(title),
  content: SizedBox(
    width: AppSize.reading,
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  ),
  actions: [
    TextButton(
      onPressed: () => Navigator.pop(context),
      child: const Text('Annuler'),
    ),
    FilledButton(onPressed: onApply, child: Text(apply)),
  ],
);

/// Assistant « Appel de fonds syndic » : les lignes, ou null si annulé.
Future<List<ExpenseLine>?> showSyndicDialog(
  BuildContext context, {
  required int totalCents,
  required ExpenseLine place,
}) => showDialog(
  context: context,
  builder: (_) => _SyndicDialog(totalCents: totalCents, place: place),
);

class _SyndicDialog extends StatefulWidget {
  const _SyndicDialog({required this.totalCents, required this.place});
  final int totalCents;
  final ExpenseLine place;

  @override
  State<_SyndicDialog> createState() => _SyndicDialogState();
}

class _SyndicDialogState extends State<_SyndicDialog> {
  final _current = TextEditingController();
  final _alur = TextEditingController();
  final _works = TextEditingController();
  final _refund = TextEditingController();
  final _recoverable = TextEditingController();
  late DateTime? _from = widget.place.periodStart;
  late DateTime? _to = widget.place.periodEnd;
  String? _error;

  @override
  void dispose() {
    for (final c in [_current, _alur, _works, _refund, _recoverable]) {
      c.dispose();
    }
    super.dispose();
  }

  void _apply() {
    int v(TextEditingController c) => Money.parse(c.text) ?? 0;
    final call = SyndicCall(
      currentCents: v(_current),
      alurCents: v(_alur),
      worksCents: v(_works),
      alurRefundCents: v(_refund),
      recoverableCents: v(_recoverable),
    );
    final total = widget.totalCents == 0 ? call.totalCents : widget.totalCents;
    final error = call.check(total);
    if (error != null) {
      setState(
        () => _error =
            '$error Lignes : ${Money.format(call.totalCents)}, '
            'appel : ${Money.format(total)}.',
      );
      return;
    }
    ExpenseLine line(ExpenseCategory? c, int cents, [int recoverable = 0]) =>
        ExpenseLine(
          category: c,
          buildingId: widget.place.buildingId,
          propertyId: widget.place.propertyId,
          amountCents: cents,
          recoverableCents: recoverable,
          periodStart: _from,
          periodEnd: _to,
        );
    Navigator.pop(context, [
      if (call.currentCents != 0)
        line(
          ExpenseCategory.syndicCourant,
          call.currentCents,
          call.recoverableCents,
        ),
      if (call.alurCents != 0) line(ExpenseCategory.syndicAlur, call.alurCents),
      // Charge ou immobilisation : à trancher avec l'assistant.
      if (call.worksCents != 0) line(null, call.worksCents),
      if (call.alurRefundCents != 0)
        line(ExpenseCategory.syndicAlur, -call.alurRefundCents),
    ]);
  }

  @override
  Widget build(BuildContext context) => _dialog(
    context,
    title: 'Appel de fonds du syndic',
    onApply: _apply,
    children: [
      if (widget.totalCents != 0)
        AppHint("Total de l'appel : ${Money.format(widget.totalCents)}"),
      MoneyField(controller: _current, label: 'Charges courantes'),
      MoneyField(controller: _alur, label: 'Fonds de travaux (ALUR)'),
      MoneyField(controller: _works, label: 'Travaux votés'),
      MoneyField(
        controller: _refund,
        label: 'Fonds de travaux remboursé (en moins)',
      ),
      MoneyField(
        controller: _recoverable,
        label: 'Part récupérable (« locatif »)',
      ),
      FieldRow(
        children: [
          DateField(
            label: 'Période du',
            value: _from,
            clearable: true,
            onChanged: (d) => setState(() => _from = d),
          ),
          DateField(
            label: 'au',
            value: _to,
            clearable: true,
            onChanged: (d) => setState(() => _to = d),
          ),
        ],
      ),
      if (_error != null) AppNotice(_error!, tone: AppTone.bad),
    ],
  );
}

/// Assistant « Taxe foncière » : une ligne par immeuble.
Future<List<ExpenseLine>?> showPropertyTaxDialog(
  BuildContext context, {
  required int totalCents,
  required List<SplitTarget> buildings,
  required int year,
}) => showDialog(
  context: context,
  builder: (_) =>
      _TaxDialog(totalCents: totalCents, buildings: buildings, year: year),
);

class _TaxDialog extends StatefulWidget {
  const _TaxDialog({
    required this.totalCents,
    required this.buildings,
    required this.year,
  });
  final int totalCents;
  final List<SplitTarget> buildings;
  final int year;

  @override
  State<_TaxDialog> createState() => _TaxDialogState();
}

class _TaxDialogState extends State<_TaxDialog> {
  late final _totals = [
    for (final _ in widget.buildings) TextEditingController(),
  ];
  late final _wastes = [
    for (final _ in widget.buildings) TextEditingController(),
  ];
  final _fees = TextEditingController();
  String? _error;

  @override
  void dispose() {
    for (final c in [..._totals, ..._wastes, _fees]) {
      c.dispose();
    }
    super.dispose();
  }

  void _apply() {
    final used = [
      for (final (i, b) in widget.buildings.indexed)
        if ((Money.parse(_totals[i].text) ?? 0) > 0)
          (
            target: b,
            tax: (
              totalCents: Money.parse(_totals[i].text)!,
              wasteCents: Money.parse(_wastes[i].text) ?? 0,
            ),
          ),
    ];
    if (used.isEmpty) {
      setState(() => _error = "Indiquez les cotisations d'au moins un bien.");
      return;
    }
    if (used.any((u) => u.tax.wasteCents > u.tax.totalCents)) {
      setState(
        () => _error = 'Les ordures ménagères sont comprises dans le total.',
      );
      return;
    }
    final due = allocatePropertyTax([
      for (final u in used) u.tax,
    ], Money.parse(_fees.text) ?? 0);
    final sum = due.fold<int>(0, (a, b) => a + b);
    if (widget.totalCents != 0 && sum != widget.totalCents) {
      setState(
        () => _error =
            'Cotisations et frais : ${Money.format(sum)}, avis : '
            '${Money.format(widget.totalCents)}.',
      );
      return;
    }
    Navigator.pop(context, [
      for (final (i, u) in used.indexed)
        ExpenseLine(
          category: ExpenseCategory.taxeFonciere,
          buildingId: u.target.buildingId,
          amountCents: due[i],
          recoverableCents: u.tax.wasteCents,
          periodStart: DateTime(widget.year),
          periodEnd: DateTime(widget.year, 12, 31),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) => _dialog(
    context,
    title: 'Taxe foncière ${widget.year}',
    onApply: _apply,
    children: [
      AppHint(
        [
          if (widget.totalCents != 0)
            "Total de l'avis : ${Money.format(widget.totalCents)}.",
          'Pour chaque bien, le total des cotisations et la part « ordures '
              'ménagères » (TEOM), récupérable.',
        ].join(' '),
      ),
      for (final (i, b) in widget.buildings.indexed) ...[
        SectionTitle(b.name),
        MoneyField(controller: _totals[i], label: 'Total des cotisations'),
        MoneyField(controller: _wastes[i], label: 'dont ordures ménagères'),
      ],
      const SectionTitle("Toute l'année"),
      MoneyField(controller: _fees, label: 'Frais de gestion'),
      if (_error != null) AppNotice(_error!, tone: AppTone.bad),
    ],
  );
}

enum _SplitKey {
  equal('Parts égales'),
  surface('Surface'),
  shares('Tantièmes'),
  rent('Loyers');

  const _SplitKey(this.label);
  final String label;
}

/// Répartition d'un montant sur plusieurs biens selon une clé.
Future<List<ExpenseLine>?> showSplitDialog(
  BuildContext context, {
  required int totalCents,
  required ExpenseCategory? category,
  required List<SplitTarget> targets,
}) => showDialog(
  context: context,
  builder: (_) => _SplitDialog(
    totalCents: totalCents,
    category: category,
    targets: targets,
  ),
);

class _SplitDialog extends StatefulWidget {
  const _SplitDialog({
    required this.totalCents,
    required this.category,
    required this.targets,
  });
  final int totalCents;
  final ExpenseCategory? category;
  final List<SplitTarget> targets;

  @override
  State<_SplitDialog> createState() => _SplitDialogState();
}

class _SplitDialogState extends State<_SplitDialog> {
  late final _weights = [
    for (final _ in widget.targets) TextEditingController(text: '1'),
  ];
  late final _on = [for (final t in widget.targets) t.propertyId == null];
  _SplitKey _key = _SplitKey.equal;
  String? _error;

  @override
  void dispose() {
    for (final c in _weights) {
      c.dispose();
    }
    super.dispose();
  }

  void _setKey(_SplitKey k) => setState(() {
    _key = k;
    for (final (i, t) in widget.targets.indexed) {
      _weights[i].text = switch (k) {
        _SplitKey.equal => '1',
        _SplitKey.surface => t.surface == null ? '' : Pct.toInput(t.surface!),
        _SplitKey.shares => '',
        _SplitKey.rent => t.rentCents == 0 ? '' : Money.toInput(t.rentCents),
      };
    }
  });

  void _apply() {
    final used = <(SplitTarget, double)>[];
    for (final (i, t) in widget.targets.indexed) {
      if (!_on[i]) continue;
      final w = Pct.parse(_weights[i].text);
      if (w == null || w <= 0) {
        setState(() => _error = 'Valeur manquante pour ${t.name}.');
        return;
      }
      used.add((t, w));
    }
    if (used.isEmpty) {
      setState(() => _error = 'Choisissez au moins un bien.');
      return;
    }
    final parts = allocate(widget.totalCents, [for (final u in used) u.$2]);
    Navigator.pop(context, [
      for (final (i, u) in used.indexed)
        ExpenseLine(
          category: widget.category,
          buildingId: u.$1.buildingId,
          propertyId: u.$1.propertyId,
          amountCents: parts[i],
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) => _dialog(
    context,
    title: 'Répartir ${Money.format(widget.totalCents)}',
    onApply: _apply,
    children: [
      AppDropdown<_SplitKey>(
        label: 'Selon',
        value: _key,
        items: {for (final k in _SplitKey.values) k: k.label},
        onChanged: (k) => _setKey(k!),
      ),
      for (final (i, t) in widget.targets.indexed) ...[
        AppCheck(
          title: t.name,
          value: _on[i],
          onChanged: (v) => setState(() => _on[i] = v),
        ),
        if (_on[i] && _key != _SplitKey.equal)
          AppTextField(
            controller: _weights[i],
            label: _key.label,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
          ),
      ],
      if (_error != null) AppNotice(_error!, tone: AppTone.bad),
    ],
  );
}

/// Assistant « charge ou immobilisation » : décision et catégorie proposée.
Future<(CapitalDecision, ExpenseCategory)?> showCapitalDialog(
  BuildContext context, {
  required DateTime date,
  required String author,
  required List<(Expense, CapitalDecision)> previous,
}) => showDialog(
  context: context,
  builder: (_) =>
      _CapitalDialog(date: date, author: author, previous: previous),
);

class _CapitalDialog extends StatefulWidget {
  const _CapitalDialog({
    required this.date,
    required this.author,
    required this.previous,
  });
  final DateTime date;
  final String author;
  final List<(Expense, CapitalDecision)> previous;

  @override
  State<_CapitalDialog> createState() => _CapitalDialogState();
}

class _CapitalDialogState extends State<_CapitalDialog> {
  final _unit = TextEditingController();
  late final _by = TextEditingController(text: widget.author);
  CapitalAnswer? _answer;

  /// Choix de l'utilisateur contre la proposition.
  bool? _override;

  @override
  void dispose() {
    _unit.dispose();
    _by.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final advice = _answer == null
        ? null
        : adviseCapital(
            _answer!,
            unitCents: Money.parse(_unit.text),
            date: widget.date,
          );
    final choice = _override ?? advice?.capitalized;
    return _dialog(
      context,
      title: 'Charge ou immobilisation ?',
      apply: 'Garder ce choix',
      onApply: advice == null || choice == null
          ? null
          : () {
              final furniture =
                  _answer == CapitalAnswer.equipment ||
                  _answer == CapitalAnswer.initialEquipment;
              Navigator.pop(context, (
                CapitalDecision(
                  capitalized: choice,
                  reason: choice == advice.capitalized
                      ? advice.reason
                      : '${advice.reason} (choix contraire à la proposition)',
                  by: _by.text.trim(),
                  date: DateUtils.dateOnly(DateTime.now()),
                ),
                switch ((choice, furniture)) {
                  (true, true) => ExpenseCategory.meubles,
                  (true, false) => ExpenseCategory.travauxImmobilises,
                  (false, true) => ExpenseCategory.petitEquipement,
                  (false, false) => ExpenseCategory.entretien,
                },
              ));
            },
      children: [
        const AppHint(
          "Répondez pour un objet, pas pour tout le ticket. Votre propre "
          'travail ne se compte jamais.',
        ),
        for (final a in CapitalAnswer.values)
          AppCheck(
            title: a.label,
            value: _answer == a,
            onChanged: (_) => setState(() {
              _answer = a;
              _override = null;
            }),
          ),
        if (_answer != null) ...[
          MoneyFieldLive(
            controller: _unit,
            label: "Prix hors taxes d'un objet",
            onChanged: () => setState(() => _override = null),
          ),
          if (advice == null)
            const AppHint('Indiquez le prix pour obtenir une proposition.')
          else ...[
            AppHint('Proposition : ${advice.reason}.'),
            if (advice.warning != null)
              AppNotice(advice.warning!, tone: AppTone.warn),
            const SizedBox(height: AppSpace.s),
            Align(
              alignment: Alignment.centerLeft,
              child: AppSegments<bool>(
                value: choice!,
                items: const {false: 'Charge', true: 'Immobilisation'},
                onChanged: (v) => setState(() => _override = v),
              ),
            ),
          ],
          AppTextField(controller: _by, label: 'Décidé par'),
        ],
        if (widget.previous.isNotEmpty) ...[
          const SectionTitle('Vos derniers choix'),
          for (final (e, d) in widget.previous)
            AppHint(
              '${e.title}, ${Money.format(e.totalCents)} : '
              '${d.capitalized ? 'immobilisation' : 'charge'} (${d.reason})',
            ),
        ],
      ],
    );
  }
}

/// Montant dont chaque frappe compte (proposition recalculée).
class MoneyFieldLive extends StatelessWidget {
  const MoneyFieldLive({
    super.key,
    required this.controller,
    required this.label,
    required this.onChanged,
    this.signed = false,
    this.required = false,
  });
  final TextEditingController controller;
  final String label;
  final VoidCallback onChanged;

  /// Accepte un montant négatif (remboursement déduit).
  final bool signed;
  final bool required;

  @override
  Widget build(BuildContext context) => AppTextField(
    controller: controller,
    label: label,
    required: required,
    suffixText: '€',
    keyboardType: TextInputType.numberWithOptions(
      decimal: true,
      signed: signed,
    ),
    onChanged: (_) => onChanged(),
    validator: (v) => v == null || v.trim().isEmpty
        ? null
        : (signed ? parseSigned(v) : Money.parse(v)) == null
        ? 'Montant invalide'
        : null,
  );
}
