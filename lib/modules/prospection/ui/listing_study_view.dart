import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/platform/file_io.dart';
import '../../../core/ui/ui.dart';
import '../listing_providers.dart';
import '../listing_service.dart';
import '../logic/listing_import.dart';
import '../logic/listing_text.dart';
import '../logic/study.dart';
import '../models/listing.dart';
import '../models/public_rents.dart';
import '../models/study_settings.dart';
import 'study_settings_page.dart';

AppTone verdictTone(Verdict v) => switch (v) {
  Verdict.visiter => AppTone.ok,
  Verdict.creuser => AppTone.warn,
  Verdict.ecartee => AppTone.bad,
  _ => AppTone.neutral,
};

String _money(double cents) => moneyShort(cents.round());

/// Prix rond, comme on le négocie (à la centaine d'euros).
String roundPrice(double cents) =>
    cents <= 0 ? 'Aucun' : moneyShort((cents / 10000).round() * 10000);

/// « négociation de 37 % nécessaire », « le prix convient ».
String negotiationText(ListingAnalysis a) {
  final n = a.negotiation;
  if (n == null) return 'prix affiché inconnu';
  final price = moneyShort(a.listing.priceCents!);
  return n <= 0
      ? 'affiché $price : le prix convient'
      : n >= 1
      ? 'affiché $price : aucun prix ne convient'
      : 'affiché $price : négociation de ${Pct.ratio(n, digits: 0)} nécessaire';
}

/// Enregistre l'étude avec ses hypothèses : les réglages ne la changent plus.
Future<void> freezeStudy(BuildContext context, WidgetRef ref, Listing l) async {
  final now = DateTime.now();
  final current = ref.read(studyContextProvider);
  final a = ListingAnalysis(l, current, ref.read(zoneProvider));
  final frozen = current.freeze(l, a.cityCode, now, market: a.market);
  await ref
      .read(listingStoreProvider)
      .change(
        l.id,
        (l) => {
          'study': l.study.withValues({'frozen': frozen}).toJson(),
        },
      );
  if (context.mounted) {
    showMessage(context, 'Étude figée avec ses hypothèses');
  }
}

/// Étude rapide : prix à ne pas dépasser, score, scénarios côte à côte.
class ListingStudyView extends ConsumerStatefulWidget {
  const ListingStudyView(this.listing, {super.key});
  final Listing listing;

  @override
  ConsumerState<ListingStudyView> createState() => _ListingStudyViewState();
}

class _ListingStudyViewState extends ConsumerState<ListingStudyView> {
  /// Rendement comparé, null : l'objectif des réglages.
  double? _yield;

  Future<void> _change(Map<String, Object?> values) => ref
      .read(listingStoreProvider)
      .change(
        widget.listing.id,
        (l) => {'study': l.study.withValues(values).toJson()},
      );

  Future<void> _editUnits(StudyScenario s) async {
    final units = await showDialog<List<StudyUnit>>(
      context: context,
      builder: (_) => _UnitsDialog(
        scenario: s,
        typed: widget.listing.study.units[s.kind.code],
      ),
    );
    if (units == null) return;
    await _change({
      'units': {
        for (final e in widget.listing.study.units.entries)
          if (e.key != s.kind.code)
            e.key: [for (final u in e.value) u.toJson()],
        if (units.isNotEmpty) s.kind.code: [for (final u in units) u.toJson()],
      },
    });
  }

