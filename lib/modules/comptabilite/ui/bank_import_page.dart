import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/platform/file_io.dart';
import '../../../core/ui/ui.dart';
import '../comptabilite_providers.dart';
import '../logic/bank_import.dart';
import '../logic/bank_match.dart';
import '../models/accounting_book.dart';
import '../models/bank_line.dart';

/// Import d'un relevé téléchargé sur le site de la banque (CSV ou OFX).
class BankImportPage extends ConsumerStatefulWidget {
  const BankImportPage({super.key, required this.companyId});
  final String companyId;

  @override
  ConsumerState<BankImportPage> createState() => _BankImportPageState();
}

class _BankImportPageState extends ConsumerState<BankImportPage> {
  final _account = TextEditingController();
  String _file = '';
  String? _error;
  List<Statement> _statements = const [];
  int _picked = 0;

  /// Fichier CSV : tableau et colonnes, corrigibles.
  List<List<String>> _table = const [];
  BankColumns? _columns;
  bool? _onlyKnown;
  bool _saving = false;

  @override
  void dispose() {
    _account.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final file = await FileIO.pickFile(accept: '.csv,.txt,.tsv,.ofx,.qfx');
    if (file == null || !mounted) return;
    final text = decodeBankFile(file.bytes);
    final known = [
      for (final l in ref.read(bankLinesProvider).value ?? const <BankLine>[])
        if (l.companyId == widget.companyId) l,
    ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    setState(() {
      _file = file.name;
      _error = null;
      _picked = 0;
      _table = const [];
      _columns = null;
      if (isOfx(text)) {
        _statements = parseOfx(text);
        if (_statements.isEmpty) _error = 'Aucune opération dans ce fichier.';
      } else {
        _statements = const [];
        _table = bankTable(text);
        final widest = _table.fold(0, (m, r) => r.length > m ? r.length : m);
        if (widest < 3) {
          _error =
              'Fichier non reconnu. Choisissez le format CSV ou OFX sur le '
              'site de la banque (pas PDF ni Excel).';
        } else {
          _columns =
              detectColumns(_table) ??
              (
                header: 0,
                date: -1,
                label: -1,
                amount: -1,
                debit: -1,
                credit: -1,
                balance: -1,
              );
        }
      }
      if (_account.text.isEmpty) {
        _account.text =
            known.lastOrNull?.account ??
            (_statements.firstOrNull?.account.isNotEmpty ?? false
                ? _statements.first.account
                : 'Compte bancaire');
      }
    });
  }

  Future<void> _save(List<BankLine> lines) async {
    setState(() => _saving = true);
    final repo = ref.read(bankLineRepositoryProvider);
    try {
      for (final l in lines) {
        await repo.save(l);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showMessage(context, 'Import impossible : $e', error: true);
      }
      return;
    }
    if (!mounted) return;
    showMessage(context, '${lines.length} ligne(s) importée(s)');
    context.go('/comptabilite/${widget.companyId}/releve');
  }

  @override
  Widget build(BuildContext context) {
    final base = '/comptabilite/${widget.companyId}';
    final ledger = ref.watch(ledgerProvider(widget.companyId));
    final crumbs = [
      ('Comptabilité', base),
      ('Relevés bancaires', '$base/releve'),
    ];
    if (ledger == null) {
      return PageScaffold(
        title: 'Importer un relevé',
        breadcrumbs: crumbs,
        body: const AppLoading(),
      );
    }
    final s = ledger.sources;
    final c = _columns;
    final complete =
        c != null &&
        c.date >= 0 &&
        c.label >= 0 &&
        (c.amount >= 0 || (c.debit >= 0 && c.credit >= 0));
    final read = complete ? readBankCsv(_table, c) : null;
    final rows =
        read?.rows ??
        (_statements.isEmpty
            ? const <StatementRow>[]
            : _statements[_picked].rows);
    final account = _account.text.trim();
    final personal =
        !s.book.isSci && s.book.treasury == TreasuryMode.exploitant108;
    final fresh = newBankLines(
      rows,
      companyId: widget.companyId,
      account: account,
      known: s.bankLines,
      from: s.book.startDate,
    );
    final onlyKnown = _onlyKnown ?? personal;
    final keep = onlyKnown
        ? [
            for (final l in reviewBank(
              fresh,
              _free(s.bankLines, bankCandidates(s)),
            ).proposals.keys)
              l,
          ]
        : fresh;
    final old = rows.where((r) => r.date.isBefore(s.book.startDate)).length;
    int total(bool Function(int) test) => keep
        .where((l) => test(l.amountCents))
        .fold(0, (t, l) => t + l.amountCents);
    final dates = [for (final r in rows) r.date]..sort();
    return PageScaffold(
      title: 'Importer un relevé',
      breadcrumbs: crumbs,
      primary: FilledButton(
        onPressed: keep.isEmpty || account.isEmpty || _saving
            ? null
            : () => _save(keep),
        child: Text(keep.isEmpty ? 'Importer' : 'Importer ${keep.length}'),
      ),
      body: PageContent(
        top: AppSpace.s,
        maxWidth: AppTokens.formWidth,
        children: [
          const AppHint(
            'Sur le site de votre banque : liste des opérations, puis '
            'télécharger ou exporter, au format CSV ou OFX. Le fichier reste '
            'dans votre application.',
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: _pick,
              icon: const Icon(AppIcons.upload),
              label: Text(_file.isEmpty ? 'Choisir le fichier' : _file),
            ),
          ),
          if (_error case final e?) AppIssue(e, blocking: true),
          if (_statements.length > 1)
            AppDropdown<int>(
              key: ValueKey(_file),
              label: 'Compte dans le fichier',
              value: _picked,
              items: {
                for (final (i, x) in _statements.indexed)
                  i: x.account.isEmpty ? 'Compte ${i + 1}' : x.account,
              },
              onChanged: (v) => setState(() {
                _picked = v!;
                _account.text = _statements[v].account;
              }),
            ),
          if (_file.isNotEmpty && _error == null) ...[
            AppTextField(
              controller: _account,
              label: 'Nom du compte',
              helper:
                  'Gardez le même nom à chaque import : il évite les doublons.',
              onChanged: (_) => setState(() {}),
            ),
            if (c != null) ..._columnFields(c),
            AppCheck(
              title: 'Ne garder que les lignes déjà reconnues',
              subtitle:
                  'Pour un compte personnel : vos autres opérations ne sont '
                  'pas enregistrées. Décochez pour repérer une dépense oubliée.',
              value: onlyKnown,
              onChanged: (v) => setState(() => _onlyKnown = v),
            ),
          ],
          if (rows.isNotEmpty) ...[
            const SectionTitle('Aperçu'),
            AppDataTable(
              columns: const ['', 'Lignes', 'Reçu', 'Payé'],
              rows: [
                [
                  const AppCell('À importer', strong: true),
                  AppCell('${keep.length}', strong: true),
                  AppCell(Money.format(total((x) => x > 0)), strong: true),
                  AppCell(Money.format(-total((x) => x < 0)), strong: true),
                ],
                [
                  const AppCell('Déjà importées'),
                  AppCell('${rows.length - old - fresh.length}'),
                  const AppCell(''),
                  const AppCell(''),
                ],
                if (old > 0)
                  [
                    AppCell('Avant le ${Dates.day(s.book.startDate)}'),
                    AppCell('$old'),
                    const AppCell(''),
                    const AppCell(''),
                  ],
                if (fresh.length != keep.length)
                  [
                    const AppCell('Non reconnues, laissées de côté'),
                    AppCell('${fresh.length - keep.length}'),
                    const AppCell(''),
                    const AppCell(''),
                  ],
              ],
            ),
            AppHint(
              'Du ${Dates.day(dates.first)} au ${Dates.day(dates.last)}.',
            ),
            for (final l in keep.take(5))
              InfoRow(
                '${Dates.day(l.date)} · ${l.label}',
                Money.format(l.amountCents),
              ),
          ],
          if (read != null && read.skipped > 0)
            AppIssue(
              '${read.skipped} ligne(s) sans date ou montant, ignorées.',
            ),
          if (complete && rows.isEmpty)
            const AppIssue(
              'Aucune opération lisible : vérifiez les colonnes.',
              blocking: true,
            ),
        ],
      ),
    );
  }

