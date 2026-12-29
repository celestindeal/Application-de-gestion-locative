import 'package:flutter/material.dart' hide Simulation;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../../domain/compta/fiscal_rules.dart';
import '../../../domain/finance/analysis.dart';
import '../../../domain/finance/rentability.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../../travaux/models/work_project.dart';
import '../../travaux/travaux_providers.dart';
import '../models/simulation.dart';
import '../prospection_providers.dart';
import 'project_analysis.dart';
import 'rent_lines_dialog.dart';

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
  const _F(this.key, this.label, this.kind, {this.hint, this.helper});
  final String key;
  final String label;
  final _Kind kind;
  final String? hint;
  final String? helper;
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
    'Chantier',
    [
      _F('constructionMonths', 'Durée sans loyer (mois)', _Kind.int),
      _F('constructionMonthlyCents', 'Frais fixes par mois', _Kind.money),
      _F('drawnSharePct', 'Prêt débloqué en moyenne (%)', _Kind.pct),
    ],
  ),
  (
    'Financement',
    [
      _F('downPaymentCents', 'Apport', _Kind.money),
      _F('loanRatePct', 'Taux du prêt (%)', _Kind.pct),
      _F('loanYears', 'Durée (ans)', _Kind.int),
      _F('loanInsurancePct', 'Assurance (%/an)', _Kind.pct),
      _F(
        'maxLoanCents',
        'Prêt maximum accordé',
        _Kind.money,
        hint: 'Vide = pas de limite',
      ),
    ],
  ),
  (
    'Loyers',
    [
      _F('monthlyRentCents', 'Loyers par mois (total)', _Kind.money),
      _F('vacancyPct', 'Vacance et impayés (%)', _Kind.pct),
    ],
  ),
  (
    'Charges annuelles à votre charge',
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
    'Fiscalité et évolution',
    [
      _F('marginalTaxPct', 'Tranche marginale (%)', _Kind.pct),
      _F('landSharePct', 'Part du terrain (%)', _Kind.pct),
      _F('rentIndexPct', 'Hausse des loyers (%/an)', _Kind.pct),
      _F('chargesIndexPct', 'Hausse des charges (%/an)', _Kind.pct),
    ],
  ),
  (
    'Revente',
    [
      _F('resalePriceCents', 'Prix de revente', _Kind.money),
      _F('holdYears', 'Après combien d’années', _Kind.int),
      _F('resaleFeesPct', 'Frais de vente (% du prix)', _Kind.pct),
      _F(
        'prepaymentPenaltyPct',
        'Indemnités de remboursement anticipé (%)',
        _Kind.pct,
        helper: 'Du capital restant dû : voir l’offre de prêt',
      ),
    ],
  ),
  (
    _landSaleTitle,
    [
      _F(
        'landSaleNetCents',
        'Revente du terrain, net après frais, TVA et impôt',
        _Kind.money,
        hint: 'Vide = pas de vente',
      ),
    ],
  ),
];

/// Section repliée : elle ne change aucun résultat principal.
const _landSaleTitle = 'Terrain, en option';

class _SimulatorPageState extends ConsumerState<SimulatorPage> {
  final _name = TextEditingController();
  final Map<String, TextEditingController> _c = {};
  Simulation? _sim;
  RentabilityInputs _inputs = const RentabilityInputs();
  TaxRegime _regime = TaxRegime.reelFoncier;
  bool _atFirstTax = false;
  LoanDeferral _deferral = LoanDeferral.total;
  bool _landSaleOpen = false;
  List<RentLine> _rentLines = const [];

  /// Chantiers dont le chiffrage a donné le montant des travaux.
  List<String> _workProjectIds = const [];
  bool _loading = true;
  bool _dirty = false;

  /// Hypothèses, à gauche des résultats.
  static const _formWidth = 400.0;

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
      _atFirstTax = sim.inputs.resaleAtFirstTax;
      _deferral = sim.inputs.loanDeferral;
      _landSaleOpen = LandSale.of(sim.inputs) != null;
      _rentLines = sim.rentLines;
      _workProjectIds = sim.workProjectIds;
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
    // Une hypothèse sans champ à l'écran garde sa valeur.
    final json = <String, Object?>{
      ..._inputs.toJson(),
      'regime': _regime.name,
      'resaleAtFirstTax': _atFirstTax,
      'loanDeferral': _deferral.name,
    };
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
      rentLines: _rentLines,
      workProjectIds: _workProjectIds,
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