  Future<void> _editCosts(ListingAnalysis a) async {
    final changed = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => _CostsDialog(a),
    );
    if (changed != null) await _change(changed);
  }

  @override
  Widget build(BuildContext context) {
    final a = ref.watch(analysesProvider)[widget.listing.id];
    if (a == null) return const SizedBox.shrink();
    final l = a.listing;
    final best = a.best;
    final s = a.settings;
    final target = s[StudyParam.targetYield];
    return AppSection(
      title: 'Étude rapide',
      action: TextButton(
        onPressed: () => _editCosts(a),
        child: const Text('Loyer et travaux'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpace.m,
        children: [
          if (a.context.frozenAt case final at?)
            AppNotice(
              'Étude figée le ${Dates.day(at)} : elle garde les hypothèses de '
              'ce jour.',
              action: TextButton(
                onPressed: () => _change({'frozen': null}),
                child: const Text('Recalculer'),
              ),
            ),
          if (best == null)
            AppNotice(
              (l.livingArea ?? 0) <= 0
                  ? 'Il manque la surface habitable pour étudier ce bien.'
                  : 'Aucun loyer connu pour cette commune : saisissez-en un '
                        'avec « Loyer et travaux ».',
              tone: AppTone.warn,
            )
          else ...[
            Text(
              '${a.maxPriceCents! <= 0 ? 'Aucun prix' : 'Prix max ${roundPrice(a.maxPriceCents!)}'} '
              'pour votre objectif, ${negotiationText(a)}.',
              style: context.text.titleMedium,
            ),
            if (a.reliesOnPotential)
              const AppNotice(
                'Repose sur le potentiel : tel quel, le bien n’atteint pas '
                'l’objectif.',
                tone: AppTone.warn,
              ),
          ],
          MetricsLine([
            Metric(
              'Score',
              a.score == null ? 'Inconnu' : '${a.score!.round()} / 100',
              caption:
                  'données connues : ${Pct.ratio(a.completeness, digits: 0)}',
              onTap: () => showScore(context, a),
            ),
            if (best != null) ...[
              Metric(
                'Rendement brut',
                a.hasPrice ? Pct.ratio(best.quick.grossYield) : 'Inconnu',
                caption: 'scénario ${best.kind.code}',
              ),
              Metric(
                'Cash-flow avant impôt',
                a.hasPrice
                    ? _money(best.quick.monthlyCashflowCents)
                    : 'Inconnu',
                caption: 'par mois',
                tone: a.hasPrice && best.quick.monthlyCashflowCents < 0
                    ? AppTone.bad
                    : AppTone.neutral,
              ),
            ],
          ]),
          StatusText(
            'Avis : ${a.opinion.verdict.label.toLowerCase()}',
            tone: verdictTone(a.opinion.verdict),
            detail: a.opinion.reasons.isEmpty
                ? null
                : a.opinion.reasons.join(', '),
            stacked: !context.isWide,
          ),
          if (a.scenarios.isNotEmpty) ...[
            _Scenarios(a, yieldPct: _yield, onEdit: _editUnits),
            Wrap(
              spacing: AppSpace.s,
              runSpacing: AppSpace.s,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Rendement visé', style: context.text.bodySmall),
                for (final y in {7.0, 8.0, 10.0, target}.toList()..sort())
                  ChoiceChip(
                    label: Text('${Pct.toInput(y)} %'),
                    selected: (_yield ?? target) == y,
                    onSelected: (_) =>
                        setState(() => _yield = y == target ? null : y),
                  ),
              ],
            ),
          ],
          _Assumptions(a, onChange: _change),
        ],
      ),
    );
  }
}

class _Scenarios extends StatelessWidget {
  const _Scenarios(this.a, {required this.yieldPct, required this.onEdit});
  final ListingAnalysis a;
  final double? yieldPct;
  final ValueChanged<StudyScenario> onEdit;

