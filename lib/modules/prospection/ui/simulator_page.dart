import 'package:flutter/material.dart' hide Simulation;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../../domain/finance/rentability.dart';
import '../models/simulation.dart';
import '../prospection_providers.dart';

/// Simulateur de rentabilité : hypothèses à gauche, résultats en direct à
/// droite (onglets sur iPhone).
class SimulatorPage extends ConsumerStatefulWidget {
  const SimulatorPage({super.key, required this.simulationId});
  final String simulationId;

  @override
  ConsumerState<SimulatorPage> createState() => _SimulatorPageState();
}

/// Champ du formulaire : clé, libellé, type.
enum _Kind { money, pct, int }

class _F {
  const _F(this.key, this.label, this.kind, {this.hint});
  final String key;
  final String label;
  final _Kind kind;
  final String? hint;
}

const _sections = <(String, List<_F>)>[
  (
    'Achat',
    [
      _F('priceCents', 'Prix net vendeur', _Kind.money),
      _F(
        'notaryFeesCents',
        'Frais de notaire',
        _Kind.money,
        hint: 'Vide = 8 % du prix',
      ),
      _F('agencyFeesCents', "Frais d'agence", _Kind.money),
      _F('worksCents', 'Travaux', _Kind.money),
      _F('furnitureCents', 'Mobilier', _Kind.money),
      _F('bankFeesCents', 'Frais bancaires', _Kind.money),
    ],
  ),
  (
    'Financement',
    [
      _F('downPaymentCents', 'Apport', _Kind.money),
      _F('loanRatePct', 'Taux du prêt (%)', _Kind.pct),
      _F('loanYears', 'Durée (ans)', _Kind.int),
      _F('loanInsurancePct', 'Assurance (%/an)', _Kind.pct),
    ],
  ),
  (
    'Loyers',
    [
      _F('monthlyRentCents', 'Loyers mensuels HC (total)', _Kind.money),
      _F('vacancyPct', 'Vacance et impayés (%)', _Kind.pct),
    ],
  ),
  (
    'Charges annuelles non récupérables',
    [
      _F('propertyTaxCents', 'Taxe foncière', _Kind.money),
      _F('insuranceCents', 'Assurance PNO', _Kind.money),
      _F('coproChargesCents', 'Copropriété', _Kind.money),
      _F('managementPct', 'Gestion (% loyers)', _Kind.pct),
      _F('maintenanceCents', 'Entretien', _Kind.money),
      _F('otherChargesCents', 'Autres (CFE, comptable…)', _Kind.money),
    ],
  ),
  (
    'Fiscalité et projection',
    [
      _F('marginalTaxPct', 'Tranche marginale (%)', _Kind.pct),
      _F('holdYears', 'Durée de détention (ans)', _Kind.int),
      _F('rentIndexPct', 'Hausse des loyers (%/an)', _Kind.pct),
      _F('chargesIndexPct', 'Hausse des charges (%/an)', _Kind.pct),
      _F('appreciationPct', 'Revalorisation du bien (%/an)', _Kind.pct),
      _F('landSharePct', 'Part du terrain (%)', _Kind.pct),
    ],
  ),
];

