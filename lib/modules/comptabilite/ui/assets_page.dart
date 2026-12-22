import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../../domain/compta/accounts.dart';
import '../../../domain/compta/depreciation.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/models/property.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../comptabilite_providers.dart';
import '../logic/ledger_build.dart';
import '../models/fixed_asset.dart';
import '../models/journal_entry.dart';

/// Comptes d'immobilisation proposés.
const assetAccounts = ['211500', '213100', '213500', '218400'];

/// Écritures en vigueur d'une immobilisation.
List<JournalEntry> assetEntries(Ledger ledger, String id) => [
  for (final e in activeEntries(ledger.validated))
    if (e.originId == id || e.originId.startsWith('$id:')) e,
];

/// Immobilisations d'une entité et leur plan d'amortissement.
class AssetsPage extends ConsumerWidget {
  const AssetsPage({super.key, required this.companyId});
  final String companyId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ledger = ref.watch(ledgerProvider(companyId));
    final base = '/comptabilite/$companyId/immobilisations';
    final crumbs = [('Comptabilité', '/comptabilite/$companyId')];
    if (ledger == null) {
      return PageScaffold(
        title: 'Immobilisations',
        breadcrumbs: crumbs,
        body: const AppLoading(),
      );
    }
    final s = ledger.sources;
    final names = {for (final b in s.buildings) b.id: b.name};
    final assets = s.assets.where((a) => a.companyId == companyId).toList()
      ..sort((a, b) {
        final p = (names[a.buildingId] ?? '').compareTo(
          names[b.buildingId] ?? '',
        );
        return p != 0 ? p : a.account.compareTo(b.account);
      });
    final waiting = <String?, int>{};
    for (final c in ledger.build.capital) {
      final b = c.line.buildingId;
      waiting[b] = (waiting[b] ?? 0) + c.leftCents;
    }
    final resume = [
      for (final l in s.book.opening)
        if (l.account.startsWith('21'))
          (
            line: l,
            left:
                l.debitCents -
                assets
                    .where((a) => a.openingLineId == l.id)
                    .fold<int>(0, (t, a) => t + a.valueCents),
          ),
    ].where((r) => r.left != 0).toList();
    final start = s.book.startDate;
    final end = s.company.fiscalYearEndMonth;
    final year = fiscalYearOf(s.today, end);
    final close = fiscalYearEnd(year, end);
    final before = fiscalYearEnd(year - 1, end);
    int stop(FixedAsset a, DateTime d) {
      final out = a.disposedOn;
      return a
          .plan(start)
          .accumulatedAt(out != null && out.isBefore(d) ? out : d);
    }