  static List<BankCandidate> _free(
    List<BankLine> lines,
    List<BankCandidate> all,
  ) {
    final used = {for (final l in lines) ...l.links};
    return [
      for (final c in all)
        if (!used.contains(c.link)) c,
    ];
  }

  List<Widget> _columnFields(BankColumns c) {
    final titles = _table[c.header.clamp(0, _table.length - 1)];
    Widget pick(String label, int value, BankColumns Function(int) set) =>
        AppDropdown<int>(
          key: ValueKey((label, value, _file)),
          label: label,
          value: value < titles.length ? value : -1,
          items: {
            -1: 'Aucune',
            for (final (i, t) in titles.indexed)
              i: t.trim().isEmpty ? 'Colonne ${i + 1}' : t.trim(),
          },
          onChanged: (v) => setState(() => _columns = set(v!)),
        );
    BankColumns copy({
      int? date,
      int? label,
      int? amount,
      int? debit,
      int? credit,
    }) => (
      header: c.header,
      date: date ?? c.date,
      label: label ?? c.label,
      amount: amount ?? c.amount,
      debit: debit ?? c.debit,
      credit: credit ?? c.credit,
      balance: c.balance,
    );
    return [
      FieldRow(
        children: [
          pick('Colonne date', c.date, (v) => copy(date: v)),
          pick('Colonne libellé', c.label, (v) => copy(label: v)),
        ],
      ),
      FieldRow(
        children: [
          pick('Montant', c.amount, (v) => copy(amount: v)),
          pick('ou débit', c.debit, (v) => copy(debit: v)),
          pick('et crédit', c.credit, (v) => copy(credit: v)),
        ],
      ),
    ];
  }
}
