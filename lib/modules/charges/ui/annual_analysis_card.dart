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

  /// Lien « Ajouter une charge » (facultatif).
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
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    return SectionCard(
      title: 'Bilan annuel réel',
      padding: const EdgeInsets.only(bottom: 12),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Année précédente',
            onPressed: () => setState(() => _year--),
            icon: const Icon(Icons.chevron_left),
          ),
          Text('$_year', style: theme.textTheme.titleSmall),
          IconButton(
            tooltip: 'Année suivante',
            onPressed: _year >= _thisYear
                ? null
                : () => setState(() => _year++),
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: _Kpis(a: a),
          ),
          const SizedBox(height: 8),
          if (a.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'Rien pour $_year : ajoutez les charges payées (copropriété, '
                'taxe foncière, assurance, impôts…) et enregistrez les loyers '
                'reçus pour obtenir le cash-flow réel.',
              ),
            )
          else
            _Statement(a: a),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              [
                'Loyers : paiements enregistrés pour les mois de $_year. '
                    'Charges : dépenses payées en $_year. '
                    'Hors travaux (comptés dans le coût de revient).',
                if (_year == _thisYear)
                  'Année en cours : chiffres au ${Dates.day(DateTime.now())}.',
                if (widget.isLot)
                  "Charges communes et emprunts de l'immeuble : quote-part "
                      'du lot.',
              ].join(' '),
              style: small,
            ),
          ),
          if (widget.addChargeUrl != null)
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(right: 8, top: 4),
                child: TextButton.icon(
                  onPressed: () => context.go(widget.addChargeUrl!),
                  icon: const Icon(Icons.add),
                  label: const Text('Ajouter une charge'),
                ),
              ),
            ),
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
    final error = Theme.of(context).colorScheme.error;
    return StatGrid(
      children: [
        StatCard(
          label: 'Cash-flow',
          value: a.isEmpty ? '—' : moneyShort(cf),
          icon: Icons.savings_outlined,
          color: cf < 0 ? error : AppTokens.location,
          caption: a.isEmpty
              ? 'Après charges, emprunt et impôts'
              : '${moneyShort((cf / 12).round())}/mois, après impôts',
        ),
        StatCard(
          label: 'Rendement net',
          value: Pct.ratio(a.netYield),
          icon: Icons.percent,
          color: AppTokens.acquisition,
          caption: a.grossYield == null
              ? 'Loyers - charges, sur le coût de revient'
              : 'Brut ${Pct.ratio(a.grossYield)} sur loyers encaissés',
        ),
        StatCard(
          label: 'Charges',
          value: a.chargesCents == 0 ? '—' : moneyShort(a.chargesCents),
          icon: Icons.receipt_long_outlined,
          color: AppTokens.travaux,
          caption: a.rentsCents == 0 || a.chargesCents == 0
              ? 'Impôts compris'
              : '${Pct.ratio(a.chargesCents / a.rentsCents, digits: 0)} '
                    'des loyers, impôts compris',
        ),
      ],
    );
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
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
      child: Text(
        text,
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 0, 16, 4),
      child: Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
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
    final theme = Theme.of(context);
    final base = strong
        ? theme.textTheme.titleSmall
        : theme.textTheme.bodyMedium;
    final style = base?.copyWith(
      fontWeight: total ? FontWeight.w600 : null,
      color: total && cents < 0 ? theme.colorScheme.error : null,
    );
    final amount = cents < 0
        ? '− ${Money.format(-cents)}'
        : Money.format(cents);
    return Container(
      decoration: total
          ? BoxDecoration(
              border: Border(
                top: BorderSide(color: theme.colorScheme.outlineVariant),
              ),
            )
          : null,
      padding: EdgeInsets.fromLTRB(indent ? 28 : 16, 6, 16, 6),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(amount, style: style),
        ],
      ),
    );
  }
}
