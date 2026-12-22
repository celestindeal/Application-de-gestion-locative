import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../../domain/compta/accounts.dart';
import '../../depenses/logic/text_match.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../comptabilite_providers.dart';
import '../logic/ledger_build.dart';
import '../models/journal_entry.dart';

class _Line {
  _Line({this.account = Accounts.otherDebts, EntryLine? from}) {
    if (from == null) return;
    account = from.account;
    aux.text = from.auxLabel;
    auxId = from.auxId;
    buildingId = from.buildingId;
    propertyId = from.propertyId;
    if (from.debitCents > 0) debit.text = Money.toInput(from.debitCents);
    if (from.creditCents > 0) credit.text = Money.toInput(from.creditCents);
    _auxLabel = from.auxLabel;
  }
  String account;
  final aux = TextEditingController();
  final debit = TextEditingController();
  final credit = TextEditingController();
  String auxId = '';
  String _auxLabel = '';
  String? buildingId;
  String? propertyId;

  int get debitCents => Money.parse(debit.text) ?? 0;
  int get creditCents => Money.parse(credit.text) ?? 0;

  EntryLine build() => EntryLine(
    account: account,
    debitCents: debitCents,
    creditCents: creditCents,
    auxLabel: aux.text.trim(),
    // Un tiers existant garde son identifiant tant que son nom ne change pas.
    auxId: aux.text.trim() == _auxLabel && auxId.isNotEmpty
        ? auxId
        : normalizeText(aux.text),
    buildingId: buildingId,
    propertyId: propertyId,
  );

  void dispose() {
    aux.dispose();
    debit.dispose();
    credit.dispose();
  }
}

/// Écriture saisie à la main (mode expert).
class ManualEntryPage extends ConsumerStatefulWidget {
  const ManualEntryPage({super.key, required this.companyId, this.entryId});
  final String companyId;
  final String? entryId;

  @override
  ConsumerState<ManualEntryPage> createState() => _ManualEntryPageState();
}