  @override
  Widget build(BuildContext context) {
    final all = a.scenarios, priced = a.hasPrice;
    List<AppCell> row(
      String label,
      String Function(StudyScenario s) text, {
      double Function(StudyScenario s)? higherIsBetter,
      bool Function(StudyScenario s)? bad,
    }) {
      final top = higherIsBetter == null || all.length < 2
          ? null
          : all.map(higherIsBetter).reduce((x, y) => x > y ? x : y);
      return [
        AppCell(label),
        for (final s in all)
          AppCell(
            text(s),
            strong: top != null && higherIsBetter!(s) == top,
            tone: bad != null && bad(s) ? AppTone.bad : AppTone.neutral,
          ),
      ];
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppDataTable(
          columns: [
            'Scénario',
            for (final s in all) '${s.kind.code}. ${s.kind.label}',
          ],
          onColumnTap: (i) => onEdit(all[i - 1]),
          rows: [
            row('Surface', (s) => areaText(s.area)),
            row('Logements', (s) => '${s.units.length}'),
            row('Loyers par mois', (s) => _money(s.rentCents)),
            row('Travaux', (s) => _money(s.worksCents)),
            if (priced) ...[
              row('Coût du projet', (s) => _money(s.quick.projectCostCents)),
              row(
                'Rendement brut',
                (s) => Pct.ratio(s.quick.grossYield, digits: 2),
                higherIsBetter: (s) => s.quick.grossYield,
              ),
              row(
                'Cash-flow par mois',
                (s) => _money(s.quick.monthlyCashflowCents),
                higherIsBetter: (s) => s.quick.monthlyCashflowCents,
                bad: (s) => s.quick.monthlyCashflowCents < 0,
              ),
            ],
            row(
              'Prix max',
              (s) => roundPrice(a.maxPriceOf(s, yieldPct: yieldPct)),
              higherIsBetter: (s) => a.maxPriceOf(s, yieldPct: yieldPct),
            ),
          ],
        ),
        const SizedBox(height: AppSpace.s),
        AppHint(
          'Touchez un scénario pour changer ses logements. Prix max : le plus '
          'petit entre un rendement de '
          '${Pct.toInput(yieldPct ?? a.settings[StudyParam.targetYield])} % et '
          '${_money(a.settings[StudyParam.targetCashflow])} de cash-flow par '
          'mois. Tout est avant impôt.',
        ),
        for (final s in all)
          if (s.smallUnits)
            AppIssue(
              'Scénario ${s.kind.code} : un logement fait moins de '
              '${Pct.toInput(a.settings[StudyParam.minUnitArea])} m².',
            ),
      ],
    );
  }
}

/// D'où viennent les chiffres, et ce qui n'est qu'une supposition.
class _Assumptions extends StatelessWidget {
  const _Assumptions(this.a, {required this.onChange});
  final ListingAnalysis a;
  final ValueChanged<Map<String, Object?>> onChange;

  @override
  Widget build(BuildContext context) {
    final l = a.listing, s = a.settings;
    final best = a.best;
    final market = l.livingArea == null
        ? null
        : a.rentFor(l.livingArea!, whole: true);
    final sources = best == null
        ? const <String>{}
        : {
            for (final u in best.units)
              if (l.study.units[best.kind.code]?.any(
                    (t) => t.area == u.area && t.rentCents != null,
                  ) !=
                  true)
                if (a.rentFor(u.area, whole: best.units.length == 1)
                    case final q?)
                  '${Money.format(q.centsPerSqm)} par m², ${q.source}',
          };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final t in sources) InfoRow('Loyer retenu', t),
        if (sources.any((t) => t.contains('ANIL')))
          const AppHint(PublicRents.credit),
        if (l.currentRentCents != null) ...[
          InfoRow(
            'Loyer actuel',
            '${moneyShort(l.currentRentCents!)} par mois',
          ),
          if (market != null)
            InfoRow(
              'Loyer de marché, tel quel',
              '${_money(market.centsPerSqm * l.livingArea!)} par mois',
            ),
          const AppHint('Un bail en cours ne s’augmente pas librement.'),
        ],
        if (a.usefulPricePerSqm != null && l.pricePerSqmCents != null) ...[
          InfoRow(
            'Prix au m²',
            [
              '${moneyShort(l.pricePerSqmCents!)} affiché',
              if (a.extraArea > 0)
                '${_money(a.usefulPricePerSqm!)} avec les espaces',
            ].join(', '),
          ),
          if (a.finishedPricePerSqm != null)
            InfoRow(
              'Coût fini au m²',
              '${_money(a.finishedPricePerSqm!)}, travaux compris',
            ),
        ],
        if (a.renovation.assumed)
          AppIssue(
            'État inconnu : travaux comptés à '
            '${moneyShort(a.renovation.cents)} par m², une hypothèse.',
          ),
        if (l.condition == ListingCondition.grosTravaux)
          const AppIssue(
            'Gros travaux : montant probablement sous-estimé, à chiffrer sur '
            'place.',
          ),
        if (a.extraArea > 0 && a.scenarios.length > 1)
          AppHint(
            'Transformation comptée à '
            '${_money(s[StudyParam.conversion])} par m², sans devis.',
          ),
        if (l.worksClues.any((c) => c.type == 'toiture_a_refaire') &&
            !l.study.extras.any((e) => e.label == _roof))
          AppNotice(
            'Toiture à refaire : pas encore dans les travaux.',
            tone: AppTone.warn,
            action: TextButton(
              onPressed: () => onChange({
                'extras': [
                  for (final e in l.study.extras) e.toJson(),
                  StudyExtra(
                    label: _roof,
                    cents:
                        ((l.livingArea ?? 0) /
                                (l.levels ?? 1) *
                                s[StudyParam.roof])
                            .round(),
                  ).toJson(),
                ],
              }),
              child: const Text('Ajouter une estimation'),
            ),
          ),
        for (final e in l.study.extras) InfoRow(e.label, moneyShort(e.cents)),
        if (l.propertyTaxCents == null)
          AppIssue(
            'Taxe foncière à demander : '
            '${_money(s[StudyParam.propertyTax])} par mois comptés.',
          ),
        AppCheck(
          title: 'Compter la comptabilité et la banque de la société',
          subtitle:
              '${_money(s[StudyParam.accounting])} par mois, à décocher si '
              'elle a déjà d’autres biens',
          value: a.accountingIncluded,
          onChanged: (v) => onChange({'withAccounting': v}),
        ),
        Wrap(
          spacing: AppSpace.s,
          children: [
            TextButton(
              onPressed: () => context.go(studySettingsPath),
              child: const Text('Voir les hypothèses'),
            ),
            if (webLink(s.priceGridUrl) != null)
              TextButton(
                onPressed: () => FileIO.openUrl(s.priceGridUrl),
                child: const Text('Ma grille de prix'),
              ),
          ],
        ),
      ],
    );
  }

  static const _roof = 'Toiture';
}

