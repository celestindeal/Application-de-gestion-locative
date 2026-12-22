import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/platform/file_io.dart';
import '../../../core/ui/ui.dart';
import '../../../data/providers.dart';
import '../../../domain/compta/fiscal_rules.dart';
import '../../../domain/compta/is_tax.dart';
import '../../../domain/compta/lmnp_tax.dart';
import '../../../domain/compta/tax_forms.dart';
import '../../depenses/depenses_providers.dart';
import '../../depenses/ui/expense_list.dart';
import '../../dossiers/report_pdf.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../comptabilite_providers.dart';
import '../logic/annual_report.dart';
import '../logic/closing_checks.dart';
import '../logic/fec.dart';
import '../logic/fiscal_build.dart';
import '../logic/ledger_build.dart';
import '../logic/tax_return.dart';
import '../models/fiscal_closing.dart';
import 'sci_tabs.dart';

const _tabs = ['resultat', 'declaration', 'exports'];
const _sciTabs = ['resultat', 'associes', 'declaration', 'exports'];

/// Résultat fiscal, aide à la déclaration et dossier annuel d'un exercice.
class FiscalPage extends ConsumerWidget {
  const FiscalPage({super.key, required this.companyId, this.year, this.tab});
  final String companyId;
  final int? year;
  final String? tab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ledger = ref.watch(ledgerProvider(companyId));
    final crumbs = [('Comptabilité', '/comptabilite/$companyId')];
    if (ledger == null) {
      return PageScaffold(
        title: 'Impôt et déclaration',
        breadcrumbs: crumbs,
        body: const AppLoading(),
      );
    }
    var s = ledger.sources;
    final endMonth = s.company.fiscalYearEndMonth;
    final first = fiscalYearOf(s.book.startDate, endMonth);
    final now = fiscalYearOf(s.today, endMonth);
    final last = now < first ? first : now;
    final picked = (year ?? last).clamp(first, last + 1);
    // Estimation : les amortissements comptent dès maintenant.
    s = s.copyWith(forecastUntil: picked);
    final build = buildLedger(s);
    final fiscal = fiscalYears(s, build, picked).lastOrNull;
    final data = AnnualData(
      sources: s,
      build: build,
      year: picked,
      entries: yearEntries(s, build, picked),
      placeNames: {
        for (final b
            in ref.watch(buildingsProvider).value ?? const <Building>[])
          b.id: b.name,
      },
      fiscal: fiscal,
      reasons: {
        for (final x in ref.watch(dismissalsProvider).value ?? const [])
          x.id: x.reason,
      },
    );
    final sci = data.sci;
    final tabs = sci == null ? _tabs : _sciTabs;
    final index = tabs.indexOf(tab ?? '');
    return DefaultTabController(
      key: ValueKey(tab),
      length: tabs.length,
      initialIndex: index < 0 ? 0 : index,
      child: PageScaffold(
        title: 'Impôt et déclaration $picked',
        breadcrumbs: crumbs,
        header: AppSegments<int>(
          value: picked,
          items: {
            for (
              var y = last - 1 < first ? first : last - 1;
              y <= last + 1;
              y++
            )
              y: '$y',
          },
          onChanged: (y) => context.go(
            '/comptabilite/$companyId/fiscal?annee=$y'
            '${tab == null ? '' : '&onglet=$tab'}',
          ),
        ),
        tabs: [
          'Résultat fiscal',
          if (sci != null) 'Associés',
          'Déclaration',
          'Dossier annuel',
        ],
        body: TabBarView(
          children: [
            if (sci != null) ...[
              SciResultTab(data: data, sci: sci),
              PartnersTab(data: data, sci: sci),
            ] else if (fiscal != null)
              _ResultTab(data: data, fiscal: fiscal)
            else
              const AppLoading(),
            if (data.taxReturn case final t?)
              _DeclarationTab(data: data, taxReturn: t)
            else
              const AppLoading(),
            _ExportsTab(data: data),
          ],
        ),
      ),
    );
  }
}

class _ResultTab extends ConsumerWidget {
  const _ResultTab({required this.data, required this.fiscal});
  final AnnualData data;
  final FiscalYear fiscal;