class _ManualEntryPageState extends ConsumerState<ManualEntryPage> {
  final _label = TextEditingController();
  final _piece = TextEditingController();
  DateTime _date = DateUtils.dateOnly(DateTime.now());
  JournalCode _journal = JournalCode.od;
  final _lines = <_Line>[_Line(), _Line(account: Accounts.owner)];
  JournalEntry? _existing;
  bool _sci = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final book = await ref
        .read(bookRepositoryProvider)
        .getById(widget.companyId);
    final e = widget.entryId == null
        ? null
        : await ref
              .read(manualEntryRepositoryProvider)
              .getById(widget.entryId!);
    if (!mounted) return;
    setState(() {
      _sci = book?.isSci ?? false;
      if (e != null) {
        _existing = e;
        _label.text = e.label;
        _piece.text = e.piece;
        _date = e.date;
        _journal = e.journal;
        _replace([for (final l in e.lines) _Line(from: l)]);
      } else if (_sci) {
        _lines[1].account = Accounts.bank;
      }
      _loading = false;
    });
  }

  void _replace(List<_Line> lines) {
    for (final l in _lines) {
      l.dispose();
    }
    _lines
      ..clear()
      ..addAll(lines);
  }

  @override
  void dispose() {
    _label.dispose();
    _piece.dispose();
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  void _template(String v) => setState(() {
    final money = _sci ? Accounts.bank : Accounts.owner;
    _journal = JournalCode.bq;
    switch (v) {
      case 'avance':
        _label.text = "Remboursement d'une avance";
        _replace([
          _Line(account: _sci ? Accounts.partners : Accounts.otherDebts),
          _Line(account: money),
        ]);
      case 'apport':
        _label.text = 'Apport en compte courant';
        _replace([
          _Line(account: Accounts.bank),
          _Line(account: Accounts.partners),
        ]);
      case 'capital':
        _label.text = 'Versement du capital';
        _replace([
          _Line(account: Accounts.bank),
          _Line(account: Accounts.capital),
        ]);
      case 'dividendes':
        _label.text = 'Paiement des dividendes';
        _replace([
          _Line(account: Accounts.dividends),
          _Line(account: Accounts.bank),
        ]);
    }
  });

  Future<void> _save() async {
    final company = ref.read(accountingCompanyProvider(widget.companyId));
    final book = ref.read(bookProvider(widget.companyId));
    if (company == null || book == null) return;
    if (_date.isBefore(book.startDate)) {
      showMessage(
        context,
        'Date antérieure au début de la comptabilité.',
        error: true,
      );
      return;
    }
    final year = fiscalYearOf(_date, company.fiscalYearEndMonth);
    if (closedYears(
      ref.read(validatedEntriesProvider).value ?? const [],
      widget.companyId,
    ).contains(year)) {
      showMessage(context, "L'exercice $year est clos.", error: true);
      return;
    }
    final id = _existing?.id ?? const Uuid().v4();
    final e = JournalEntry(
      id: id,
      companyId: widget.companyId,
      fiscalYear: fiscalYearOf(_date, company.fiscalYearEndMonth),
      journal: _journal,
      date: _date,
      piece: _piece.text.trim(),
      label: _label.text.trim().isEmpty
          ? 'Écriture manuelle'
          : _label.text.trim(),
      lines: [
        for (final l in _lines)
          if (l.debitCents != 0 || l.creditCents != 0) l.build(),
      ],
      origin: EntryOrigin.manuelle,
      originId: id,
      createdAt: _existing?.createdAt,
    );
    final problem = e.problem;
    if (problem != null) {
      showMessage(context, problem, error: true);
      return;
    }
    await ref.read(manualEntryRepositoryProvider).save(e);
    if (!mounted) return;
    showMessage(context, 'Écriture ajoutée au brouillard');
    context.go('/comptabilite/${widget.companyId}?onglet=ecritures');
  }

  @override
  Widget build(BuildContext context) {
    ref
      ..watch(bookProvider(widget.companyId))
      ..watch(accountingCompanyProvider(widget.companyId));
    final buildings = (ref.watch(buildingsProvider).value ?? const <Building>[])
        .where((b) => b.companyId == widget.companyId && !b.isProject)
        .toList();
    final gap = _lines.fold(0, (s, l) => s + l.debitCents - l.creditCents);
    void refresh() => setState(() {});
    return PageScaffold(
      title: 'Écriture manuelle',
      breadcrumbs: [
        ('Comptabilité', '/comptabilite/${widget.companyId}?onglet=ecritures'),
      ],
      actions: [
        if (_existing == null)
          AppMenuButton<String>(
            items: [
              AppMenuItem(
                value: 'avance',
                icon: AppIcons.undo,
                label: 'Modèle : rembourser une avance',
              ),
              if (_sci) ...[
                AppMenuItem(
                  value: 'capital',
                  icon: AppIcons.company,
                  label: 'Modèle : versement du capital',
                ),
                AppMenuItem(
                  value: 'dividendes',
                  icon: AppIcons.send,
                  label: 'Modèle : dividendes payés',
                ),
                AppMenuItem(
                  value: 'apport',
                  icon: AppIcons.add,
                  label: 'Modèle : apport en compte courant',
                ),
              ],
            ],
            onSelected: _template,
          ),
      ],
      primary: FilledButton(
        onPressed: _loading ? null : _save,
        child: const Text('Enregistrer'),
      ),
      body: _loading
          ? const AppLoading()
          : PageContent(
              top: AppSpace.s,
              maxWidth: AppTokens.formWidth,
              children: [
                AppTextField(controller: _label, label: 'Libellé'),
                FieldRow(
                  children: [
                    DateField(
                      label: 'Date',
                      value: _date,
                      onChanged: (d) => setState(() => _date = d ?? _date),
                    ),
                    AppDropdown<JournalCode>(
                      key: ValueKey(_journal),
                      label: 'Journal',
                      value: _journal,
                      items: {for (final j in JournalCode.values) j: j.label},
                      onChanged: (v) => setState(() => _journal = v!),
                    ),
                    AppTextField(controller: _piece, label: 'Pièce'),
                  ],
                ),
                for (final (i, l) in _lines.indexed) ...[
                  SectionTitle(
                    'Ligne ${i + 1}',
                    trailing: _lines.length <= 2
                        ? null
                        : IconButton(
                            tooltip: 'Retirer la ligne',
                            onPressed: () =>
                                setState(() => _lines.removeAt(i).dispose()),
                            icon: const Icon(AppIcons.close),
                          ),
                  ),
                  AppDropdown<String>(
                    key: ObjectKey(l),
                    label: 'Compte',
                    value: l.account,
                    items: {
                      for (final a in Accounts.all)
                        if (a.number == l.account ||
                            Accounts.isAllowed(a.number, sci: _sci))
                          a.number: '${a.number} ${a.label}',
                    },
                    onChanged: (v) => setState(() => l.account = v!),
                  ),
                  FieldRow(
                    children: [
                      AppTextField(
                        controller: l.debit,
                        label: 'Débit',
                        suffixText: '€',
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => refresh(),
                      ),
                      AppTextField(
                        controller: l.credit,
                        label: 'Crédit',
                        suffixText: '€',
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => refresh(),
                      ),
                    ],
                  ),
                  FieldRow(
                    children: [
                      AppTextField(
                        controller: l.aux,
                        label: 'Personne ou précision',
                      ),
                      AppDropdown<String?>(
                        key: ValueKey((l, buildings.length)),
                        label: 'Bien',
                        value: buildings.any((b) => b.id == l.buildingId)
                            ? l.buildingId
                            : null,
                        items: {
                          null: 'Aucun en particulier',
                          for (final b in buildings) b.id: b.name,
                        },
                        onChanged: (v) => setState(() {
                          l.buildingId = v;
                          l.propertyId = null;
                        }),
                      ),
                    ],
                  ),
                ],
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(() => _lines.add(_Line())),
                    icon: const Icon(AppIcons.add),
                    label: const Text('Ajouter une ligne'),
                  ),
                ),
                AppNotice(
                  gap == 0
                      ? 'Débit et crédit sont égaux.'
                      : 'Écart de ${Money.format(gap.abs())} entre débit et '
                            'crédit.',
                  tone: gap == 0 ? AppTone.ok : AppTone.warn,
                ),
              ],
            ),
    );
  }
}