class _SimulatorPageState extends ConsumerState<SimulatorPage> {
  final _name = TextEditingController();
  final Map<String, TextEditingController> _c = {};
  Simulation? _sim;
  RentabilityInputs _inputs = const RentabilityInputs();
  TaxRegime _regime = TaxRegime.reelFoncier;
  bool _loading = true;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final sim = await ref
        .read(simulationRepositoryProvider)
        .getById(widget.simulationId);
    if (sim != null) {
      _sim = sim;
      _name.text = sim.name;
      _inputs = sim.inputs;
      _regime = sim.inputs.regime;
      final json = sim.inputs.toJson();
      for (final (_, fields) in _sections) {
        for (final f in fields) {
          final v = json[f.key];
          _c[f.key] = TextEditingController(
            text: v == null
                ? ''
                : switch (f.kind) {
                    _Kind.money => Money.toInput((v as num).toInt()),
                    _Kind.pct => Pct.toInput((v as num).toDouble()),
                    _Kind.int => '$v',
                  },
          );
        }
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  void dispose() {
    _name.dispose();
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// Relit tous les champs et recalcule.
  void _recompute() {
    final json = <String, Object?>{'regime': _regime.name};
    for (final (_, fields) in _sections) {
      for (final f in fields) {
        final text = _c[f.key]!.text;
        json[f.key] = switch (f.kind) {
          _Kind.money => Money.parse(text),
          _Kind.pct => Pct.parse(text),
          _Kind.int => int.tryParse(text.trim()),
        };
      }
    }
    setState(() {
      _inputs = RentabilityInputs.fromJson(json);
      _dirty = true;
    });
  }

  Future<void> _save() async {
    final sim = _sim;
    if (sim == null) return;
    final updated = sim.copyWith(
      name: _name.text.trim().isEmpty ? sim.name : _name.text.trim(),
      inputs: _inputs,
    );
    await ref.read(simulationRepositoryProvider).save(updated);
    _sim = updated;
    if (!mounted) return;
    setState(() => _dirty = false);
    showMessage(context, 'Simulation enregistrée');
  }

  /// Copie de la simulation (valeurs à l'écran) pour tester une variante :
  /// prix négocié, autre financement… Les modifications en cours sont
  /// d'abord enregistrées.
  Future<void> _duplicate() async {
    if (_sim == null) return;
    if (_dirty) await _save();
    if (!mounted || _sim == null) return;
    final copy = _sim!.duplicate(id: const Uuid().v4());
    await ref.read(simulationRepositoryProvider).save(copy);
    if (!mounted) return;
    showMessage(context, 'Simulation dupliquée : modifiez la copie');
    context.go('/prospection/simulations/${copy.id}');
  }

  Future<void> _delete() async {
    final ok = await confirmDialog(
      context,
      title: 'Supprimer cette simulation ?',
      message: 'Cette action est définitive.',
      confirmLabel: 'Supprimer',
      destructive: true,
    );
    if (!ok || _sim == null) return;
    await ref.read(simulationRepositoryProvider).delete(_sim!.id);
    if (!mounted) return;
    final opp = _sim!.opportunityId;
    // L'adresse de la piste redirige vers son projet.
    context.go(
      opp == null
          ? '/prospection?onglet=simulations'
          : '/prospection/pistes/$opp',
    );
  }

  Widget _field(_F f) => AppTextField(
    controller: _c[f.key]!,
    label: f.label,
    hint: f.hint,
    suffixText: f.kind == _Kind.money ? '€' : null,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9,. ]'))],
    onChanged: (_) => _recompute(),
  );

  Widget _form() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      AppTextField(
        controller: _name,
        label: 'Nom du scénario',
        onChanged: (_) => setState(() => _dirty = true),
      ),
      for (final (title, fields) in _sections) ...[
        SectionTitle(title),
        if (title.startsWith('Fiscalité'))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: DropdownButtonFormField<TaxRegime>(
              initialValue: _regime,
              decoration: const InputDecoration(
                labelText: 'Régime fiscal',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final r in TaxRegime.values)
                  DropdownMenuItem(value: r, child: Text(r.label)),
              ],
              onChanged: (v) {
                _regime = v ?? _regime;
                _recompute();
              },
            ),
          ),
        for (var k = 0; k < fields.length; k += 2)
          FieldRow(
            children: [
              _field(fields[k]),
              if (k + 1 < fields.length) _field(fields[k + 1]),
            ],
          ),
      ],
      const SizedBox(height: 80),
    ],
  );

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_sim == null) {
      return const PageScaffold(
        title: 'Simulation',
        breadcrumbs: [('Prospection', '/prospection')],
        body: EmptyState(
          icon: Icons.search_off,
          title: 'Simulation introuvable',
        ),
      );
    }
    final result = RentabilityResult(_inputs);
    final opp = _sim!.opportunityId == null
        ? null
        : ref.watch(opportunityProvider(_sim!.opportunityId!));
    final actions = [
      IconButton(
        tooltip: 'Dupliquer',
        icon: const Icon(Icons.copy_all_outlined),
        onPressed: _duplicate,
      ),
      IconButton(
        tooltip: 'Supprimer',
        icon: const Icon(Icons.delete_outline),
        onPressed: _delete,
      ),
      FilledButton.icon(
        onPressed: _dirty ? _save : null,
        icon: const Icon(Icons.save_outlined),
        label: const Text('Enregistrer'),
      ),
    ];
    final crumbs = <Crumb>[
      ('Prospection', '/prospection'),
      if (opp != null)
        (
          opp.title,
          opp.buildingId == null
              ? '/prospection/pistes/${opp.id}'
              : '/prospection/projets/${opp.buildingId}',
        ),
    ];

    // Côte à côte seulement si la place suffit (barre latérale comprise).
    if (MediaQuery.sizeOf(context).width >= 1200) {
      return PageScaffold(
        title: _name.text.isEmpty ? 'Simulation' : _name.text,
        breadcrumbs: crumbs,
        maxWidth: double.infinity,
        actions: actions,
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 460, child: _form()),
            const VerticalDivider(width: 1),
            Expanded(child: SimulationResultView(result: result)),
          ],
        ),
      );
    }
    return DefaultTabController(
      length: 2,
      child: PageScaffold(
        title: _name.text.isEmpty ? 'Simulation' : _name.text,
        breadcrumbs: crumbs,
        actions: actions,
        bottom: const TabBar(
          tabs: [
            Tab(text: 'Hypothèses'),
            Tab(text: 'Résultats'),
          ],
        ),
        body: TabBarView(
          children: [
            _form(),
            SimulationResultView(result: result),
          ],
        ),
      ),
    );
  }
}