  FiscalClosing get _closing =>
      data.sources.closings
          .where(
            (c) =>
                c.companyId == data.sources.company.id && c.year == data.year,
          )
          .firstOrNull ??
      FiscalClosing(companyId: data.sources.company.id, year: data.year);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = fiscal.result;
    final repo = ref.read(closingRepositoryProvider);
    final closing = _closing;
    final assets = {for (final a in data.sources.assets) a.id: a};
    final locked = data.isClosed;
    final day = data.end;
    String m(int c) => Money.format(c);
    return PageContent(
      spacing: context.sectionGap,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MetricsLine([
              Metric(
                'Bénéfice imposable',
                moneyShort(r.taxableCents),
                caption: r.taxableCents == 0 ? "pas d'impôt" : null,
              ),
              Metric('Déficit créé', moneyShort(r.newDeficitCents)),
              Metric(
                'Amortissements en réserve',
                moneyShort(stockTotal(r.deferred)),
              ),
              Metric('Déficits en réserve', moneyShort(stockTotal(r.deficits))),
            ]),
            const SizedBox(height: AppSpace.s),
            AppHint(
              locked
                  ? 'Exercice clos : résultat figé.'
                  : data.sources.today.isAfter(day)
                  ? 'Calculé sur vos écritures ; figé à la clôture.'
                  : "Provisoire : calculé sur ce qui est saisi aujourd'hui, "
                        "avec les amortissements de l'année entière.",
            ),
            if (r.pendingRules)
              AppNotice(
                'Simulation avec les règles annoncées pour ${data.year}, pas '
                'encore confirmées par un texte publié. La clôture est '
                'impossible en attendant.',
                tone: AppTone.warn,
              ),
            for (final b in fiscal.blockers)
              AppIssue('${b.title}. ${b.message}', blocking: true),
          ],
        ),
        AppSection(
          title: 'Le calcul, pas à pas',
          child: AppDataTable(
            columns: const ['', 'Montant'],
            rows: [
              for (final (label, cents) in fiscalSteps(fiscal))
                [
                  AppCell(label, strong: _isTotal(label)),
                  AppCell(m(cents), strong: _isTotal(label)),
                ],
            ],
          ),
        ),
        const AppHint(
          "La limite d'amortissement est ce qu'il reste des loyers après les "
          "charges : l'amortissement ne peut pas créer de déficit (CGI, art. "
          "39 C). Ce qui dépasse n'est pas perdu jusqu'en 2026, il attend une "
          'année bénéficiaire.',
        ),
        if (fiscal.input.generalCents != 0)
          AppSection(
            title: 'Frais généraux',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, g) in fiscal.general.indexed)
                  AppListRow(
                    first: i == 0,
                    icon: AppIcons.invoice,
                    title: g.label,
                    trailing: AmountText(m(g.cents)),
                    onTap: () => context.go(
                      '/comptabilite/${data.sources.company.id}/compte/'
                      '${g.account}?annee=${data.year}',
                    ),
                  ),
                const SizedBox(height: AppSpace.s),
                const AppHint(
                  "Ces frais sont liés à votre activité, pas à un bien. L'"
                  "administration dit qu'ils ne réduisent pas la limite "
                  "d'amortissement (BOI-BIC-AMT-20-40-10-20, § 70) ; votre "
                  'ancienne liasse les y mettait. À faire valider (point V1).',
                ),
                _Compare(
                  results: {
                    'Dans la limite': computeLmnp(
                      fiscal.input.copyWith(generalInLimit: true),
                    ),
                    'Hors limite': computeLmnp(
                      fiscal.input.copyWith(generalInLimit: false),
                    ),
                  },
                ),
                if (!locked)
                  AppDropdown<bool?>(
                    label: 'Choix pour ${data.year}',
                    value: closing.generalInLimit,
                    items: const {
                      null: 'À décider',
                      true: 'Dans la limite',
                      false: 'Hors limite',
                    },
                    onChanged: (v) {
                      if (v != null) {
                        repo.save(closing.copyWith(generalInLimit: v));
                      }
                    },
                  ),
              ],
            ),
          ),
        if (fiscal.input.deferred.isNotEmpty &&
            fiscal.input.deficits.isNotEmpty)
          AppSection(
            title: 'Ordre des reports',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const AppHint(
                  'Un déficit se perd au bout de dix ans (point V3).',
                ),
                _Compare(
                  results: {
                    'Amortissements': computeLmnp(
                      fiscal.input.copyWith(deficitsFirst: false),
                    ),
                    'Déficits': computeLmnp(
                      fiscal.input.copyWith(deficitsFirst: true),
                    ),
                  },
                ),
                if (!locked)
                  AppDropdown<bool>(
                    label: "Utiliser d'abord",
                    value: closing.deficitsFirst,
                    items: const {
                      false: 'Les amortissements différés',
                      true: 'Les déficits',
                    },
                    onChanged: (v) =>
                        repo.save(closing.copyWith(deficitsFirst: v)),
                  ),
              ],
            ),
          ),
        if (!locked)
          _WhatIf(
            key: ValueKey(data.year),
            input: fiscal.input,
            year: day.year,
          ),
        if (r.shares.isNotEmpty)
          AppSection(
            title: 'Par immobilisation',
            child: AppDataTable(
              columns: [
                '',
                'Amorti',
                'Déduit',
                'Mis de côté',
                if (r.lostCents != 0) 'Perdu',
              ],
              rows: [
                for (final x in r.shares)
                  [
                    AppCell(assets[x.assetId]?.label ?? 'Supprimée'),
                    AppCell(m(x.bookedCents)),
                    AppCell(m(x.deductedCents)),
                    AppCell(m(x.deferredCents)),
                    if (r.lostCents != 0) AppCell(m(x.lostCents)),
                  ],
              ],
            ),
          ),
        if (r.deferred.isNotEmpty || r.deficits.isNotEmpty)
          AppSection(
            title: 'En réserve pour les années suivantes',
            child: AppDataTable(
              columns: const ['', 'Montant', "Jusqu'à"],
              rows: [
                for (final x in r.deferred)
                  [
                    AppCell('Amortissements ${x.year}'),
                    AppCell(m(x.cents)),
                    AppCell('${_deferralEnd ?? 'sans limite'}'),
                  ],
                for (final x in r.deficits)
                  [
                    AppCell('Déficit ${x.year}'),
                    AppCell(m(x.cents)),
                    AppCell(
                      '${x.year + FiscalRules.at(FiscalRules.deficitYears, day).value}',
                    ),
                  ],
              ],
            ),
          ),
        AppSection(
          title: 'Statut professionnel (LMP)',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppHint(
                'Vous restez non professionnel tant que les locations meublées '
                'du foyer (${m(fiscal.householdIncomeCents)} en ${data.year}) '
                'ne dépassent pas '
                '${m(FiscalRules.at(FiscalRules.professionalIncome, day).value)}, '
                'ou restent inférieures à vos autres revenus.',
              ),
              if (!locked)
                _OtherIncome(
                  key: ValueKey(data.year),
                  value: closing.otherIncomeCents,
                  onChanged: (v) =>
                      repo.save(_closing.copyWith(otherIncomeCents: v)),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// Fin annoncée des anciens reports.
  static int? get _deferralEnd =>
      FiscalRules.find(FiscalRules.deferralEnd, DateTime(2027))?.value;

  static bool _isTotal(String l) =>
      l.startsWith('Résultat') || l.startsWith('Bénéfice');
}

class _Compare extends StatelessWidget {
  const _Compare({required this.results});
  final Map<String, LmnpResult> results;

  @override
  Widget build(BuildContext context) {
    List<AppCell> row(String label, int Function(LmnpResult) f) => [
      AppCell(label),
      for (final r in results.values) AppCell(Money.format(f(r))),
    ];
    return AppDataTable(
      columns: ['', ...results.keys],
      rows: [
        row('Bénéfice imposable', (r) => r.taxableCents),
        row('Déficit créé', (r) => r.newDeficitCents),
        row('Amortissements en réserve', (r) => stockTotal(r.deferred)),
        row('Déficits en réserve', (r) => stockTotal(r.deficits)),
      ],
    );
  }
}

/// « Et si je payais cette dépense avant la fin de l'année ? »
class _WhatIf extends StatefulWidget {
  const _WhatIf({super.key, required this.input, required this.year});
  final LmnpInput input;
  final int year;

  @override
  State<_WhatIf> createState() => _WhatIfState();
}

class _WhatIfState extends State<_WhatIf> {
  final _amount = TextEditingController();

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cents = Money.parse(_amount.text) ?? 0;
    return AppSection(
      title: 'Payer une dépense avant le 31/12 ?',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppTextField(
            controller: _amount,
            label: 'Montant de la dépense',
            suffixText: '€',
            helper:
                "Entretien, assurance… : une charge de l'année, pas un "
                'achat à amortir.',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
          ),
          if (cents > 0)
            _Compare(
              results: {
                'Sans': computeLmnp(widget.input),
                'Avec': computeLmnp(
                  widget.input.copyWith(
                    chargesCents: widget.input.chargesCents + cents,
                  ),
                ),
              },
            ),
        ],
      ),
    );
  }
}

