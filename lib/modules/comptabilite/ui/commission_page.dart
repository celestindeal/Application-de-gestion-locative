import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../../domain/compta/accounts.dart';
import '../../../domain/compta/depreciation.dart';
import '../../patrimoine/models/property.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../comptabilite_providers.dart';
import '../logic/commissioning.dart';
import '../logic/ledger_build.dart';
import '../models/fixed_asset.dart';
import 'assets_page.dart' show assetAccounts;

class _Component {
  _Component(ComponentDraft d)
    : label = TextEditingController(text: d.label),
      amount = TextEditingController(text: Money.toInput(d.amountCents)),
      years = TextEditingController(text: d.years == 0 ? '' : '${d.years}'),
      account = d.account;
  final TextEditingController label;
  final TextEditingController amount;
  final TextEditingController years;
  String account;

  int get cents => Money.parse(amount.text) ?? 0;
  int get duration => int.tryParse(years.text.trim()) ?? 0;
  bool get isLand => account.startsWith('211');

  void dispose() {
    label.dispose();
    amount.dispose();
    years.dispose();
  }
}

/// Mise en service : les dépenses immobilisées d'un bien deviennent des
/// composants, chacun avec sa durée.
class CommissionPage extends ConsumerStatefulWidget {
  const CommissionPage({super.key, required this.companyId, this.buildingId});
  final String companyId;
  final String? buildingId;

  @override
  ConsumerState<CommissionPage> createState() => _CommissionPageState();
}

class _CommissionPageState extends ConsumerState<CommissionPage> {
  final _notes = TextEditingController();
  final _components = <_Component>[];
  final _skipped = <(String, int)>{};
  String? _buildingId;
  String? _propertyId;
  DateTime? _date;
  bool _started = false;
  bool _saving = false;

  String get _base => '/comptabilite/${widget.companyId}/immobilisations';

  @override
  void dispose() {
    _notes.dispose();
    for (final c in _components) {
      c.dispose();
    }
    super.dispose();
  }

  List<CapitalLine> _lines(Ledger l) => sortedForSplit(
    l.build.capital.where(
      (c) =>
          c.line.buildingId == _buildingId &&
          !_skipped.contains((c.expense.id, c.index)),
    ),
  );

  void _propose(Ledger l) {
    for (final c in _components) {
      c.dispose();
    }
    _components
      ..clear()
      ..addAll(proposeComponents(_lines(l)).map(_Component.new));
  }

  Future<void> _save(Ledger l) async {
    final lines = _lines(l);
    final split = splitSources(lines, [for (final c in _components) c.cents]);
    if (split == null || _date == null) return;
    setState(() => _saving = true);
    final repo = ref.read(assetRepositoryProvider);
    final dates = {for (final e in l.sources.expenses) e.id: e.invoiceDate};
    for (final (i, c) in _components.indexed) {
      final bought = [for (final s in split[i]) dates[s.expenseId]!]..sort();
      await repo.save(
        FixedAsset(
          id: const Uuid().v4(),
          companyId: widget.companyId,
          buildingId: _buildingId,
          propertyId: _propertyId,
          account: c.account,
          label: c.label.text.trim().isEmpty
              ? Accounts.label(c.account)
              : c.label.text.trim(),
          valueCents: c.cents,
          acquiredOn: bought.first,
          inServiceOn: _date,
          years: c.isLand ? 0 : c.duration,
          partOfPremises: c.account != '218400',
          sources: split[i],
          notes: _notes.text.trim(),
        ),
      );
    }
    if (!mounted) return;
    showMessage(context, 'Mise en service enregistrée');
    context.go(_base);
  }