/// Détail du score, critère par critère.
Future<void> showScore(
  BuildContext context,
  ListingAnalysis a,
) => showDialog<void>(
  context: context,
  builder: (dialog) => AlertDialog(
    title: Text(
      a.score == null ? 'Score inconnu' : 'Score : ${a.score!.round()} / 100',
    ),
    content: SizedBox(
      width: AppSize.reading,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, p) in a.parts.indexed)
              AppListRow(
                first: i == 0,
                title: p.label,
                subtitle: p.explanation,
                trailing: Text(
                  p.share == null
                      ? 'inconnu'
                      : '${(p.share! * p.weight).round()} / ${p.weight.round()}',
                  style: context.text.titleSmall,
                ),
              ),
            if (a.completeness < 1)
              const AppHint(
                'Un critère inconnu ne compte pas : les autres sont '
                'ramenés sur 100.',
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(dialog),
        child: const Text('Fermer'),
      ),
    ],
  ),
);

/// Surfaces et loyers des logements d'un scénario. Renvoie une liste vide pour
/// revenir au calcul automatique.
class _UnitsDialog extends StatefulWidget {
  const _UnitsDialog({required this.scenario, required this.typed});
  final StudyScenario scenario;
  final List<StudyUnit>? typed;

  @override
  State<_UnitsDialog> createState() => _UnitsDialogState();
}

class _UnitsDialogState extends State<_UnitsDialog> {
  late final _rows = [
    for (final (i, u) in widget.scenario.units.indexed)
      (
        area: TextEditingController(
          text: Pct.toInput((u.area * 10).round() / 10),
        ),
        rent: TextEditingController(
          text: switch (widget.typed) {
            final t? when i < t.length && t[i].rentCents != null =>
              Money.toInput(t[i].rentCents!),
            _ => '',
          },
        ),
      ),
  ];
  String? _error;

  @override
  void dispose() {
    for (final r in _rows) {
      r.area.dispose();
      r.rent.dispose();
    }
    super.dispose();
  }