    final held = assets.where(
      (a) => a.disposedOn == null || a.disposedOn!.isAfter(close),
    );
    final gross = held.fold<int>(0, (t, a) => t + a.valueCents);
    final done = held.fold<int>(0, (t, a) => t + stop(a, close));
    final charge = assets.fold<int>(
      0,
      (t, a) => t + stop(a, close) - stop(a, before),
    );
    return PageScaffold(
      title: 'Immobilisations',
      breadcrumbs: crumbs,
      primary: waiting.isEmpty
          ? null
          : PrimaryAction(
              label: 'Mettre en service',
              icon: AppIcons.start,
              onPressed: () => context.go('$base/mise-en-service'),
            ),
      body: assets.isEmpty && waiting.isEmpty && resume.isEmpty
          ? const EmptyState(
              icon: AppIcons.house,
              title: 'Aucune immobilisation',
              message:
                  'Un achat de logement, des travaux ou des meubles '
                  'immobilisés apparaîtront ici dès leur dépense validée.',
            )
          : PageContent(
              spacing: context.sectionGap,
              children: [
                if (assets.isNotEmpty)
                  MetricsLine([
                    Metric('Valeur', moneyShort(gross)),
                    Metric(
                      'Déjà amorti',
                      moneyShort(done),
                      caption: 'fin $year',
                    ),
                    Metric('Reste', moneyShort(gross - done)),
                    Metric('Amortissement $year', moneyShort(charge)),
                  ]),
                if (resume.isNotEmpty)
                  AppSection(
                    title: 'À reprendre',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const AppHint(
                          'Biens de vos soldes de départ : leur plan '
                          "d'amortissement d'origine continue, sans recalcul.",
                        ),
                        for (final (i, r) in resume.indexed)
                          AppListRow(
                            first: i == 0,
                            icon: AppIcons.start,
                            title: r.line.label.isEmpty
                                ? Accounts.label(r.line.account)
                                : r.line.label,
                            subtitle: r.left < 0
                                ? 'Repris pour trop'
                                : 'Durée et mise en service à indiquer',
                            trailing: AmountText(Money.format(r.left)),
                            onTap: () =>
                                context.go('$base/nouvelle?solde=${r.line.id}'),
                          ),
                      ],
                    ),
                  ),
                if (waiting.isNotEmpty)
                  AppSection(
                    title: 'Pas encore en service',
                    child: Column(
                      children: [
                        for (final (i, w) in waiting.entries.indexed)
                          AppListRow(
                            first: i == 0,
                            icon: AppIcons.works,
                            title: names[w.key] ?? 'Sans bien',
                            subtitle:
                                "S'amortit quand le logement est prêt à être "
                                'loué',
                            trailing: AmountText(Money.format(w.value)),
                            onTap: () => context.go(
                              '$base/mise-en-service'
                              '${w.key == null ? '' : '?bien=${w.key}'}',
                            ),
                          ),
                      ],
                    ),
                  ),
                for (final place in {for (final a in assets) a.buildingId})
                  AppSection(
                    title: names[place] ?? 'Sans bien',
                    child: Column(
                      children: [
                        for (final (i, a)
                            in assets
                                .where((a) => a.buildingId == place)
                                .indexed)
                          AppListRow(
                            first: i == 0,
                            icon: a.isLand
                                ? AppIcons.house
                                : a.account == '218400'
                                ? AppIcons.lot
                                : AppIcons.building,
                            title: a.label,
                            subtitle: [
                              if (a.isLand)
                                "Ne s'amortit pas"
                              else if (a.annualCents != null)
                                '${Money.format(a.annualCents!)} par an'
                              else
                                '${a.years} ans',
                              if (a.disposedOn != null)
                                'sorti le ${Dates.day(a.disposedOn!)}'
                              else if (!a.isLand)
                                'reste ${Money.format(a.valueCents - stop(a, close))} fin $year',
                            ].join(' · '),
                            trailing: AmountText(Money.format(a.valueCents)),
                            onTap: () => context.go('$base/${a.id}'),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

/// Fiche d'une immobilisation : plan, sortie. Avec [openingLineId] : reprise
/// d'un bien des soldes de départ.
class AssetPage extends ConsumerStatefulWidget {
  const AssetPage({
    super.key,
    required this.companyId,
    this.assetId,
    this.openingLineId,
  });
  final String companyId;
  final String? assetId;
  final String? openingLineId;

  @override
  ConsumerState<AssetPage> createState() => _AssetPageState();
}

class _AssetPageState extends ConsumerState<AssetPage> {
  final _form = GlobalKey<FormState>();
  final _label = TextEditingController();
  final _value = TextEditingController();
  final _years = TextEditingController();
  final _annual = TextEditingController();
  final _prior = TextEditingController();
  final _notes = TextEditingController();
  FixedAsset? _asset;
  bool _isNew = false;
  bool _loaded = false;
  String _account = '213100';
  String? _buildingId;
  String? _propertyId;
  DateTime? _inService;
  bool _premises = true;

  String get _base => '/comptabilite/${widget.companyId}/immobilisations';

  @override
  void dispose() {
    for (final c in [_label, _value, _years, _annual, _prior, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  void _load(Ledger ledger) {
    if (_loaded) return;
    _loaded = true;
    final s = ledger.sources;
    var a = s.assets.where((a) => a.id == widget.assetId).firstOrNull;
    final line = s.book.opening
        .where((l) => l.id == widget.openingLineId)
        .firstOrNull;
    if (a == null && line != null) {
      _isNew = true;
      final taken = s.assets
          .where((x) => x.openingLineId == line.id)
          .fold(0, (t, x) => t + x.valueCents);
      a = FixedAsset(
        id: const Uuid().v4(),
        companyId: widget.companyId,
        buildingId: line.buildingId,
        account: assetAccounts.contains(line.account) ? line.account : '213500',
        label: line.label.isEmpty ? Accounts.label(line.account) : line.label,
        valueCents: line.debitCents - taken,
        acquiredOn: s.book.startDate,
        years: defaultYears(line.account),
        partOfPremises: line.account != '218400',
        openingLineId: line.id,
      );
    }
    if (a == null) return;
    _asset = a;
    _label.text = a.label;
    _value.text = Money.toInput(a.valueCents);
    _years.text = a.years == 0 ? '' : '${a.years}';
    _annual.text = a.annualCents == null ? '' : Money.toInput(a.annualCents!);
    _prior.text = a.priorCents == 0 ? '' : Money.toInput(a.priorCents);
    _notes.text = a.notes;
    _account = a.account;
    _buildingId = a.buildingId;
    _propertyId = a.propertyId;
    _inService = a.inServiceOn;
    _premises = a.partOfPremises;
  }

  FixedAsset get _edited {
    final a = _asset!;
    final land = _account.startsWith('211');
    return a.copyWith(
      label: _label.text.trim(),
      account: _account,
      valueCents: a.isResumed ? Money.parse(_value.text) ?? 0 : a.valueCents,
      inServiceOn: () => _inService,
      acquiredOn: a.isResumed ? _inService : a.acquiredOn,
      years: land ? 0 : int.tryParse(_years.text.trim()) ?? 0,
      annualCents: () => land ? null : Money.parse(_annual.text),
      priorCents: land ? 0 : Money.parse(_prior.text) ?? 0,
      partOfPremises: _premises,
      notes: _notes.text.trim(),
      buildingId: () => _buildingId,
      propertyId: () => _propertyId,
    );
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    await ref.read(assetRepositoryProvider).save(_edited);
    if (!mounted) return;
    showMessage(context, 'Immobilisation enregistrée');
    context.go(_base);
  }

  Future<void> _delete() async {
    final ok = await confirmDialog(
      context,
      title: 'Annuler cette mise en service ?',
      message:
          "L'élément est retiré du plan d'amortissement. Ses dépenses "
          "d'origine restent, et attendront une nouvelle mise en service.",
      confirmLabel: 'Annuler la mise en service',
      destructive: true,
    );
    if (!ok) return;
    await ref.read(assetRepositoryProvider).delete(_asset!.id);
    if (mounted) context.go(_base);
  }

  Future<void> _dispose() async {
    final next = await showDialog<FixedAsset>(
      context: context,
      builder: (_) => _DisposalDialog(asset: _asset!),
    );
    if (next == null) return;
    await ref.read(assetRepositoryProvider).save(next);
    if (!mounted) return;
    setState(() => _asset = next);
    showMessage(context, 'Sortie enregistrée');
  }

  Future<void> _undoDisposal() async {
    final next = _asset!.copyWith(
      disposedOn: () => null,
      disposal: () => null,
      salePriceCents: 0,
      disposalReason: '',
    );
    await ref.read(assetRepositoryProvider).save(next);
    if (mounted) setState(() => _asset = next);
  }

  @override
  Widget build(BuildContext context) {
    final ledger = ref.watch(ledgerProvider(widget.companyId));
    final crumbs = [
      ('Comptabilité', '/comptabilite/${widget.companyId}'),
      ('Immobilisations', _base),
    ];
    if (ledger != null) _load(ledger);
    final asset = _asset;
    if (ledger == null || asset == null) {
      return PageScaffold(
        title: 'Immobilisation',
        breadcrumbs: crumbs,
        body: ledger == null
            ? const AppLoading()
            : const EmptyState(
                icon: AppIcons.notFound,
                title: 'Immobilisation introuvable',
              ),
      );
    }
    final s = ledger.sources;
    final entries = assetEntries(ledger, asset.id);
    final locked = entries.isNotEmpty;
    final out = asset.disposedOn;
    final edited = _edited;
    final endMonth = s.company.fiscalYearEndMonth;
    final plan = edited.plan(s.book.startDate);
    final schedule = plan.schedule(endMonth, until: out);
    final land = _account.startsWith('211');
    final buildings = [
      for (final b in ref.watch(buildingsProvider).value ?? const <Building>[])
        if (b.companyId == widget.companyId && !b.isProject) b,
    ];
    final lots = [
      for (final p in ref.watch(propertiesProvider).value ?? const <Property>[])
        if (p.buildingId == _buildingId) p,
    ];
    void refresh([Object? _]) => setState(() {});
    final expenses = {for (final e in s.expenses) e.id: e};
    return PageScaffold(
      title: _isNew ? 'Reprendre une immobilisation' : asset.label,
      breadcrumbs: crumbs,
      actions: [
        if (!_isNew && (!locked || asset.inServiceOn != null))
          AppMenuButton<String>(
            items: [
              if (out == null && asset.inServiceOn != null)
                AppMenuItem(
                  value: 'sortir',
                  icon: AppIcons.forward,
                  label: 'Vendu ou mis au rebut…',
                ),
              if (out != null &&
                  !entries.any((e) => e.origin == EntryOrigin.sortie))
                AppMenuItem(
                  value: 'garder',
                  icon: AppIcons.undo,
                  label: 'Annuler la sortie',
                ),
              if (!locked)
                AppMenuItem(
                  value: 'supprimer',
                  icon: AppIcons.delete,
                  label: 'Annuler la mise en service…',
                ),
            ],
            onSelected: (v) => switch (v) {
              'sortir' => _dispose(),
              'garder' => _undoDisposal(),
              _ => _delete(),
            },
          ),
      ],
      primary: FilledButton(onPressed: _save, child: const Text('Enregistrer')),
      body: Form(
        key: _form,
        child: PageContent(
          top: AppSpace.s,
          maxWidth: AppTokens.formWidth,
          children: [
            if (locked)
              const AppNotice(
                'Des écritures sont validées : le plan ne change plus.',
              ),
            if (out != null)
              AppNotice(
                '${asset.disposal!.label} le ${Dates.day(out)}'
                '${asset.disposal == DisposalKind.vente ? ', ${Money.format(asset.salePriceCents)}' : ''}'
                '${asset.disposalReason.isEmpty ? '' : ' : ${asset.disposalReason}'}. '
                'Valeur restante ce jour-là : '
                '${Money.format(asset.valueCents - plan.accumulatedAt(out))}.',
              ),
            AppTextField(controller: _label, label: 'Libellé', required: true),
            IgnorePointer(
              ignoring: locked,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FieldRow(
                    children: [
                      AppDropdown<String>(
                        label: 'Nature',
                        value: _account,
                        items: {
                          for (final a in assetAccounts) a: Accounts.label(a),
                        },
                        onChanged: (v) => setState(() {
                          _account = v!;
                          _premises = v != '218400';
                        }),
                      ),
                      DateField(
                        label: asset.isResumed
                            ? 'Mise en service (début du plan)'
                            : 'Prêt à être loué le',
                        value: _inService,
                        required: true,
                        onChanged: (d) => setState(() => _inService = d),
                      ),
                    ],
                  ),
                  FieldRow(
                    children: [
                      AppDropdown<String?>(
                        key: ValueKey(buildings.length),
                        label: 'Bien',
                        value: buildings.any((b) => b.id == _buildingId)
                            ? _buildingId
                            : null,
                        items: {
                          null: 'À choisir',
                          for (final b in buildings) b.id: b.name,
                        },
                        validator: (v) =>
                            v == null ? 'Choisissez le bien' : null,
                        onChanged: (v) => setState(() {
                          _buildingId = v;
                          _propertyId = null;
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
                    ],
                  ),
                  if (asset.isResumed)
                    MoneyField(
                      controller: _value,
                      label: 'Valeur dans les soldes de départ',
                      required: true,
                    )
                  else
                    InfoRow('Valeur', Money.format(asset.valueCents)),
                  if (!land) ...[
                    FieldRow(
                      children: [
                        AppTextField(
                          controller: _years,
                          label: 'Durée',
                          suffixText: 'ans',
                          keyboardType: TextInputType.number,
                          onChanged: refresh,
                          validator: (v) =>
                              (int.tryParse(v?.trim() ?? '') ?? 0) > 0 ||
                                  Money.parse(_annual.text) != null
                              ? null
                              : 'Durée à indiquer',
                        ),
                        if (asset.isResumed)
                          AppTextField(
                            controller: _prior,
                            label: 'Déjà amorti au départ',
                            suffixText: '€',
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            onChanged: refresh,
                          ),
                      ],
                    ),
                    if (asset.isResumed)
                      AppTextField(
                        controller: _annual,
                        label: "Amortissement annuel d'origine",
                        suffixText: '€',
                        helper:
                            'Facultatif : à remplir si le plan de votre ancien '
                            'comptable ne suit pas valeur ÷ durée.',
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: refresh,
                      ),
                    AppSwitch(
                      title: 'Fait partie des locaux',
                      subtitle:
                          'Bâti et travaux : oui. Meubles : non. Sert aux '
                          'règles fiscales de 2027.',
                      value: _premises,
                      onChanged: (v) => setState(() => _premises = v),
                    ),
                  ],
                ],
              ),
            ),
            AppTextField(
              controller: _notes,
              label: 'Justification',
              helper: 'Part du terrain, choix de la durée…',
              maxLines: 3,
            ),
            if (asset.sources.isNotEmpty)
              AppSection(
                title: "Dépenses d'origine",
                child: Column(
                  children: [
                    for (final (i, x) in asset.sources.indexed)
                      AppListRow(
                        first: i == 0,
                        icon: AppIcons.invoice,
                        title:
                            expenses[x.expenseId]?.title ??
                            'Dépense introuvable',
                        subtitle: expenses[x.expenseId] == null
                            ? null
                            : Dates.day(expenses[x.expenseId]!.effectiveDate),
                        trailing: AmountText(Money.format(x.amountCents)),
                        onTap: expenses[x.expenseId] == null
                            ? null
                            : () => context.go('/depenses/${x.expenseId}'),
                      ),
                  ],
                ),
              ),
            if (schedule.isNotEmpty)
              AppSection(
                title: "Plan d'amortissement",
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppHint(
                      edited.annualCents != null
                          ? 'Plan repris : ${Money.format(edited.annualCents!)} '
                                "par an, jusqu'à la valeur du bien."
                          : '${Money.format(edited.valueCents)} ÷ '
                                '${edited.years} ans, au prorata des jours '
                                '(année de 360 jours). La dernière année tombe '
                                'à zéro.',
                    ),
                    AppDataTable(
                      columns: const ['Exercice', 'Amorti', 'Cumul', 'Reste'],
                      rows: [
                        for (final r in schedule)
                          [
                            AppCell('${r.year}'),
                            AppCell(Money.format(r.chargeCents)),
                            AppCell(Money.format(r.accumulatedCents)),
                            AppCell(
                              Money.format(
                                edited.valueCents - r.accumulatedCents,
                              ),
                            ),
                          ],
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DisposalDialog extends StatefulWidget {
  const _DisposalDialog({required this.asset});
  final FixedAsset asset;

  @override
  State<_DisposalDialog> createState() => _DisposalDialogState();
}

class _DisposalDialogState extends State<_DisposalDialog> {
  final _price = TextEditingController();
  final _reason = TextEditingController();
  DisposalKind _kind = DisposalKind.rebut;
  DateTime _date = DateUtils.dateOnly(DateTime.now());

  @override
  void dispose() {
    _price.dispose();
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sale = _kind == DisposalKind.vente;
    final ready =
        !_date.isBefore(widget.asset.inServiceOn!) &&
        (sale
            ? (Money.parse(_price.text) ?? 0) > 0
            : _reason.text.trim().isNotEmpty);
    return AlertDialog(
      title: const Text("Sortie de l'immobilisation"),
      content: SizedBox(
        width: AppSize.reading,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppSegments<DisposalKind>(
                value: _kind,
                items: {for (final k in DisposalKind.values) k: k.label},
                onChanged: (k) => setState(() => _kind = k),
              ),
              const SizedBox(height: AppSpace.m),
              DateField(
                label: 'Le',
                value: _date,
                onChanged: (d) => setState(() => _date = d ?? _date),
              ),
              if (sale)
                AppTextField(
                  controller: _price,
                  label: 'Prix de vente de cet élément',
                  suffixText: '€',
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              AppTextField(
                controller: _reason,
                label: sale ? 'Acheteur, précision' : 'Motif',
                onChanged: (_) => setState(() {}),
              ),
              AppHint(
                sale
                    ? "L'amortissement s'arrête ce jour-là. L'impôt sur la "
                          "plus-value n'est pas calculé ici."
                    : "La valeur qui reste à amortir passe en charge de l'année.",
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
        FilledButton(
          onPressed: !ready
              ? null
              : () => Navigator.pop(
                  context,
                  widget.asset.copyWith(
                    disposedOn: () => _date,
                    disposal: () => _kind,
                    salePriceCents: sale ? Money.parse(_price.text) : 0,
                    disposalReason: _reason.text.trim(),
                  ),
                ),
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}