class _OtherIncome extends StatefulWidget {
  const _OtherIncome({super.key, this.value, required this.onChanged});
  final int? value;
  final Future<void> Function(int) onChanged;

  @override
  State<_OtherIncome> createState() => _OtherIncomeState();
}

class _OtherIncomeState extends State<_OtherIncome> {
  late final _amount = TextEditingController(
    text: widget.value == null ? '' : Money.toInput(widget.value!),
  );

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cents = Money.parse(_amount.text);
    return Row(
      children: [
        Expanded(
          child: AppTextField(
            controller: _amount,
            label: "Autres revenus d'activité du foyer",
            suffixText: '€ par an',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
          ),
        ),
        const SizedBox(width: AppSpace.s),
        TextButton(
          onPressed: cents == null || cents == widget.value
              ? null
              : () async {
                  await widget.onChanged(cents);
                  if (context.mounted) showMessage(context, 'Enregistré');
                },
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}

class _DeclarationTab extends StatelessWidget {
  const _DeclarationTab({required this.data, required this.taxReturn});
  final AnnualData data;
  final TaxReturn taxReturn;

  bool get _incomplete =>
      data.year >
          fiscalYearOf(
            data.sources.book.startDate,
            data.sources.company.fiscalYearEndMonth,
          ) &&
      !data.build.closedYears.contains(data.year - 1);

  @override
  Widget build(BuildContext context) {
    final t = taxReturn;
    final forms = {for (final b in t.boxes) b.box.form};
    final filing = data.year + 1;
    String value(FiscalRule r) => switch (r.code) {
      FiscalRules.premisesMaxRate ||
      FiscalRules.socialRate ||
      FiscalRules.reducedRate ||
      FiscalRules.normalRate ||
      FiscalRules.reducedShare ||
      FiscalRules.deficitShare ||
      FiscalRules.rentTaxRate ||
      FiscalRules.dividendTax => '${_decimal(r.value)} %',
      FiscalRules.deferralAllowed => r.value == 1 ? 'oui' : 'non',
      FiscalRules.deficitYears ||
      FiscalRules.deferralEnd ||
      FiscalRules.rentTaxAge => '${r.value}',
      _ => Money.format(r.value),
    };
    return PageContent(
      spacing: context.sectionGap,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppHint(
              "Montants à recopier sur impots.gouv.fr. L'application ne "
              'déclare rien à votre place. ${t.forms.source}, vérifiés le '
              '${Dates.day(DateTime.parse(t.forms.checkedOn))}.',
            ),
            if (t.forms.isOutdatedFor(data.year))
              AppNotice(
                'Les formulaires $filing ne sont pas encore connus : les cases '
                'sont celles de ${t.forms.filingYear}. Vérifiez-les avant de '
                'déclarer.',
                tone: AppTone.warn,
              ),
            if (data.entries.any((e) => !e.isValidated))
              const AppNotice(
                "Chiffres provisoires : l'exercice n'est pas clos.",
              ),
            if (_incomplete)
              AppNotice(
                "Bilan incomplet : l'exercice ${data.year - 1} n'est pas clos, "
                'ses soldes ne sont pas encore repris ici.',
                tone: AppTone.warn,
              ),
            if (t['actifBrut'] - t['actifAmort'] != t['passif'])
              const AppIssue(
                "L'actif et le passif ne sont pas égaux.",
                blocking: true,
              ),
            for (final b in t.unplaced)
              AppIssue(
                'Compte ${b.account} ${b.label} '
                '(${Money.format(b.balanceCents)}) : aucune case prévue, à '
                'placer avec un comptable.',
                blocking: true,
              ),
            if (data.sci != null)
              const AppNotice(
                'Formulaires 2065 et 2572 : les montants sont donnés sans '
                'numéro de case, à vérifier sur le formulaire en ligne.',
                tone: AppTone.warn,
              ),
            if (data.sci == null && t['deficitsUtilises'] != 0)
              const AppNotice(
                'Case 360 : vos anciens déficits se déclarent aussi sur la '
                '2042-C-PRO. Faites confirmer où les porter, pour ne pas les '
                'déduire deux fois.',
                tone: AppTone.warn,
              ),
          ],
        ),
        AppSection(
          title: 'Échéances $filing',
          child: AppDataTable(
            columns: const ['', 'Date'],
            rows: [
              [
                AppCell(
                  'Liasse ${data.sci == null ? '2031' : '2065'} et 2033, '
                  'en ligne',
                ),
                AppCell(
                  data.end.month == 12
                      ? Dates.day(taxReturnDeadline(filing))
                      : 'à vérifier',
                ),
              ],
              if (data.sci case final sci?) ...[
                [
                  AppCell(
                    "Solde de l'impôt (2572) : "
                    '${Money.format(sci.dueCents)}',
                  ),
                  AppCell(
                    data.end.month == 12
                        ? Dates.day(DateTime(filing, 5, 15))
                        : 'à vérifier',
                  ),
                ],
                if (data.end.month == 12)
                  for (final x in isInstalments(sci.result.taxCents, filing))
                    [
                      AppCell("Acompte d'impôt : ${Money.format(x.cents)}"),
                      AppCell(Dates.day(x.date)),
                    ],
                const [
                  AppCell('Assemblée annuelle des associés'),
                  AppCell('date fixée par vos statuts'),
                ],
              ] else
                const [
                  AppCell('Déclaration de revenus 2042-C-PRO'),
                  AppCell('mai ou juin, selon le département'),
                ],
              const [
                AppCell('Taxe foncière'),
                AppCell("mi-octobre, voir l'avis"),
              ],
              [
                const AppCell('CFE'),
                AppCell(Dates.day(DateTime(filing, 12, 15))),
              ],
            ],
          ),
        ),
        for (final form in forms)
          AppSection(
            title: form,
            child: AppDataTable(
              columns: const ['', 'Case', 'Montant', 'Comptes'],
              rows: [
                for (final b in t.boxes)
                  if (b.box.form == form &&
                      (b.cents != 0 || form == '2042-C-PRO'))
                    [
                      AppCell(b.box.label),
                      AppCell(b.box.code),
                      AppCell(Money.format(b.cents), strong: true),
                      AppCell(
                        b.accounts.isEmpty
                            ? 'calculé'
                            : {
                                for (final a in b.accounts)
                                  a.account.substring(0, 3),
                              }.join(', '),
                      ),
                    ],
              ],
            ),
          ),
        AppSection(
          title: 'Règles utilisées',
          child: AppDataTable(
            columns: const ['', 'Valeur', 'Source', 'Vérifiée le', 'Statut'],
            rows: [
              for (final r in FiscalRules.onDay(
                data.end,
                sci: data.sci != null,
              ))
                [
                  AppCell(FiscalRules.labels[r.code] ?? r.code),
                  AppCell(value(r)),
                  AppCell(r.source),
                  AppCell(Dates.day(DateTime.parse(r.checkedOn))),
                  r.status == FiscalRuleStatus.enVigueur
                      ? const AppCell('en vigueur')
                      : const AppCell('en attente', tone: AppTone.warn),
                ],
            ],
          ),
        ),
      ],
    );
  }

