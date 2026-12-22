import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/platform/file_io.dart';
import '../../../core/ui/ui.dart';
import '../../../domain/compta/accounts.dart';
import '../../../domain/compta/fiscal_rules.dart';
import '../../../domain/compta/lmnp_tax.dart' show stockTotal;
import '../../location/lease_document/doc_model.dart';
import '../comptabilite_providers.dart';
import '../logic/annual_report.dart';
import '../logic/ledger_build.dart';
import '../logic/ledger_reports.dart';
import '../logic/minutes_text.dart';
import '../models/fiscal_closing.dart';
import '../models/journal_entry.dart';

FiscalClosing _closingOf(AnnualData d) =>
    d.sources.closings
        .where((c) => c.companyId == d.sources.company.id && c.year == d.year)
        .firstOrNull ??
    FiscalClosing(companyId: d.sources.company.id, year: d.year);

String _percent(int hundredths) =>
    '${(hundredths / 100).toStringAsFixed(2).replaceAll('.', ',')} %';

int? _parsePercent(String text) {
  final v = double.tryParse(text.trim().replaceAll(',', '.'));
  return v == null || v < 0 ? null : (v * 100).round();
}

/// Impôt sur les sociétés d'un exercice, pas à pas.
class SciResultTab extends ConsumerWidget {
  const SciResultTab({super.key, required this.data, required this.sci});
  final AnnualData data;
  final SciYear sci;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = sci.result;
    final i = sci.input;
    final locked = data.isClosed;
    final closing = _closingOf(data);
    final repo = ref.read(closingRepositoryProvider);
    final turnover = FiscalRules.at(FiscalRules.reducedTurnover, i.end).value;
    final share = FiscalRules.at(FiscalRules.reducedShare, i.end).value;
    String m(int c) => Money.format(c);
    String state(bool? ok) => switch (ok) {
      null => 'à renseigner',
      true => 'oui',
      false => 'non',
    };
    return PageContent(
      spacing: context.sectionGap,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MetricsLine([
              Metric(
                'Impôt sur les sociétés',
                moneyShort(r.taxCents),
                caption: r.taxCents == 0 ? "pas d'impôt" : null,
              ),
              Metric('Reste à payer', moneyShort(sci.dueCents)),
              Metric('Déficit créé', moneyShort(r.newDeficitCents)),
              Metric('Déficits en réserve', moneyShort(stockTotal(r.deficits))),
            ]),
            const SizedBox(height: AppSpace.s),
            AppHint(
              locked
                  ? 'Exercice clos : impôt figé.'
                  : data.sources.today.isAfter(data.end)
                  ? 'Calculé sur vos écritures ; figé à la clôture.'
                  : "Provisoire : calculé sur ce qui est saisi aujourd'hui, "
                        "avec les amortissements de l'année entière.",
            ),
            for (final b in sci.blockers)
              AppIssue('${b.title}. ${b.message}', blocking: true),
          ],
        ),
        AppSection(
          title: 'Le calcul, pas à pas',
          child: AppDataTable(
            columns: const ['', 'Montant'],
            rows: [
              for (final (label, cents) in sciSteps(sci))
                [
                  AppCell(label, strong: _isTotal(label)),
                  AppCell(m(cents), strong: _isTotal(label)),
                ],
            ],
          ),
        ),
        const AppHint(
          "La base est arrondie à l'euro. En société, l'amortissement est "
          'obligatoire chaque année et peut créer un déficit, qui se reporte '
          'sans limite de durée.',
        ),
        AppSection(
          title: 'Conditions du taux réduit',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InfoRow(
                'Recettes sous ${m(turnover)}',
                state(i.turnoverCents <= turnover),
              ),
              InfoRow('Capital entièrement versé', state(i.capitalPaidUp)),
              InfoRow(
                'Au moins ${share ~/ 100} % détenus par des personnes',
                state(
                  i.individualsShare == null
                      ? null
                      : i.individualsShare! >= share,
                ),
              ),
              if (!locked)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => context.go(
                      '/comptabilite/${data.sources.company.id}/reglages',
                    ),
                    child: const Text('Modifier dans les réglages'),
                  ),
                ),
            ],
          ),
        ),
        AppSection(
          title: 'Charges non déductibles et déductions',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AppHint(
                "À ajouter à la main si votre comptable vous l'indique. Un "
                'montant négatif réduit le résultat fiscal.',
              ),
              for (final a in closing.taxAdjustments)
                AppListRow(
                  icon: AppIcons.invoice,
                  title: a.label,
                  trailing: locked
                      ? AmountText(m(a.cents))
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AmountText(m(a.cents)),
                            IconButton(
                              tooltip: 'Retirer',
                              icon: const Icon(AppIcons.delete),
                              onPressed: () => repo.save(
                                closing.copyWith(
                                  taxAdjustments: [
                                    for (final x in closing.taxAdjustments)
                                      if (x != a) x,
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              if (!locked)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    icon: const Icon(AppIcons.add),
                    label: const Text('Ajouter un montant'),
                    onPressed: () async {
                      final a = await showDialog<TaxAdjustment>(
                        context: context,
                        builder: (_) => const _AdjustmentDialog(),
                      );
                      if (a == null) return;
                      await repo.save(
                        closing.copyWith(
                          taxAdjustments: [...closing.taxAdjustments, a],
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
        if (sci.rentTax.isNotEmpty)
          AppSection(
            title: 'Contribution sur les revenus locatifs',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppHint(
                  '${_percent(FiscalRules.at(FiscalRules.rentTaxRate, i.end).value)} '
                  'des loyers encaissés, pour les logements de plus de '
                  '${FiscalRules.at(FiscalRules.rentTaxAge, i.end).value} ans. '
                  "Une charge de l'année, en plus de l'impôt.",
                ),
                AppDataTable(
                  columns: const ['Immeuble', 'Loyers', 'Contribution', ''],
                  rows: [
                    for (final l in sci.rentTax)
                      [
                        AppCell(data.place(l.buildingId)),
                        AppCell(m(l.rentCents)),
                        AppCell(m(l.taxCents)),
                        AppCell(l.note),
                      ],
                  ],
                ),
              ],
            ),
          ),
        if (r.deficits.isNotEmpty)
          AppSection(
            title: 'Déficits en réserve',
            child: AppDataTable(
              columns: const ['Année', 'Montant'],
              rows: [
                for (final x in r.deficits)
                  [AppCell('${x.year}'), AppCell(m(x.cents))],
              ],
            ),
          ),
      ],
    );
  }

  static bool _isTotal(String l) =>
      l == 'Résultat fiscal' ||
      l == 'Base imposable' ||
      l == 'Impôt sur les sociétés';
}

class _AdjustmentDialog extends StatefulWidget {
  const _AdjustmentDialog();

  @override
  State<_AdjustmentDialog> createState() => _AdjustmentDialogState();
}

class _AdjustmentDialogState extends State<_AdjustmentDialog> {
  final _label = TextEditingController();
  final _amount = TextEditingController();

  @override
  void dispose() {
    _label.dispose();
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cents = Money.parse(_amount.text) ?? 0;
    return AlertDialog(
      title: const Text('Ajuster le résultat fiscal'),
      content: SizedBox(
        width: AppSize.reading,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppTextField(
              controller: _label,
              label: 'Libellé',
              onChanged: (_) => setState(() {}),
            ),
            AppTextField(
              controller: _amount,
              label: 'Montant',
              suffixText: '€',
              helper: 'Négatif pour une déduction.',
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: _label.text.trim().isEmpty || cents == 0
              ? null
              : () => Navigator.pop(
                  context,
                  TaxAdjustment(label: _label.text.trim(), cents: cents),
                ),
          child: const Text('Ajouter'),
        ),
      ],
    );
  }
}

/// Comptes courants, intérêts, affectation du résultat et dividendes.
class PartnersTab extends ConsumerWidget {
  const PartnersTab({super.key, required this.data, required this.sci});
  final AnnualData data;
  final SciYear sci;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = data.sources;
    final closing = _closingOf(data);
    final repo = ref.read(closingRepositoryProvider);
    final accounts = auxiliaryBalances(data.entries, Accounts.partners);
    String m(int c) => Money.format(c);
    return PageContent(
      spacing: context.sectionGap,
      children: [
        AppSection(
          title: 'Comptes courants',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AppHint(
                'Ce que la société doit à chaque associé : ses avances et les '
                'dépenses payées pour elle, moins les remboursements. Un '
                "associé ne peut jamais devoir d'argent à la société.",
              ),
              if (accounts.isEmpty) const AppHint('Aucune avance.'),
              for (final a in accounts.values)
                AppListRow(
                  icon: AppIcons.person,
                  title: a.label.isEmpty ? 'Associé' : a.label,
                  trailing: AmountText(m(-a.cents)),
                  onTap: () => context.go(
                    '/comptabilite/${s.company.id}/compte/'
                    '${Accounts.partners}?annee=${data.year}',
                  ),
                ),
              const AppHint(
                "Un associé qui habite un logement de la société doit un loyer "
                'au prix du marché : créez-lui un bail.',
              ),
            ],
          ),
        ),
        AppSection(
          title: 'Intérêts des avances',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AppHint(
                'Facultatifs, et seulement avec une convention écrite. Au-delà '
                "du taux fiscal de l'année, ou si le capital n'est pas "
                'entièrement versé, ils ne sont pas déductibles.',
              ),
              if (data.isClosed)
                InfoRow(
                  'Taux de la convention',
                  closing.partnerRate == null
                      ? 'aucun'
                      : _percent(closing.partnerRate!),
                )
              else
                _Rates(
                  key: ValueKey(data.year),
                  rate: closing.partnerRate,
                  maxRate: closing.partnerMaxRate,
                  onSave: (rate, max) => repo.save(
                    closing.copyWith(
                      partnerRate: () => rate,
                      partnerMaxRate: () => max,
                    ),
                  ),
                ),
              for (final i in sci.interests) InfoRow(i.name, m(i.cents)),
              if (sci.excessInterestCents != 0)
                InfoRow('Dont non déductible', m(sci.excessInterestCents)),
            ],
          ),
        ),
        _AllocationSection(
          key: ValueKey(('affectation', data.year)),
          data: data,
          closing: closing,
          onSave: (a) => repo.save(closing.copyWith(allocation: () => a)),
        ),
      ],
    );
  }
}

