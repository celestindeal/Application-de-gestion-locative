import 'package:flutter/material.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../logic/annual_report.dart';
import '../logic/simulate.dart';

/// « Et si… ? » : effet d'une dépense, d'un achat ou d'une recette sur l'impôt
/// de l'année. Rien n'est enregistré.
class SimulationTab extends StatefulWidget {
  const SimulationTab({super.key, required this.data});
  final AnnualData data;

  @override
  State<SimulationTab> createState() => _SimulationTabState();
}

class _Draft {
  HypothesisKind kind = HypothesisKind.charge;
  final amount = TextEditingController();
  final years = TextEditingController();

  void dispose() {
    amount.dispose();
    years.dispose();
  }
}

class _SimulationTabState extends State<SimulationTab> {
  final _drafts = [_Draft()];
  final _rate = TextEditingController();

  @override
  void dispose() {
    for (final d in _drafts) {
      d.dispose();
    }
    _rate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final s = data.sources;
    final year = data.year;
    if (data.isClosed || s.today.isBefore(data.start)) {
      return EmptyState(
        icon: AppIcons.simulation,
        title: data.isClosed ? 'Exercice clos' : "L'année n'a pas commencé",
        message: data.isClosed
            ? "Son impôt est définitif : il n'y a plus rien à simuler."
            : 'La simulation part de vos saisies : elle sera possible à partir '
                  'du ${Dates.day(data.start)}.',
      );
    }
    void refresh() => setState(() {});
    final sci = s.book.isSci;
    final hypotheses = [
      for (final d in _drafts)
        if (Money.parse(d.amount.text) case final cents? when cents > 0)
          Hypothesis(
            kind: d.kind,
            cents: cents,
            years: (int.tryParse(d.years.text.trim()) ?? d.kind.years).clamp(
              1,
              100,
            ),
          ),
    ];
    final typed = double.tryParse(_rate.text.trim().replaceAll(',', '.'));
    final rate = typed == null || typed < 0 || typed > 100
        ? null
        : (typed * 100).round();
    final before = simulateYear(s, year, incomeTaxRate: rate);
    final after = hypotheses.isEmpty
        ? null
        : simulateYear(
            withHypotheses(s, year, hypotheses),
            year,
            incomeTaxRate: rate,
          );
    String m(int c) => Money.format(c);
    List<AppCell> row(String label, int? Function(TaxOutcome) f) {
      final a = before == null ? null : f(before);
      final b = after == null ? null : f(after);
      return [
        AppCell(label),
        AppCell(a == null ? '' : m(a)),
        if (after != null) ...[
          AppCell(b == null ? '' : m(b)),
          AppCell(
            a == null || b == null
                ? ''
                : a == b
                ? '='
                : '${b > a ? '+' : ''}${m(b - a)}',
            strong: a != b,
          ),
        ],
      ];
    }

    final spent = hypotheses
        .where((h) => h.kind != HypothesisKind.recette)
        .fold(0, (t, h) => t + h.cents);
    final saved = (before?.taxCents ?? 0) - (after?.taxCents ?? 0);
    final last = data.end;
    return PageContent(
      spacing: context.sectionGap,
      children: [
        AppHint(
          'Imaginez une opération faite avant le ${Dates.day(last)} et voyez '
          "son effet sur l'impôt $year. Le calcul part de ce qui est déjà "
          "saisi : loyers et dépenses à venir d'ici là ne sont pas comptés. "
          "Rien n'est enregistré.",
        ),
        AppSection(
          title: 'Si je…',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, d) in _drafts.indexed) ...[
                if (_drafts.length > 1)
                  SectionTitle(
                    'Opération ${i + 1}',
                    trailing: IconButton(
                      tooltip: "Retirer l'opération",
                      icon: const Icon(AppIcons.close),
                      onPressed: () =>
                          setState(() => _drafts.removeAt(i).dispose()),
                    ),
                  ),
                FieldRow(
                  children: [
                    AppDropdown<HypothesisKind>(
                      key: ValueKey((d, d.kind)),
                      label: 'Opération',
                      value: d.kind,
                      items: {
                        for (final k in HypothesisKind.values) k: k.label,
                      },
                      onChanged: (v) => setState(() {
                        d.kind = v!;
                        d.years.text = v.isPurchase ? '${v.years}' : '';
                      }),
                    ),
                    AppTextField(
                      controller: d.amount,
                      label: 'Montant',
                      suffixText: '€',
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (_) => refresh(),
                    ),
                    if (d.kind.isPurchase)
                      AppTextField(
                        controller: d.years,
                        label: 'Amorti sur',
                        suffixText: 'ans',
                        keyboardType: TextInputType.number,
                        onChanged: (_) => refresh(),
                      ),
                  ],
                ),
              ],
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => setState(() => _drafts.add(_Draft())),
                  icon: const Icon(AppIcons.add),
                  label: const Text('Ajouter une opération'),
                ),
              ),
              if (!sci)
                AppTextField(
                  controller: _rate,
                  label: "Votre tranche d'imposition",
                  suffixText: '%',
                  helper:
                      "Sur votre avis d'impôt. Sans elle, seul le bénéfice "
                      'imposable est montré.',
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (_) => refresh(),
                ),
            ],
          ),
        ),
        AppSection(
          title: 'Effet sur $year',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppDataTable(
                columns: [
                  '',
                  "Aujourd'hui",
                  if (after != null) ...['Avec', 'Écart'],
                ],
                rows: [
                  row(
                    sci ? 'Base imposable' : 'Bénéfice imposable',
                    (r) => r.taxableCents,
                  ),
                  if (sci || rate != null)
                    row(
                      sci ? 'Impôt sur les sociétés' : 'Impôt et prélèvements',
                      (r) => r.taxCents,
                    ),
                  row("Déficit de l'année", (r) => r.newDeficitCents),
                  if (!sci)
                    row('Amortissements en réserve', (r) => r.deferredCents),
                  row('Déficits en réserve', (r) => r.deficitsCents),
                ],
              ),
              if (after != null && spent > 0 && (sci || rate != null)) ...[
                const SizedBox(height: AppSpace.s),
                AppNotice(
                  saved > 0
                      ? 'Impôt $year réduit de ${m(saved)}, pour ${m(spent)} '
                            'dépensés.'
                      : "Aucune économie d'impôt en $year : l'intérêt, s'il y "
                            'en a un, est pour les années suivantes.',
                ),
              ],
              if (hypotheses.any((h) => h.kind.isPurchase))
                AppHint(
                  "Un achat amorti ne compte cette année qu'à partir du "
                  '${Dates.day(simulationDay(s, year))} ; le reste réduit les '
                  'années suivantes.',
                ),
              if (!sci && rate != null)
                const AppHint(
                  'Estimation : tranche plus prélèvements sociaux, sans tenir '
                  'compte des paliers du barème.',
                ),
            ],
          ),
        ),
      ],
    );
  }
}
