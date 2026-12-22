import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../annual_analysis.dart';
import '../charges_providers.dart';
import '../models/charge.dart';

/// Bilan annuel réel (loyers, charges, emprunt, impôts, cash-flow) d'un
/// immeuble ou d'un lot, avec choix de l'année.
class AnnualAnalysisCard extends ConsumerStatefulWidget {
  const AnnualAnalysisCard.building({super.key, required String buildingId})
    : id = buildingId,
      isLot = false,
      addChargeUrl = null;

  const AnnualAnalysisCard.lot({
    super.key,
    required String lotId,
    this.addChargeUrl,
  }) : id = lotId,
       isLot = true;

  final String id;
  final bool isLot;

  /// Lien « Ajouter une dépense » (facultatif).
  final String? addChargeUrl;

  @override
  ConsumerState<AnnualAnalysisCard> createState() => _AnnualAnalysisCardState();
}

class _AnnualAnalysisCardState extends ConsumerState<AnnualAnalysisCard> {
  final int _thisYear = DateTime.now().year;
  late int _year = _thisYear;

  @override
  Widget build(BuildContext context) {
    final key = (id: widget.id, year: _year);
    final a = widget.isLot
        ? ref.watch(lotAnalysisProvider(key))
        : ref.watch(buildingAnalysisProvider(key));
    if (a == null) return const SizedBox.shrink();
    return AppSection(
      title: 'Bilan annuel réel',
      action: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Année précédente',
            onPressed: () => setState(() => _year--),
            icon: const Icon(AppIcons.previous),
          ),
          Text('$_year', style: context.text.titleSmall),
          IconButton(
            tooltip: 'Année suivante',
            onPressed: _year >= _thisYear
                ? null
                : () => setState(() => _year++),
            icon: const Icon(AppIcons.next),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Kpis(a: a),
          const SizedBox(height: AppSpace.m),
          if (a.isEmpty)
            AppHint(
              'Rien pour $_year : ajoutez les dépenses payées (copropriété, '
              'taxe foncière, assurance, impôts…) et enregistrez les loyers '
              'reçus pour obtenir le cash-flow réel.',
            )
          else
            _Statement(a: a),
          const SizedBox(height: AppSpace.s),
          AppHint(
            [
              'Loyers : paiements enregistrés pour les mois de $_year. '
                  'Charges : dépenses payées en $_year. '
                  'Hors travaux (comptés dans le coût de revient) '
                  'et meubles immobilisés.',
              if (_year == _thisYear)
                'Année en cours : chiffres au ${Dates.day(DateTime.now())}.',
              if (widget.isLot)
                "Charges communes et emprunts de l'immeuble : quote-part "
                    'du lot.',
            ].join(' '),
          ),
          if (widget.addChargeUrl != null) ...[
            const SizedBox(height: AppSpace.s),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () => context.go(widget.addChargeUrl!),
                icon: const Icon(AppIcons.add),
                label: const Text('Ajouter une dépense'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Kpis extends StatelessWidget {
  const _Kpis({required this.a});
  final AnnualAnalysis a;

  @override
  Widget build(BuildContext context) {
    final cf = a.cashflowCents;
    return MetricsLine([
      Metric(
        'Cash-flow',
        a.isEmpty ? '—' : moneyShort(cf),
        tone: cf < 0 ? AppTone.bad : AppTone.neutral,
        caption: a.isEmpty
            ? 'Après charges, emprunt et impôts'
            : '${moneyShort((cf / 12).round())}/mois, après impôts',
      ),
      Metric(
        'Rendement net',
        Pct.ratio(a.netYield),
        caption: a.grossYield == null
            ? 'Loyers - charges, sur le coût de revient'
            : 'Brut ${Pct.ratio(a.grossYield)} sur loyers encaissés',
      ),
      Metric(
        'Charges',
        a.chargesCents == 0 ? '—' : moneyShort(a.chargesCents),
        caption: a.rentsCents == 0 || a.chargesCents == 0
            ? 'Impôts compris'
            : '${Pct.ratio(a.chargesCents / a.rentsCents, digits: 0)} '
                  'des loyers, impôts compris',
      ),
    ]);
  }
}

/// Compte de résultat simplifié, ligne par ligne.
class _Statement extends StatelessWidget {
  const _Statement({required this.a});
  final AnnualAnalysis a;

  @override
  Widget build(BuildContext context) {
    final operating = [
      for (final c in ChargeCategory.values)
        if (c != ChargeCategory.impot && (a.charges[c] ?? 0) != 0)
          _Line(c.label, -a.charges[c]!, indent: true),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Line('Loyers encaissés', a.rentsCents),
        if (a.unpaidCents > 0)
          _Hint(
            'Attendu selon les baux : ${Money.format(a.expectedRentsCents)} '
            '(${Money.format(a.unpaidCents)} non encaissés)',
          ),
        if (operating.isNotEmpty) ...[
          const _Header("Charges d'exploitation"),
          ...operating,
        ],
        _Line("Résultat d'exploitation", a.netOperatingCents, total: true),
        if (a.loanCents > 0) ...[
          const _Header('Emprunt'),
          _Line('Intérêts', -a.loanInterestCents, indent: true),
          if (a.loanInsuranceCents > 0)
            _Line('Assurance emprunteur', -a.loanInsuranceCents, indent: true),
          _Line('Capital remboursé', -a.loanPrincipalCents, indent: true),
          _Line(
            'Cash-flow avant impôts',
            a.cashflowBeforeTaxCents,
            total: true,
          ),
        ],
        if (a.taxCents > 0)
          _Line(ChargeCategory.impot.label, -a.taxCents, indent: true),
        _Line('Cash-flow net', a.cashflowCents, total: true, strong: true),
        if (a.loanPrincipalCents > 0)
          _Hint(
            'Dont ${Money.format(a.loanPrincipalCents)} de capital remboursé : '
            "c'est de l'épargne (enrichissement), pas une perte.",
          ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpace.s, bottom: AppSpace.xs / 2),
    child: Text(text, style: context.text.bodySmall),
  );
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: AppSpace.m, bottom: AppSpace.xs),
    child: Text(text, style: context.text.bodySmall),
  );
}

class _Line extends StatelessWidget {
  const _Line(
    this.label,
    this.cents, {
    this.indent = false,
    this.total = false,
    this.strong = false,
  });
  final String label;
  final int cents;
  final bool indent;
  final bool total;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final style = context.text.bodyMedium?.copyWith(
      fontWeight: strong
          ? FontWeight.w600
          : total
          ? FontWeight.w500
          : null,
      color: total && cents < 0 ? context.colors.bad : null,
    );
    return Container(
      decoration: total
          ? BoxDecoration(
              border: Border(top: BorderSide(color: context.colors.line)),
            )
          : null,
      padding: EdgeInsets.only(
        left: indent ? AppSpace.m : 0,
        top: AppSpace.xs,
        bottom: AppSpace.xs,
      ),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          AmountText(
            cents < 0 ? '− ${Money.format(-cents)}' : Money.format(cents),
            style: style,
          ),
        ],
      ),
    );
  }
}