  /// Champs utiles au chantier, au régime et au moment de revente choisis.
  bool _shown(_F f) => switch (f.key) {
    'constructionMonthlyCents' || 'drawnSharePct' => _inputs.hasConstruction,
    'marginalTaxPct' => _regime != TaxRegime.sciIs,
    'landSharePct' => _regime.amortizes,
    'holdYears' => !_inputs.sellsAtFirstTax || _result.neverTaxed,
    _ => true,
  };

  /// Tout ce qui entre dans le coût total, pour le retrouver en additionnant.
  Widget _costDetail() {
    final i = _inputs;
    return AppSum(
      rows: [
        ('Prix net vendeur', Money.format(i.priceCents)),
        (
          i.notaryFeesCents == null
              ? 'Frais de notaire (8 % estimés)'
              : 'Frais de notaire',
          Money.format(i.effectiveNotaryFeesCents),
        ),
        for (final (label, cents) in [
          ('Frais d’agence', i.agencyFeesCents),
          ('Travaux', i.worksCents),
          ('Mobilier', i.furnitureCents),
          ('Frais bancaires', i.bankFeesCents),
          (
            'Frais fixes du chantier (${i.constructionMonths} mois)',
            i.constructionFeesCents,
          ),
        ])
          if (cents != 0) (label, Money.format(cents)),
      ],
      total: ('Coût total du projet', Money.format(i.totalCostCents)),
    );
  }