/// Résultats d'une simulation : chiffres clés et projection annuelle.
class SimulationResultView extends StatelessWidget {
  const SimulationResultView({super.key, required this.result});
  final RentabilityResult result;

  @override
  Widget build(BuildContext context) {
    final r = result;
    final i = r.inputs;
    final theme = Theme.of(context);
    Color cfColor(int v) =>
        v >= 0 ? AppTokens.location : theme.colorScheme.error;
    final breakEven = r.breakEvenPriceCents;

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 48),
      children: [
        StatGrid(
          children: [
            StatCard(
              label: 'Coût total',
              value: moneyShort(i.totalCostCents),
              icon: Icons.account_balance_wallet_outlined,
              caption: 'Emprunt ${moneyShort(i.loanCents)}',
            ),
            StatCard(
              label: 'Mensualité',
              value: Money.format(i.loan.monthlyTotalCents),
              icon: Icons.account_balance_outlined,
              color: AppTokens.acquisition,
              caption:
                  '${i.loanYears} ans · coût du crédit ${moneyShort(i.loan.totalCostCents)}',
            ),
            StatCard(
              label: 'Rendement brut',
              value: Pct.ratio(r.grossYield),
              icon: Icons.trending_up,
              caption:
                  'Net ${Pct.ratio(r.netYield)} · net-net ${Pct.ratio(r.netNetYield)}',
            ),
            StatCard(
              label: 'Cash-flow mensuel',
              value: Money.format(r.monthlyCashflowAfterTax),
              icon: Icons.savings_outlined,
              color: cfColor(r.monthlyCashflowAfterTax),
              caption:
                  'Après impôt · avant : ${Money.format(r.monthlyCashflowBeforeTax)}',
            ),
            StatCard(
              label: 'Impôt année 1',
              value: Money.format(r.firstYear.tax),
              icon: Icons.receipt_outlined,
              color: AppTokens.travaux,
              caption: i.regime.label,
            ),
            StatCard(
              label: 'TRI sur l\'apport',
              value: Pct.ratio(r.irr),
              icon: Icons.show_chart,
              color: AppTokens.prospection,
              caption: r.irr == null && i.downPaymentCents == 0
                  ? 'Sans apport : non calculable'
                  : 'Sur ${i.holdYears} ans, revente incluse',
            ),
            StatCard(
              label: 'Enrichissement',
              value: moneyShort(r.netGainCents),
              icon: Icons.emoji_events_outlined,
              color: cfColor(r.netGainCents),
              caption: 'Revente estimée ${moneyShort(r.resaleCents)}',
            ),
            StatCard(
              label: "Prix d'équilibre",
              value: breakEven == null ? '—' : moneyShort(breakEven),
              icon: Icons.balance_outlined,
              caption: 'Prix max. pour un cash-flow ≥ 0',
            ),
          ],
        ),
        const SizedBox(height: 12),
        SectionCard(
          title: 'Projection annuelle',
          padding: EdgeInsets.zero,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              headingTextStyle: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              dataTextStyle: theme.textTheme.bodySmall,
              columnSpacing: 18,
              columns: const [
                DataColumn(label: Text('Année')),
                DataColumn(label: Text('Loyers'), numeric: true),
                DataColumn(label: Text('Charges'), numeric: true),
                DataColumn(label: Text('Crédit'), numeric: true),
                DataColumn(label: Text('Dont intérêts'), numeric: true),
                DataColumn(label: Text('Amortiss.'), numeric: true),
                DataColumn(label: Text('Impôt'), numeric: true),
                DataColumn(label: Text('Cash-flow'), numeric: true),
                DataColumn(label: Text('Capital dû'), numeric: true),
              ],
              rows: [
                for (final y in r.years)
                  DataRow(
                    cells: [
                      DataCell(Text('${y.year}')),
                      DataCell(Text(moneyShort(y.rents))),
                      DataCell(Text(moneyShort(y.charges))),
                      DataCell(Text(moneyShort(y.loanPayments))),
                      DataCell(Text(moneyShort(y.interest))),
                      DataCell(Text(moneyShort(y.amortization))),
                      DataCell(Text(moneyShort(y.tax))),
                      DataCell(
                        Text(
                          moneyShort(y.cashflowAfterTax),
                          style: TextStyle(color: cfColor(y.cashflowAfterTax)),
                        ),
                      ),
                      DataCell(Text(moneyShort(y.remainingLoan))),
                    ],
                  ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            'Estimation simplifiée : fiscalité sans report de déficit, '
            'prélèvements sociaux 17,2 %, IS 15 % jusqu\'à 42 500 € puis 25 %, '
            'amortissements bâti 30 ans, travaux 15 ans, mobilier 7 ans.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}
