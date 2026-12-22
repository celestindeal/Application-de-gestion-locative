import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/platform/file_io.dart';
import '../../../core/ui/ui.dart';
import '../../financement/financement_providers.dart';
import '../../financement/loan_tracking.dart';
import '../../financement/models/loan.dart';
import '../../financement/models/loan_operation.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../../societes/models/company.dart';
import '../../societes/societes_providers.dart';
import '../depenses_providers.dart';
import '../logic/journal_import.dart';

/// Import d'un journal des dépenses (tableau collé depuis Google Sheets, ou
/// fichier CSV). Tout arrive dans « À compléter ».
class ImportPage extends ConsumerStatefulWidget {
  const ImportPage({super.key});

  @override
  ConsumerState<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends ConsumerState<ImportPage> {
  final _text = TextEditingController();
  String? _companyId;
  int? _year;
  List<JournalRow> _rows = const [];
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _companyId = ref.read(scopeProvider);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _parse() => setState(() {
    _rows = parseJournal(_text.text);
    final years = _years;
    // La comptabilité de l'application commence à l'année la plus récente.
    if (!years.contains(_year)) _year = years.firstOrNull;
  });

  List<int> get _years => {
    for (final r in _rows)
      if (r.date != null) r.date!.year,
  }.toList()..sort((a, b) => b.compareTo(a));

  Future<void> _pick() async {
    final content = await FileIO.pickTextFile(accept: '.csv,.tsv,.txt');
    if (content == null || !mounted) return;
    _text.text = content;
    _parse();
  }

  Future<void> _save(
    JournalImport data,
    List<LoanOperation> installments,
  ) async {
    setState(() => _saving = true);
    final repo = ref.read(expenseRepositoryProvider);
    final known = {for (final e in await repo.getAll()) e.id};
    var n = 0;
    for (final e in data.expenses) {
      if (known.contains(e.id)) continue;
      await repo.save(e);
      n++;
    }
    final operations = ref.read(loanOperationRepositoryProvider);
    for (final o in installments) {
      if (await operations.getById(o.id) == null) await operations.save(o);
    }
    if (!mounted) return;
    showMessage(
      context,
      '$n dépense(s) importée(s), à compléter'
      '${installments.isEmpty ? '' : ', et ${installments.length} '
                'échéance(s) de prêt'}',
    );
    context.go('/depenses?onglet=completer');
  }

  @override
  Widget build(BuildContext context) {
    final companies = ref.watch(companiesProvider).value ?? const <Company>[];
    final buildings = (ref.watch(buildingsProvider).value ?? const <Building>[])
        .where((b) => b.companyId == _companyId)
        .toList();
    final known = {
      for (final e in ref.watch(expensesProvider).value ?? const []) e.id,
    };
    final data = _rows.isEmpty || _companyId == null
        ? null
        : buildImport(
            _rows,
            companyId: _companyId!,
            year: _year,
            buildings: [
              for (final b in buildings)
                (id: b.id, text: '${b.name} ${b.address}'),
            ],
          );
    final fresh =
        data?.expenses.where((e) => !known.contains(e.id)).length ?? 0;
    // Les échéances rejoignent les emprunts, une par prêt et par mois.
    final loans = (ref.watch(loansProvider).value ?? const <Loan>[])
        .where(
          (l) =>
              l.companyId == _companyId ||
              buildings.any((b) => b.id == l.buildingId),
        )
        .toList();
    final done = {
      for (final o
          in ref.watch(loanOperationsProvider).value ?? const <LoanOperation>[])
        o.id,
    };
    final matched = matchLoanRows(data?.loans ?? const [], [
      for (final l in loans)
        (
          loan: l,
          text: [
            for (final b in buildings)
              if (b.id == l.buildingId) '${b.name} ${b.address}',
          ].join(' '),
        ),
    ]);
    final installments = matched.operations
        .where((o) => !done.contains(o.id))
        .toList();
    final waiting = fresh + installments.length;
    int cents(List<JournalRow> l) => l.fold(0, (s, r) => s + r.amountCents!);
    return PageScaffold(
      title: 'Importer un journal',
      breadcrumbs: const [('Dépenses', '/depenses')],
      primary: FilledButton(
        onPressed: waiting == 0 || _saving
            ? null
            : () => _save(data!, installments),
        child: Text(waiting == 0 ? 'Importer' : 'Importer $waiting'),
      ),
      body: PageContent(
        top: AppSpace.s,
        maxWidth: AppTokens.formWidth,
        children: [
          const AppHint(
            'Dans Google Sheets, sélectionnez le tableau du journal, copiez-le '
            'et collez-le ici. Colonnes attendues : date, fournisseur, '
            'montant, affectation, facture, remboursement.',
          ),
          AppDropdown<String?>(
            label: 'Entité du journal',
            required: true,
            value: companies.any((c) => c.id == _companyId) ? _companyId : null,
            items: {null: 'À choisir', for (final c in companies) c.id: c.name},
            onChanged: (v) => setState(() => _companyId = v),
          ),
          AppTextField(
            controller: _text,
            label: 'Tableau',
            maxLines: 8,
            onChanged: (_) => _parse(),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _pick,
              icon: const Icon(AppIcons.upload),
              label: const Text('Ou choisir un fichier CSV'),
            ),
          ),
          if (_years.isNotEmpty)
            AppDropdown<int?>(
              key: ValueKey(_years.join()),
              label: 'Année à importer',
              value: _year,
              items: {for (final y in _years) y: '$y', null: 'Toutes'},
              onChanged: (v) => setState(() => _year = v),
            ),
          if (_rows.isNotEmpty && _companyId == null)
            const AppNotice(
              "Choisissez l'entité du journal.",
              tone: AppTone.warn,
            ),
          if (data != null) ...[
            const SectionTitle('Aperçu'),
            AppDataTable(
              columns: const ['', 'Lignes', 'Total'],
              rows: [
                [
                  const AppCell('À importer', strong: true),
                  AppCell('${data.expenses.length}', strong: true),
                  AppCell(Money.format(data.totalCents), strong: true),
                ],
                [
                  const AppCell('Déjà importées'),
                  AppCell('${data.expenses.length - fresh}'),
                  const AppCell(''),
                ],
                [
                  const AppCell('Échéances de prêt'),
                  AppCell('${matched.operations.length}'),
                  AppCell(
                    Money.format(
                      matched.operations.fold<int>(
                        0,
                        (s, o) => s + o.paidCents,
                      ),
                    ),
                  ),
                ],
                if (matched.unmatched.isNotEmpty)
                  [
                    const AppCell('Prêts non reconnus'),
                    AppCell('${matched.unmatched.length}'),
                    AppCell(Money.format(cents(matched.unmatched))),
                  ],
                [
                  const AppCell('Loyers, laissés de côté'),
                  AppCell('${data.revenues.length}'),
                  AppCell(Money.format(cents(data.revenues))),
                ],
              ],
            ),
            const SizedBox(height: AppSpace.s),
            const AppHint(
              'Les échéances de prêt rejoignent les emprunts, une par mois. Les '
              'loyers viennent de la Location : les importer les compterait '
              'deux fois.',
            ),
            if (matched.unmatched.isNotEmpty)
              const AppNotice(
                "Créez d'abord les emprunts, reliés à leur immeuble, pour que "
                'leurs échéances soient reconnues.',
                tone: AppTone.warn,
              ),
            for (final r in data.unreadable)
              AppIssue(
                'Ligne ${r.line} illisible (date ou montant) : ${r.supplier}',
              ),
          ],
        ],
      ),
    );
  }
}