  @override
  Widget build(BuildContext context) {
    final ledger = ref.watch(ledgerProvider(widget.companyId));
    final crumbs = [
      ('Comptabilité', '/comptabilite/${widget.companyId}'),
      ('Immobilisations', _base),
    ];
    if (ledger == null) {
      return PageScaffold(
        title: 'Mise en service',
        breadcrumbs: crumbs,
        body: const AppLoading(),
      );
    }
    final names = {for (final b in ledger.sources.buildings) b.id: b.name};
    final places = {
      for (final c in ledger.build.capital)
        ?c.line.buildingId: names[c.line.buildingId] ?? 'Immeuble',
    };
    if (!_started) {
      _started = true;
      _buildingId = places.containsKey(widget.buildingId)
          ? widget.buildingId
          : places.keys.firstOrNull;
      _propose(ledger);
    }
    if (places.isEmpty && !_saving) {
      return PageScaffold(
        title: 'Mise en service',
        breadcrumbs: crumbs,
        body: const EmptyState(
          icon: AppIcons.done,
          title: 'Rien à mettre en service',
          message:
              'Les achats, travaux et meubles immobilisés, une fois validés '
              'et rattachés à un bien, apparaîtront ici.',
        ),
      );
    }
    final all = ledger.build.capital
        .where((c) => c.line.buildingId == _buildingId)
        .toList();
    final lines = _lines(ledger);
    final total = lines.fold(0, (t, l) => t + l.leftCents);
    final used = _components.fold(0, (t, c) => t + c.cents);
    final purchase = lines.any((l) => l.line.category?.acquisition ?? false);
    final lots = [
      for (final p in ref.watch(propertiesProvider).value ?? const <Property>[])
        if (p.buildingId == _buildingId) p,
    ];
    final problem = lines.isEmpty
        ? 'Choisissez au moins une dépense.'
        : _date == null
        ? 'Indiquez la date où le logement est prêt à être loué.'
        : _components.any((c) => c.cents <= 0)
        ? 'Chaque élément doit avoir un montant positif.'
        : _components.any((c) => !c.isLand && c.duration <= 0)
        ? 'Chaque élément doit avoir une durée, sauf le terrain.'
        : used != total
        ? 'Écart de ${Money.format((total - used).abs())} entre les dépenses '
              'et la répartition.'
        : purchase && _notes.text.trim().isEmpty
        ? 'Expliquez comment la part du terrain a été fixée.'
        : null;
    void refresh([Object? _]) => setState(() {});
    return PageScaffold(
      title: 'Mise en service',
      breadcrumbs: crumbs,
      primary: FilledButton(
        onPressed: problem != null || _saving ? null : () => _save(ledger),
        child: const Text('Enregistrer'),
      ),
      body: PageContent(
        top: AppSpace.s,
        maxWidth: AppTokens.formWidth,
        children: [
          const AppHint(
            "L'amortissement commence le jour où le logement est prêt à être "
            "loué, pas le jour de l'achat. Pour un immeuble, faites-le lot par "
            'lot.',
          ),
          FieldRow(
            children: [
              AppDropdown<String>(
                key: ValueKey(places.length),
                label: 'Bien',
                value: _buildingId!,
                items: places,
                onChanged: (v) => setState(() {
                  _buildingId = v;
                  _propertyId = null;
                  _skipped.clear();
                  _propose(ledger);
                }),
              ),
              AppDropdown<String?>(
                key: ValueKey((_buildingId, lots.length)),
                label: 'Lot',
                value: lots.any((p) => p.id == _propertyId)
                    ? _propertyId
                    : null,
                items: {
                  null: "Tout l'immeuble",
                  for (final p in lots) p.id: p.name,
                },
                onChanged: (v) => setState(() => _propertyId = v),
              ),
              DateField(
                label: 'Prêt à être loué le',
                value: _date,
                required: true,
                onChanged: (d) => setState(() => _date = d),
              ),
            ],
          ),
          AppSection(
            title: 'Dépenses concernées',
            trailing: Text(Money.format(total)),
            child: Column(
              children: [
                for (final c in all)
                  AppCheck(
                    title: '${c.expense.title} · ${Money.format(c.leftCents)}',
                    subtitle:
                        '${Dates.day(c.expense.effectiveDate)} · '
                        '${c.line.category!.label}',
                    value: !_skipped.contains((c.expense.id, c.index)),
                    onChanged: (v) => setState(() {
                      final k = (c.expense.id, c.index);
                      v ? _skipped.remove(k) : _skipped.add(k);
                      _propose(ledger);
                    }),
                  ),
              ],
            ),
          ),
          AppSection(
            title: 'Répartition',
            action: TextButton.icon(
              onPressed: () => setState(
                () => _components.add(
                  _Component((
                    label: '',
                    account: '213500',
                    amountCents: 0,
                    years: defaultYears('213500'),
                  )),
                ),
              ),
              icon: const Icon(AppIcons.add),
              label: const Text('Ajouter'),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const AppHint(
                  'Montants et durées proposés : ajustez-les avec les factures.',
                ),
                for (final c in _components)
                  Column(
                    key: ObjectKey(c),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SectionTitle(
                        c.label.text.isEmpty ? 'Élément' : c.label.text,
                        trailing: _components.length < 2
                            ? null
                            : IconButton(
                                tooltip: "Retirer l'élément",
                                onPressed: () => setState(() {
                                  _components.remove(c);
                                  c.dispose();
                                }),
                                icon: const Icon(AppIcons.close),
                              ),
                      ),
                      FieldRow(
                        children: [
                          AppTextField(
                            controller: c.label,
                            label: 'Libellé',
                            onChanged: refresh,
                          ),
                          AppDropdown<String>(
                            label: 'Nature',
                            value: c.account,
                            items: {
                              for (final a in assetAccounts)
                                a: Accounts.label(a),
                            },
                            onChanged: (v) => setState(() => c.account = v!),
                          ),
                        ],
                      ),
                      FieldRow(
                        children: [
                          AppTextField(
                            controller: c.amount,
                            label: 'Montant',
                            suffixText: '€',
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            onChanged: refresh,
                          ),
                          if (!c.isLand)
                            AppTextField(
                              controller: c.years,
                              label: 'Durée',
                              suffixText: 'ans',
                              helper: c.duration > 0 && c.cents > 0
                                  ? '${Money.format((c.cents / c.duration).round())} par an'
                                  : null,
                              keyboardType: TextInputType.number,
                              onChanged: refresh,
                            ),
                        ],
                      ),
                    ],
                  ),
              ],
            ),
          ),
          AppTextField(
            controller: _notes,
            label: 'Justification',
            required: purchase,
            helper:
                'Part du terrain (acte, prix au m² du secteur…), choix des '
                'durées.',
            maxLines: 3,
            onChanged: refresh,
          ),
          AppNotice(
            problem ??
                'Répartition complète : ${Money.format(total)} sur '
                    '${_components.length} élément(s).',
            tone: problem == null ? AppTone.ok : AppTone.warn,
          ),
        ],
      ),
    );
  }
}