  static String _decimal(int hundredths) =>
      (hundredths / 100).toStringAsFixed(2).replaceAll('.', ',');
}

class _ExportsTab extends ConsumerStatefulWidget {
  const _ExportsTab({required this.data});
  final AnnualData data;

  @override
  ConsumerState<_ExportsTab> createState() => _ExportsTabState();
}

class _ExportsTabState extends ConsumerState<_ExportsTab> {
  bool _busy = false;

  AnnualData get _data => widget.data;

  Future<void> _text(String name, String text) => FileIO.saveOrShare(
    Uint8List.fromList(utf8.encode(text)),
    name,
    name.endsWith('.csv') ? 'text/csv' : 'text/plain',
  );

  void _pdf() {
    final bytes = Future(() => renderReportPdf(annualReport(_data)));
    FileIO.openInNewTab(bytes, 'application/pdf');
    bytes.catchError((Object e) {
      if (mounted) showMessage(context, 'Export impossible : $e', error: true);
      return Uint8List(0);
    });
  }

  Future<void> _zip() async {
    setState(() => _busy = true);
    try {
      final store = ref.read(fileStoreProvider);
      final place = ref.read(placeNameProvider);
      final receipts = ref.read(receiptsProvider).value ?? const {};
      final remote = await fileRemoteOf(ref.read(syncConfigRepositoryProvider));
      final out = await buildAnnualZip(
        _data,
        pdf: await renderReportPdf(annualReport(_data)),
        place: place,
        receipts: receipts,
        readFile: (id) => store.read(id, remote),
      );
      await FileIO.saveOrShare(
        out.zip,
        'dossier-${_data.year}.zip',
        'application/zip',
      );
      if (mounted && out.missing.isNotEmpty) {
        showMessage(
          context,
          '${out.missing.length} justificatif(s) introuvable(s)',
          error: true,
        );
      }
    } catch (e) {
      if (mounted) showMessage(context, 'Export impossible : $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    final siren = d.sources.company.siren.replaceAll(RegExp(r'\D'), '');
    final drafts = d.entries.where((e) => !e.isValidated).length;
    final fec = d.isClosed && siren.length == 9
        ? fecName(siren, d.end)
        : 'provisoire-${fecName(siren, d.end)}';
    Widget file(
      String title,
      String subtitle,
      IconData icon,
      VoidCallback onTap, {
      bool first = false,
    }) => AppListRow(
      first: first,
      icon: icon,
      title: title,
      subtitle: subtitle,
      onTap: onTap,
    );
    return PageContent(
      spacing: context.sectionGap,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!d.isClosed)
              AppNotice(
                'Exercice pas encore clos : documents provisoires.'
                '${drafts > 0 ? ' $drafts écriture(s) au brouillard ne sont pas dans le FEC.' : ''}',
                tone: AppTone.warn,
              ),
            if (siren.length != 9)
              AppNotice(
                "SIREN absent de la fiche de l'entité : il fait partie du nom "
                'du FEC.',
                tone: AppTone.warn,
                action: TextButton(
                  onPressed: () => context.go('/societes'),
                  child: const Text('Compléter'),
                ),
              ),
            FilledButton.icon(
              onPressed: _busy ? null : _zip,
              icon: const Icon(AppIcons.download),
              label: Text(
                _busy ? 'Préparation…' : 'Télécharger le dossier ${d.year}',
              ),
            ),
            const SizedBox(height: AppSpace.s),
            const AppHint(
              'Un seul fichier ZIP à garder ou à envoyer au comptable : états, '
              'liasse préparatoire, FEC, justificatifs, anomalies acceptées.',
            ),
          ],
        ),
        AppSection(
          title: 'Un document à la fois',
          child: Column(
            children: [
              file(
                'États annuels',
                'Bilan, résultat, immobilisations, emprunts · PDF',
                AppIcons.pdf,
                _pdf,
                first: true,
              ),
              file(
                'FEC',
                'Demandé en cas de contrôle · à tester avec « Test Compta '
                    'Demat »',
                AppIcons.document,
                () => _text(
                  fec,
                  buildFec(d.entries, cash: !d.sources.book.isSci),
                ),
              ),
              file(
                'Grand livre',
                'Tableur',
                AppIcons.document,
                () => _text('grand-livre-${d.year}.csv', generalLedgerCsv(d)),
              ),
              file(
                'Balance',
                'Tableur',
                AppIcons.document,
                () => _text('balance-${d.year}.csv', balanceCsv(d)),
              ),
              file(
                'Immobilisations',
                'Tableur',
                AppIcons.document,
                () => _text('immobilisations-${d.year}.csv', assetsCsv(d)),
              ),
              if (d.taxReturn case final r?)
                file(
                  'Liasse préparatoire',
                  'Tableur',
                  AppIcons.document,
                  () => _text('liasse-${d.year}.csv', taxReturnCsv(r)),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