class _Rates extends StatefulWidget {
  const _Rates({super.key, this.rate, this.maxRate, required this.onSave});
  final int? rate;
  final int? maxRate;
  final Future<void> Function(int? rate, int? max) onSave;

  @override
  State<_Rates> createState() => _RatesState();
}

class _RatesState extends State<_Rates> {
  static String _text(int? v) =>
      v == null ? '' : (v / 100).toString().replaceAll('.', ',');
  late final _rate = TextEditingController(text: _text(widget.rate));
  late final _max = TextEditingController(text: _text(widget.maxRate));

  @override
  void dispose() {
    _rate.dispose();
    _max.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    bool valid(String t) => t.trim().isEmpty || _parsePercent(t) != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FieldRow(
          children: [
            AppTextField(
              controller: _rate,
              label: 'Taux de la convention',
              suffixText: '%',
              onChanged: (_) => setState(() {}),
            ),
            AppTextField(
              controller: _max,
              label: "Taux fiscal maximal de l'année",
              suffixText: '%',
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
        TextButton(
          onPressed: !valid(_rate.text) || !valid(_max.text)
              ? null
              : () async {
                  await widget.onSave(
                    _parsePercent(_rate.text),
                    _parsePercent(_max.text),
                  );
                  if (context.mounted) showMessage(context, 'Enregistré');
                },
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}

/// Décision de l'assemblée sur le résultat d'un exercice clos.
class _AllocationSection extends StatefulWidget {
  const _AllocationSection({
    super.key,
    required this.data,
    required this.closing,
    required this.onSave,
  });
  final AnnualData data;
  final FiscalClosing closing;
  final Future<void> Function(ResultAllocation?) onSave;

  @override
  State<_AllocationSection> createState() => _AllocationSectionState();
}

class _AllocationSectionState extends State<_AllocationSection> {
  late DateTime? _date = widget.closing.allocation?.date;
  late final _dividend = _field(widget.closing.allocation?.dividendCents);
  late final _reserve = _field(widget.closing.allocation?.reserveCents);

  static TextEditingController _field(int? cents) => TextEditingController(
    text: cents == null || cents == 0 ? '' : Money.toInput(cents),
  );

  @override
  void dispose() {
    _dividend.dispose();
    _reserve.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final s = d.sources;
    final next = d.year + 1;
    String m(int c) => Money.format(c);
    if (!d.isClosed) {
      return AppSection(
        title: 'Affectation du résultat ${d.year}',
        child: const AppHint(
          "Possible une fois l'exercice clos : les associés décident alors en "
          'assemblée de garder le bénéfice ou de le distribuer.',
        ),
      );
    }
    final start = allocatable([
      for (final e in s.validated)
        if (e.companyId == s.company.id) e,
      ...d.build.drafts,
    ], next);
    final available = start.resultCents + start.retainedCents;
    int? cents(TextEditingController c) =>
        c.text.trim().isEmpty ? 0 : Money.parse(c.text);
    final dividend = cents(_dividend);
    final reserve = cents(_reserve);
    final given = (dividend ?? 0) + (reserve ?? 0);
    final booked = activeEntries(s.validated).any(
      (e) =>
          e.companyId == s.company.id &&
          e.origin == EntryOrigin.affectation &&
          e.fiscalYear == next,
    );
    final tooMuch = given > 0 && given > available;
    final allocation = _date == null || dividend == null || reserve == null
        ? null
        : ResultAllocation(
            date: _date!,
            dividendCents: dividend,
            reserveCents: reserve,
          );
    final ready =
        allocation != null && !tooMuch && dividend! >= 0 && reserve! >= 0;
    final rate = FiscalRules.find(
      FiscalRules.dividendTax,
      _date ?? DateTime(next),
    );
    return AppSection(
      title: 'Affectation du résultat ${d.year}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InfoRow('Résultat ${d.year}', m(start.resultCents)),
          InfoRow('Report à nouveau antérieur', m(start.retainedCents)),
          InfoRow('Distribuable au maximum', m(available < 0 ? 0 : available)),
          if (booked)
            const AppNotice(
              "Écriture d'affectation validée. Pour la changer, annulez-la "
              "d'abord dans les écritures.",
            )
          else ...[
            FieldRow(
              children: [
                DateField(
                  label: "Date de l'assemblée",
                  value: _date,
                  onChanged: (v) => setState(() => _date = v),
                ),
                AppTextField(
                  controller: _dividend,
                  label: 'Dividendes',
                  suffixText: '€',
                  onChanged: (_) => setState(() {}),
                ),
                AppTextField(
                  controller: _reserve,
                  label: 'Réserves',
                  suffixText: '€',
                  onChanged: (_) => setState(() {}),
                ),
              ],
            ),
          ],
          if (tooMuch)
            AppIssue(
              'Impossible de distribuer plus que ${m(available < 0 ? 0 : available)}.',
              blocking: true,
            )
          else
            InfoRow('Report à nouveau après', m(available - given)),
          if (dividend != null && dividend > 0) ...[
            if (rate == null)
              const AppIssue(
                "Impôt sur les dividendes : taux inconnu pour cette date.",
              )
            else
              InfoRow(
                'Prélèvement sur les dividendes (${_percent(rate.value)})',
                m((dividend * rate.value / 10000).round()),
              ),
            const AppNotice(
              'À déclarer et payer par la société avec le formulaire 2777, au '
              'plus tard le 15 du mois qui suit le versement.',
            ),
          ],
          Wrap(
            spacing: AppSpace.s,
            children: [
              if (!booked)
                FilledButton(
                  onPressed: !ready
                      ? null
                      : () async {
                          await widget.onSave(allocation);
                          if (context.mounted) {
                            showMessage(
                              context,
                              'Affectation ajoutée au brouillard $next',
                            );
                          }
                        },
                  child: const Text('Enregistrer'),
                ),
              TextButton.icon(
                icon: const Icon(AppIcons.pdf),
                label: const Text('Projet de procès-verbal'),
                onPressed: !ready
                    ? null
                    : () => FileIO.openInNewTab(
                        renderPdf(_minutes(allocation, start)),
                        'application/pdf',
                      ),
              ),
              TextButton.icon(
                icon: const Icon(AppIcons.document),
                label: const Text('Version modifiable'),
                onPressed: !ready
                    ? null
                    : () => FileIO.saveOrShare(
                        renderRtf(_minutes(allocation, start)),
                        'pv-assemblee-${d.year}.rtf',
                        'application/rtf',
                      ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  DocFile _minutes(
    ResultAllocation a,
    ({int resultCents, int retainedCents}) start,
  ) => minutesDocFile(
    company: widget.data.sources.company,
    book: widget.data.sources.book,
    year: widget.data.year,
    end: widget.data.end,
    resultCents: start.resultCents,
    retainedCents: start.retainedCents,
    allocation: a,
  );
}