  Widget _loanDetail() {
    final i = _inputs;
    final rest = i.totalCostCents - i.downPaymentCents;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSum(
          rows: [
            ('Coût total du projet', Money.format(i.totalCostCents)),
            ('Apport', _minus(i.downPaymentCents)),
          ],
          total: (
            rest < 0 ? 'Apport en trop' : 'Reste à emprunter',
            Money.format(rest.abs()),
          ),
        ),
        if (i.capitalizedInterestCents > 0)
          AppSum(
            rows: [
              ('Emprunt', Money.format(i.loanCents)),
              ('Intérêts du différé', Money.format(i.capitalizedInterestCents)),
            ],
            total: ('Capital à rembourser', Money.format(i.repaidCapitalCents)),
          ),
        if (i.loanShortfallCents > 0)
          AppNotice(
            'L’emprunt dépasse le prêt maximum de '
            '${moneyShort(i.maxLoanCents!)} : il manque '
            '${moneyShort(i.loanShortfallCents)}.',
            tone: AppTone.bad,
          ),
      ],
    );
  }

  /// Différé du prêt et ce qu'il coûte ; rien sans chantier.
  List<Widget> _construction() {
    final i = _inputs;
    if (!i.hasConstruction) return const [];
    return [
      AppDropdown<LoanDeferral>(
        label: 'Différé du prêt',
        value: _deferral,
        items: const {
          LoanDeferral.total: 'Total : intérêts ajoutés au prêt',
          LoanDeferral.partial: 'Partiel : intérêts payés chaque mois',
        },
        onChanged: (v) {
          _deferral = v ?? _deferral;
          _recompute();
        },
      ),
      AppHint(
        'Frais fixes : taxe foncière, assurance, eau, électricité. Le différé '
        'dure autant que le chantier. Intérêts du chantier : '
        '${Money.format(i.constructionInterestCents)}, estimation simple sur '
        'la part débloquée, sans intérêts sur les intérêts.',
      ),
    ];
  }

  String _label(_F f) => !_inputs.hasConstruction
      ? f.label
      : switch (f.key) {
          'loanYears' => 'Durée de remboursement après le chantier (ans)',
          'holdYears' => 'Après combien d’années de location',
          _ => f.label,
        };

  /// Repliée, la section dit quand même ce qui est saisi.
  Widget _landSaleHint() {
    final sale = LandSale.of(_inputs);
    return AppHint(
      _landSaleOpen
          ? 'Ne change ni les résultats, ni le prix maximum, ni les '
                'comparaisons : un bloc à part montre ce que la vente '
                'apporterait.'
          : sale == null
          ? 'Vendre une partie du terrain à la fin du chantier.'
          : 'Vente envisagée : ${Money.format(sale.netCents)} net.',
    );
  }

  List<Widget> _fieldRows(List<_F> fields) => [
    for (var k = 0; k < fields.length; k += 2)
      FieldRow(children: [for (final f in fields.skip(k).take(2)) _field(f)]),
  ];

  Widget _field(_F f) => AppTextField(
    controller: _c[f.key]!,
    label: _label(f),
    hint: f.key == 'resalePriceCents'
        ? 'Vide = achat ${Pct.toInput(_inputs.appreciationPct)} %/an'
        : f.hint,
    helper: f.helper,
    suffixText: f.kind == _Kind.money ? '€' : null,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9,. ]'))],
    onChanged: (_) {
      // Montant saisi à la main : il ne suit plus le chiffrage.
      if (f.key == 'worksCents') _workProjectIds = const [];
      _recompute();
    },
  );

  /// Travaux : d'où vient le montant, et reprise du chiffrage.
  Widget _worksSource(String buildingId) {
    final projects = ref.watch(projectsOfBuildingProvider(buildingId));
    if (projects.isEmpty) return const SizedBox.shrink();
    final linked = projects.where((p) => _workProjectIds.contains(p.id));
    final same =
        linked.isNotEmpty &&
        worksEstimate(ref, _workProjectIds) == _inputs.worksCents;
    return AppNotice(
      same
          ? 'Travaux repris du chiffrage : '
                '${linked.map((p) => p.name).join(', ')}.'
          : 'Chiffrage des travaux : '
                '${moneyShort(worksEstimate(ref, projects.map((p) => p.id)))}.',
      action: same && projects.length == 1
          ? null
          : TextButton(
              onPressed: () => _pickWorks(projects),
              child: Text(same ? 'Changer' : 'Reprendre'),
            ),
    );
  }

  Future<void> _pickWorks(List<WorkProject> projects) async {
    final chosen = {
      for (final p in projects)
        if (_workProjectIds.isEmpty || _workProjectIds.contains(p.id)) p.id,
    };
    if (projects.length > 1) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (dialog) => StatefulBuilder(
          builder: (dialog, setState) => AlertDialog(
            title: const Text('Travaux de ce scénario'),
            scrollable: true,
            content: SizedBox(
              width: AppSize.reading,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final p in projects)
                    AppCheck(
                      title: p.name,
                      subtitle: moneyShort(
                        ref.read(projectBudgetProvider(p.id)).plannedCents,
                      ),
                      value: chosen.contains(p.id),
                      onChanged: (v) => setState(
                        () => v ? chosen.add(p.id) : chosen.remove(p.id),
                      ),
                    ),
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
                child: const Text('Reprendre'),
              ),
            ],
          ),
        ),
      );
      if (ok != true || !mounted) return;
    }
    final ids = [
      for (final p in projects)
        if (chosen.contains(p.id)) p.id,
    ];
    _workProjectIds = ids;
    _c['worksCents']!.text = Money.toInput(
      ids.fold(
        0,
        (s, id) => s + ref.read(projectBudgetProvider(id)).plannedCents,
      ),
    );
    _recompute();
  }

  /// Loyers : détail par logement, prérempli avec les lots du projet.
  Widget _rentDetail() {
    final total = _rentLines.fold<int>(0, (s, l) => s + l.rentCents);
    return AppNotice(
      _rentLines.isEmpty
          ? 'Ce que vous encaissez, tous logements confondus.'
          : total == _inputs.monthlyRentCents
          ? 'Total de ${_rentLines.length} '
                'logement${_rentLines.length > 1 ? 's' : ''}.'
          : 'Le détail par logement donne ${moneyShort(total)}.',
      tone: _rentLines.isNotEmpty && total != _inputs.monthlyRentCents
          ? AppTone.warn
          : AppTone.neutral,
      action: TextButton(
        onPressed: _editRents,
        child: Text(_rentLines.isEmpty ? 'Détailler' : 'Modifier'),
      ),
    );
  }

  Future<void> _editRents() async {
    final id = _sim?.buildingId;
    final lines = await editRentLines(
      context,
      _rentLines.isNotEmpty
          ? _rentLines
          : [
              if (id != null)
                for (final l in ref.read(lotsOfBuildingProvider(id)))
                  RentLine(label: l.name, surface: l.surface),
            ],
    );
    if (lines == null || !mounted) return;
    _rentLines = lines;
    if (lines.isNotEmpty) {
      _c['monthlyRentCents']!.text = Money.toInput(
        lines.fold<int>(0, (s, l) => s + l.rentCents),
      );
    }
    _recompute();
  }

  Widget _form() => PageContent(
    top: AppSpace.s,
    children: [
      AppTextField(
        controller: _name,
        label: 'Nom du scénario',
        onChanged: (_) => setState(() => _dirty = true),
      ),
      for (final (title, fields) in _sections) ...[
        SectionTitle(
          title,
          trailing: title != _landSaleTitle
              ? null
              : TextButton(
                  onPressed: () =>
                      setState(() => _landSaleOpen = !_landSaleOpen),
                  child: Text(_landSaleOpen ? 'Replier' : 'Déplier'),
                ),
        ),
        if (title.startsWith('Fiscalité'))
          AppDropdown<TaxRegime>(
            label: 'Régime fiscal',
            value: _regime,
            items: {for (final r in TaxRegime.values) r: r.label},
            onChanged: (v) {
              _regime = v ?? _regime;
              _recompute();
            },
          ),
        if (title == 'Revente' && _regime == TaxRegime.sciIs)
          AppDropdown<bool>(
            label: 'Moment de la revente',
            value: _atFirstTax,
            items: const {
              true: 'La première année d’impôt',
              false: 'Après une durée choisie',
            },
            onChanged: (v) {
              _atFirstTax = v ?? _atFirstTax;
              _recompute();
            },
          ),
        if (title != _landSaleTitle || _landSaleOpen)
          ..._fieldRows(fields.where(_shown).toList()),
        if (title == _landSaleTitle) _landSaleHint(),
        if (title == 'Achat' && _sim!.buildingId != null)
          _worksSource(_sim!.buildingId!),
        if (title == 'Achat') _costDetail(),
        if (title == 'Chantier') ..._construction(),
        if (title == 'Financement') _loanDetail(),
        if (title == 'Loyers') _rentDetail(),
      ],
    ],
  );

  RentabilityResult get _result => RentabilityResult(_inputs);

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: AppLoading());
    }
    if (_sim == null) {
      return const PageScaffold(
        title: 'Simulation',
        breadcrumbs: [('Prospection', '/prospection')],
        body: EmptyState(
          icon: AppIcons.notFound,
          title: 'Simulation introuvable',
        ),
      );
    }
    final result = _result;
    final opp = _sim!.opportunityId == null
        ? null
        : ref.watch(opportunityProvider(_sim!.opportunityId!));
    final actions = [
      IconButton(
        tooltip: 'Dupliquer',
        icon: const Icon(AppIcons.copy),
        onPressed: _duplicate,
      ),
      IconButton(
        tooltip: 'Supprimer',
        icon: const Icon(AppIcons.delete),
        onPressed: _delete,
      ),
      FilledButton(
        onPressed: _dirty ? _save : null,
        child: const Text('Enregistrer'),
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
    if (context.hasColumns) {
      return PageScaffold(
        title: _name.text.isEmpty ? 'Simulation' : _name.text,
        breadcrumbs: crumbs,
        actions: actions,
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: _formWidth, child: _form()),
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
        tabs: const ['Hypothèses', 'Résultats'],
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

/// Montant retiré d'une addition. `0 - x`, car `-x` donne « -0,00 € » sur le
/// web quand il est nul.
String _minus(int cents) => Money.format(0 - cents);

/// Résultats d'une simulation : chiffres clés et projection annuelle.
class SimulationResultView extends StatelessWidget {
  const SimulationResultView({super.key, required this.result});
  final RentabilityResult result;

  /// Ce que compte, ou non, le reste après la vente.
  static String _resaleNote(RentabilityInputs i) {
    final left = [
      if (i.regime != TaxRegime.sciIs) 'impôt sur la plus-value',
      if (i.resaleFeesPct <= 0) 'frais de vente',
      if (i.prepaymentPenaltyPct <= 0) 'indemnités de remboursement anticipé',
    ];
    return [
      if (i.regime == TaxRegime.sciIs)
        'La plus-value est calculée sur la valeur du bien après '
            'amortissements'
            '${i.resaleFeesPct > 0 || i.prepaymentPenaltyPct > 0 ? ', frais de la vente déduits' : ''}.',
      if (left.isNotEmpty) 'Non compté : ${left.join(', ')}.',
    ].join(' ');
  }

  /// À part des résultats : ce que la vente du terrain apporterait, selon
  /// qu'elle rembourse le prêt ou non.
  static Widget _landSale(
    BuildContext context,
    RentabilityResult r,
    LandSale sale,
  ) {
    final i = r.inputs;
    Widget choice(String title, List<Metric> metrics) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: context.text.titleSmall),
        const SizedBox(height: AppSpace.s),
        MetricsLine(metrics),
      ],
    );
    final cashflow = Money.format(r.monthlyCashflowAfterTax);
    final payment = Money.format(i.loan.monthlyTotalCents);
    return AppSection(
      title: i.hasConstruction
          ? 'Et si le terrain se vend à la fin du chantier'
          : 'Et si le terrain se vend avant la location',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppHint(
            'Vente de ${Money.format(sale.netCents)}, net après frais, TVA et '
            'impôt. Les autres résultats n’en tiennent pas compte.',
          ),
          const SizedBox(height: AppSpace.s),
          SideBySide(
            minWidth: AppSize.narrowContent,
            left: [
              if (sale.repaidCents > 0)
                choice('Rembourser le prêt', [
                  Metric(
                    'Nouveau capital',
                    Money.format(sale.loan.principalCents),
                    caption:
                        '${Money.format(i.repaidCapitalCents)} − '
                        '${Money.format(sale.repaidCents)}',
                  ),
                  Metric(
                    'Nouvelle mensualité',
                    Money.format(sale.loan.monthlyTotalCents),
                    caption: sale.hasLoanLeft
                        ? 'Au lieu de $payment, même durée'
                        : 'Prêt entièrement remboursé',
                  ),
                  Metric(
                    'Nouveau cash-flow',
                    Money.format(sale.monthlyCashflowCents),
                    tone: sale.monthlyCashflowCents < 0
                        ? AppTone.bad
                        : AppTone.neutral,
                    caption: 'Au lieu de $cashflow',
                  ),
                  if (sale.leftoverCents > 0)
                    Metric(
                      'Argent restant',
                      Money.format(sale.leftoverCents),
                      caption: 'Une fois le prêt remboursé',
                    ),
                ]),
            ],
            right: [
              choice('Récupérer l’argent', [
                Metric(
                  'Montant récupéré',
                  Money.format(sale.netCents),
                  caption: 'Prêt et mensualité inchangés',
                ),
                Metric(
                  'Cash-flow mensuel',
                  cashflow,
                  tone: r.monthlyCashflowAfterTax < 0
                      ? AppTone.bad
                      : AppTone.neutral,
                  caption: 'Inchangé',
                ),
              ]),
            ],
          ),
          if (sale.repaidCents > 0)
            AppHint(
              '${sale.hasLoanLeft ? 'Assurance du prêt inchangée. ' : ''}'
              'Indemnités de remboursement anticipé non comptées. La banque '
              'peut exiger le remboursement si le terrain garantit le prêt : '
              'à voir avec elle.',
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = result;
    final i = r.inputs;
    final max = maxPrice(i);
    final beforeTax = r.breakEvenPriceCents;
    AppTone alert(int v) => v < 0 ? AppTone.bad : AppTone.neutral;

    return PageContent(
      top: AppSpace.l,
      spacing: context.sectionGap,
      children: [
        MetricsLine([
          Metric(
            'Cash-flow mensuel',
            Money.format(r.monthlyCashflowAfterTax),
            tone: alert(r.monthlyCashflowAfterTax),
            caption:
                'Après impôt · avant : ${Money.format(r.monthlyCashflowBeforeTax)}',
          ),
          Metric(
            'Rendement brut',
            Pct.ratio(r.grossYield),
            caption:
                'Net ${Pct.ratio(r.netYield)} · net-net ${Pct.ratio(r.netNetYield)}',
          ),
          Metric(
            'TRI sur l\'apport',
            Pct.ratio(r.irr),
            caption: r.irr == null && i.downPaymentCents == 0
                ? 'Sans apport : non calculable'
                : 'Revente fin de l’année ${r.saleYear}'
                      '${i.hasConstruction ? ' de location' : ''} incluse',
          ),
          Metric(
            'Enrichissement',
            moneyShort(r.netGainCents),
            tone: alert(r.netGainCents),
            caption: 'Revente à ${moneyShort(r.resaleCents)}',
          ),
          Metric(
            'Coût total',
            moneyShort(i.totalCostCents),
            caption:
                'Apport ${moneyShort(i.downPaymentCents)} · emprunt '
                '${moneyShort(i.loanCents)}',
          ),
          if (i.hasConstruction)
            Metric(
              'À payer pendant le chantier',
              Money.format(i.constructionPaymentsCents),
              caption: i.loanDeferral == LoanDeferral.total
                  ? 'Assurance du prêt, ${i.constructionMonths} mois'
                  : 'Assurance ${moneyShort(i.constructionInsuranceCents)} · '
                        'intérêts ${moneyShort(i.constructionInterestCents)}',
            ),
          Metric(
            'Mensualité',
            Money.format(i.loan.monthlyTotalCents),
            caption:
                '${i.loanYears} ans · coût du crédit ${moneyShort(i.creditCostCents)}',
          ),
          if (i.regime == TaxRegime.sciIs)
            Metric(
              'Premier impôt',
              r.firstTaxYear == null ? 'Aucun' : 'Année ${r.firstTaxYear}',
              caption: r.firstTaxYear == null
                  ? 'Jusqu’à la revente · ${i.regime.label}'
                  : '${Money.format(r.years[r.firstTaxYear! - 1].tax)} · '
                        '${i.regime.label}',
            )
          else
            Metric(
              'Impôt année 1',
              Money.format(r.firstYear.tax),
              caption: i.regime.label,
            ),
          Metric(
            'Prix maximum',
            max.cents == null ? '—' : moneyShort(max.cents!),
            caption: max.byLoan
                ? 'Bloqué par le prêt maximum de '
                      '${moneyShort(i.maxLoanCents!)}'
                : beforeTax == null
                ? 'Pour un cash-flow à l’équilibre'
                : '${i.maxLoanCents == null ? 'Cash-flow' : 'Bloqué par le cash-flow'} '
                      'à l’équilibre · avant impôt : '
                      '${moneyShort(beforeTax)}',
          ),
        ]),
        AppSection(
          title:
              'Revente à la fin de l’année ${r.saleYear}'
              '${i.hasConstruction ? ' de location' : ''}',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (i.hasConstruction)
                AppHint(
                  'Soit ${durationText(r.monthsToSale)} après l’achat, chantier '
                  'compris.',
                ),
              if (r.neverTaxed)
                AppHint(
                  'Aucun impôt à payer avant longtemps : la revente est '
                  'simulée après la durée choisie (${r.saleYear} ans).',
                )
              else if (i.sellsAtFirstTax)
                const AppHint(
                  'Première année où la SCI paie de l’impôt sur ses loyers.',
                ),
              AppSum(
                rows: [
                  (
                    i.resalePriceCents == null
                        ? 'Prix de revente estimé (achat '
                              '${Pct.toInput(i.appreciationPct)} %/an)'
                        : 'Prix de revente',
                    Money.format(r.resaleCents),
                  ),
                  if (i.resaleFeesPct > 0)
                    (
                      'Frais de vente (${Pct.toInput(i.resaleFeesPct)} %)',
                      _minus(r.resaleFeesCents),
                    ),
                  (
                    'Capital restant dû à la banque',
                    _minus(r.years.last.remainingLoan),
                  ),
                  if (i.prepaymentPenaltyPct > 0)
                    (
                      'Indemnités de remboursement anticipé '
                          '(${Pct.toInput(i.prepaymentPenaltyPct)} %)',
                      _minus(r.prepaymentPenaltyCents),
                    ),
                  if (i.regime == TaxRegime.sciIs)
                    ('Impôt sur la plus-value (IS)', _minus(r.resaleTaxCents)),
                ],
                total: ('Reste après la vente', Money.format(r.saleNetCents)),
              ),
              AppSum(
                rows: [
                  (
                    'Cash-flows cumulés',
                    Money.format(
                      r.cumulatedCashflowCents + i.constructionPaymentsCents,
                    ),
                  ),
                  if (i.hasConstruction)
                    (
                      'Payé pendant le chantier',
                      _minus(i.constructionPaymentsCents),
                    ),
                  ('Apport', _minus(i.downPaymentCents)),
                ],
                total: ('Enrichissement', Money.format(r.netGainCents)),
              ),
              AppHint(_resaleNote(i)),
            ],
          ),
        ),
        if (i.regime == TaxRegime.sciIs)
          if (FiscalRules.find(FiscalRules.dividendTax, DateTime.now())
              case final rule?)
            AppSection(
              title: 'Si vous sortez tout l’argent de la société',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppSum(
                    rows: [
                      ('Enrichissement', Money.format(r.netGainCents)),
                      (
                        'Impôt sur les dividendes '
                            '(${Pct.toInput(rule.value / 100)} %)',
                        _minus(r.dividendTaxCents(rule.value)),
                      ),
                    ],
                    total: (
                      'Reste en poche',
                      Money.format(
                        r.netGainCents - r.dividendTaxCents(rule.value),
                      ),
                    ),
                  ),
                  const AppHint(
                    'En plus de votre apport, repris sans impôt (compte courant '
                    'd’associé). Estimation au taux actuel, à valider avec un '
                    'comptable.',
                  ),
                ],
              ),
            ),
        if (LandSale.of(i) case final sale?) _landSale(context, r, sale),
        AppSection(
          title: 'Projection annuelle',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppDataTable(
                columns: const [
                  'Année',
                  'Loyers',
                  'Charges',
                  'Crédit',
                  'Intérêts',
                  'Amortiss.',
                  'Impôt',
                  'Cash-flow',
                  'Capital dû',
                ],
                rows: [
                  if (i.hasConstruction)
                    [
                      const AppCell('Chantier'),
                      const AppCell('—'),
                      const AppCell('—'),
                      AppCell(moneyShort(i.constructionPaymentsCents)),
                      // Payés seulement : ceux d'un différé total sont dans
                      // le capital dû.
                      AppCell(
                        moneyShort(
                          i.constructionInterestCents -
                              i.capitalizedInterestCents,
                        ),
                      ),
                      const AppCell('—'),
                      const AppCell('—'),
                      AppCell(
                        moneyShort(0 - i.constructionPaymentsCents),
                        tone: alert(-i.constructionPaymentsCents),
                      ),
                      AppCell(moneyShort(i.repaidCapitalCents)),
                    ],
                  for (final y in r.years)
                    [
                      AppCell('${y.year}'),
                      AppCell(moneyShort(y.rents)),
                      AppCell(moneyShort(y.charges)),
                      AppCell(moneyShort(y.loanPayments)),
                      AppCell(moneyShort(y.interest)),
                      AppCell(moneyShort(y.amortization)),
                      AppCell(moneyShort(y.tax)),
                      AppCell(
                        moneyShort(y.cashflowAfterTax),
                        tone: alert(y.cashflowAfterTax),
                      ),
                      AppCell(moneyShort(y.remainingLoan)),
                    ],
                ],
              ),
              const SizedBox(height: AppSpace.m),
              if (i.hasConstruction)
                AppHint(
                  'Chantier de ${i.constructionMonths} mois, avant l’année 1. '
                  'Ses frais fixes '
                  '(${moneyShort(i.constructionFeesCents)}) sont dans le coût '
                  'total'
                  '${i.loanDeferral == LoanDeferral.total ? ', ses intérêts '
                            'dans le capital dû' : ''}.',
                ),
              const AppHint(
                'Estimation simplifiée : déficits reportés d’une année sur '
                'l’autre en SCI à l’IS seulement, '
                'prélèvements sociaux 17,2 % en location nue et 18,6 % en '
                'meublé, IS 15 % jusqu\'à 42 500 € puis '
                '25 %, amortissements bâti 30 ans, travaux 15 ans, mobilier '
                '7 ans.',
              ),
            ],
          ),
        ),
      ],
    );
  }
}