  void _save() {
    final units = <StudyUnit>[];
    for (final r in _rows) {
      final area = Pct.parse(r.area.text);
      if (area == null || area <= 0) {
        setState(() => _error = 'Indiquez la surface de chaque logement.');
        return;
      }
      units.add(StudyUnit(area: area, rentCents: Money.parse(r.rent.text)));
    }
    Navigator.pop(context, units);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('${widget.scenario.kind.code}. ${widget.scenario.kind.label}'),
    content: SizedBox(
      width: AppSize.reading,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, r) in _rows.indexed)
              FieldRow(
                children: [
                  AppTextField(
                    controller: r.area,
                    label: 'Logement ${i + 1}',
                    suffixText: 'm²',
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                  MoneyField(controller: r.rent, label: 'Loyer par mois'),
                ],
              ),
            const AppHint('Loyer vide : calculé avec le loyer au m².'),
            if (_error != null) AppIssue(_error!, blocking: true),
            Wrap(
              spacing: AppSpace.s,
              children: [
                TextButton.icon(
                  onPressed: () => setState(
                    () => _rows.add((
                      area: TextEditingController(),
                      rent: TextEditingController(),
                    )),
                  ),
                  icon: const Icon(AppIcons.add),
                  label: const Text('Ajouter un logement'),
                ),
                if (_rows.length > 1)
                  TextButton(
                    onPressed: () => setState(() {
                      final r = _rows.removeLast();
                      r.area.dispose();
                      r.rent.dispose();
                    }),
                    child: const Text('Retirer le dernier'),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
    actions: [
      if (widget.typed != null)
        TextButton(
          onPressed: () => Navigator.pop(context, const <StudyUnit>[]),
          child: const Text('Automatique'),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(onPressed: _save, child: const Text('Enregistrer')),
    ],
  );
}

/// Loyer au m², prix de rénovation et postes ajoutés, pour ce bien seulement.
class _CostsDialog extends StatefulWidget {
  const _CostsDialog(this.analysis);
  final ListingAnalysis analysis;

  @override
  State<_CostsDialog> createState() => _CostsDialogState();
}

class _CostsDialogState extends State<_CostsDialog> {
  late final _study = widget.analysis.listing.study;
  late final _rent = _money(_study.rentCentsPerSqm);
  late final _works = _money(_study.renovationCentsPerSqm);
  late final _extras = [
    for (final e in _study.extras)
      (label: TextEditingController(text: e.label), cost: _money(e.cents)),
  ];

  static TextEditingController _money(int? cents) =>
      TextEditingController(text: cents == null ? '' : Money.toInput(cents));

  @override
  void dispose() {
    _rent.dispose();
    _works.dispose();
    for (final e in _extras) {
      e.label.dispose();
      e.cost.dispose();
    }
    super.dispose();
  }

  void _save() => Navigator.pop(context, <String, Object?>{
    'rentCentsPerSqm': Money.parse(_rent.text),
    'renovationCentsPerSqm': Money.parse(_works.text),
    'extras': [
      for (final e in _extras)
        if (Money.parse(e.cost.text) case final c? when c > 0)
          StudyExtra(
            label: e.label.text.trim().isEmpty
                ? 'Autres travaux'
                : e.label.text.trim(),
            cents: c,
          ).toJson(),
    ],
  });

  @override
  Widget build(BuildContext context) {
    final a = widget.analysis;
    final byDefault = switch (a.listing.condition) {
      ListingCondition.inconnu => 'état inconnu',
      final c => c.label.toLowerCase(),
    };
    return AlertDialog(
      title: const Text('Loyer et travaux de ce bien'),
      content: SizedBox(
        width: AppSize.reading,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FieldRow(
                children: [
                  AppTextField(
                    controller: _rent,
                    label: 'Loyer au m², hors charges',
                    suffixText: '€',
                    helper: 'Vide : loyers relevés, puis carte de l’ANIL.',
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                  AppTextField(
                    controller: _works,
                    label: 'Rénovation au m²',
                    suffixText: '€',
                    helper: 'Vide : selon l’état ($byDefault).',
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                ],
              ),
              for (final e in _extras)
                FieldRow(
                  children: [
                    AppTextField(controller: e.label, label: 'Autre poste'),
                    MoneyField(controller: e.cost, label: 'Montant'),
                  ],
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => setState(
                    () => _extras.add((
                      label: TextEditingController(),
                      cost: TextEditingController(),
                    )),
                  ),
                  icon: const Icon(AppIcons.add),
                  label: const Text('Ajouter un poste'),
                ),
              ),
              AppHint(
                'Des imprévus de '
                '${Pct.toInput(a.settings[StudyParam.contingency])} % '
                's’ajoutent à l’ensemble.',
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        FilledButton(onPressed: _save, child: const Text('Enregistrer')),
      ],
    );
  }
}
