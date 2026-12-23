import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../lease_document/lease_doc_data.dart';
import '../lease_document/lease_document.dart';
import '../location_providers.dart';
import '../models/inspection.dart';
import 'inspection_defaults.dart';
import 'inspection_text.dart';

/// État des lieux d'entrée ou de sortie d'un bail : saisie sur place, ou
/// document à remplir à la main. Document distinct du contrat de bail.
class InspectionPage extends ConsumerWidget {
  const InspectionPage({
    super.key,
    required this.propertyId,
    required this.leaseId,
    required this.kind,
  });
  final String propertyId;
  final String leaseId;
  final InspectionKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(leaseDocDataProvider(leaseId));
    final lists = ref.watch(inspectionListsProvider);
    final all = ref.watch(inspectionsProvider);
    if (d == null || !lists.hasValue || !all.hasValue) {
      final loading =
          ref.watch(leasesProvider).isLoading ||
          lists.isLoading ||
          all.isLoading;
      return PageScaffold(
        title: 'État des lieux',
        breadcrumbs: [('Lot', '/lots/$propertyId')],
        body: loading
            ? const AppLoading()
            : const EmptyState(
                icon: AppIcons.notFound,
                title: 'Bail introuvable',
              ),
      );
    }
    Inspection? of(InspectionKind k) => all.value!
        .where((i) => i.leaseId == leaseId && i.kind == k)
        .firstOrNull;
    final existing = of(kind);
    final entry = kind == InspectionKind.sortie
        ? of(InspectionKind.entree)
        : null;
    final model = contentFor(
      kind: kind,
      lot: d.property,
      list: lists.value!.where((l) => l.id == d.property.id).firstOrNull,
      entry: entry,
    );
    if (existing == null && model == null) {
      return PageScaffold(
        title: 'État des lieux',
        breadcrumbs: [(d.property.name, '/lots/$propertyId')],
        body: EmptyState(
          icon: AppIcons.inspection,
          title: 'Préparez d’abord la liste de contrôle du lot',
          message:
              'Pièces, éléments, meubles, clés et compteurs : à faire une '
              'fois, la liste resservira à chaque locataire.',
          action: FilledButton(
            onPressed: () => context.go(_listUrl(d, kind)),
            child: const Text('Préparer la liste'),
          ),
        ),
      );
    }
    return _InspectionForm(
      key: ValueKey('$leaseId-${kind.name}'),
      d: d,
      kind: kind,
      existing: existing,
      entry: entry,
      // La sortie suit l'entrée, pour comparer ligne à ligne.
      model: entry == null ? model : null,
      initial: existing?.content ?? model!,
      previous: all.value!
          .where(
            (i) =>
                i.propertyId == propertyId &&
                i.leaseId != leaseId &&
                !i.date.isAfter(d.lease.startDate),
          )
          .firstOrNull,
    );
  }
}

String _listUrl(LeaseDocData d, InspectionKind kind) =>
    '/lots/${d.property.id}/controle'
    '?retour=${Uri.encodeComponent(inspectionUrl(d.lease, kind))}';

/// Ce qui est constaté sur une ligne.
class _Observed {
  _Observed(InspectionItem i)
    : condition = i.condition,
      value = TextEditingController(text: i.value),
      note = TextEditingController(text: i.note);
  ItemCondition? condition;
  final TextEditingController value;
  final TextEditingController note;

  bool get isBlank =>
      condition == null && value.text.isEmpty && note.text.isEmpty;

  void dispose() {
    value.dispose();
    note.dispose();
  }
}

class _InspectionForm extends ConsumerStatefulWidget {
  const _InspectionForm({
    super.key,
    required this.d,
    required this.kind,
    required this.existing,
    required this.entry,
    required this.model,
    required this.initial,
    required this.previous,
  });
  final LeaseDocData d;
  final InspectionKind kind;
  final Inspection? existing;
  final Inspection? entry;

  /// Contenu actuel de la liste du lot (null : la liste ne s'applique pas).
  final InspectionContent? model;
  final InspectionContent initial;

  /// Dernier état des lieux d'un locataire précédent.
  final Inspection? previous;

  @override
  ConsumerState<_InspectionForm> createState() => _InspectionFormState();
}

class _InspectionFormState extends ConsumerState<_InspectionForm> {
  late InspectionContent _structure = widget.initial;
  late final Map<String, _Observed> _observed = {
    for (final i in _structure.all) i.key: _Observed(i),
  };
  late DateTime _date =
      widget.existing?.date ??
      (_leaving
          ? widget.d.lease.endDate ?? DateUtils.dateOnly(DateTime.now())
          : widget.d.lease.startDate);
  late DateTime? _entryDate = widget.existing?.entryDate;
  late final _place = TextEditingController(
    text: widget.existing?.place ?? widget.d.property.city,
  );
  late final _representative = TextEditingController(
    text: widget.existing?.representative ?? '',
  );
  late final _newAddress = TextEditingController(
    text: widget.existing?.newAddress ?? '',
  );
  late final _observations = TextEditingController(
    text: widget.existing?.observations ?? '',
  );
  bool _dirty = false;

  bool get _leaving => widget.kind == InspectionKind.sortie;

  @override
  void dispose() {
    for (final o in _observed.values) {
      o.dispose();
    }
    for (final c in [_place, _representative, _newAddress, _observations]) {
      c.dispose();
    }
    super.dispose();
  }

  void _change([VoidCallback? f]) => setState(() {
    f?.call();
    _dirty = true;
  });

  /// État des lieux tel qu'affiché, enregistré ou non.
  Inspection get _current => Inspection(
    id: Inspection.idFor(widget.d.lease.id, widget.kind),
    leaseId: widget.d.lease.id,
    propertyId: widget.d.property.id,
    kind: widget.kind,
    date: _date,
    place: _place.text.trim(),
    representative: _representative.text.trim(),
    newAddress: _newAddress.text.trim(),
    observations: _observations.text.trim(),
    entryDate: _entryDate,
    createdAt: widget.existing?.createdAt,
    content: _structure.map((i) {
      final o = _observed[i.key]!;
      return i.observed(
        condition: o.condition,
        value: o.value.text.trim(),
        note: o.note.text.trim(),
      );
    }),
  );

  Future<void> _save({bool quiet = false}) async {
    await ref.read(inspectionRepositoryProvider).save(_current);
    if (!mounted) return;
    setState(() => _dirty = false);
    if (!quiet) showMessage(context, 'État des lieux enregistré');
  }

  /// Enregistre avant de quitter la page pour une page liée.
  Future<void> _leaveTo(String url) async {
    if (_dirty) await _save(quiet: true);
    if (mounted) context.go(url);
  }

  Future<void> _delete() async {
    final ok = await confirmDialog(
      context,
      title: 'Supprimer cet état des lieux ?',
      message:
          'Les états constatés seront perdus. La liste de contrôle du lot '
          'est conservée.',
      confirmLabel: 'Supprimer',
      destructive: true,
    );
    if (!ok) return;
    await ref.read(inspectionRepositoryProvider).delete(widget.existing!.id);
    if (mounted) context.go('/lots/${widget.d.property.id}');
  }

  void _applyList() => _change(() {
    _structure = _current.content.updatedFrom(widget.model!);
    for (final i in _structure.all) {
      _observed.putIfAbsent(i.key, () => _Observed(i));
    }
  });

  /// Reprend les états et observations du locataire précédent là où rien
  /// n'est encore saisi (ni les clés ni les compteurs).
  void _copyPrevious() => _change(() {
    for (final i in [
      for (final r in _structure.rooms) ...r.items,
      ..._structure.furniture,
    ]) {
      final old = widget.previous!.content.find(i.key);
      final o = _observed[i.key]!;
      if (old == null || !o.isBlank) continue;
      o.condition = old.condition;
      o.note.text = old.note;
    }
  });

  Widget _note(_Observed o) => TextFormField(
    controller: o.note,
    onChanged: (_) => _change(),
    minLines: 1,
    maxLines: 3,
    decoration: const InputDecoration(hintText: 'Observations'),
  );

  Widget _stateRow(InspectionItem i) {
    final o = _observed[i.key]!;
    final before = widget.entry?.content.find(i.key)?.stateText ?? '';
    final name = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          i.quantity > 1 ? '${i.label} (× ${i.quantity})' : i.label,
          style: context.text.titleSmall,
        ),
        if (before.isNotEmpty)
          Text('À l’entrée : $before', style: context.text.bodySmall),
      ],
    );
    final chips = Wrap(
      spacing: AppSpace.xs,
      runSpacing: AppSpace.xs,
      children: [
        for (final c in ItemCondition.values)
          ChoiceChip(
            label: Text(c.label),
            selected: o.condition == c,
            onSelected: (on) => _change(() => o.condition = on ? c : null),
          ),
      ],
    );
    return Padding(
      key: ValueKey(i.key),
      padding: const EdgeInsets.symmetric(vertical: AppSpace.s),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          name,
          const SizedBox(height: AppSpace.xs),
          chips,
          const SizedBox(height: AppSpace.xs),
          _note(o),
        ],
      ),
    );
  }

  Widget _states(String title, List<InspectionItem> items) => AppSection(
    title: title,
    action: items.any((i) => _observed[i.key]!.condition == null)
        ? TextButton(
            onPressed: () => _change(() {
              for (final i in items) {
                _observed[i.key]!.condition ??= ItemCondition.bon;
              }
            }),
            child: const Text('Le reste en bon état'),
          )
        : null,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final i in items) _stateRow(i)],
    ),
  );

  Widget _values(String title, String label, List<InspectionItem> items) =>
      AppSection(
        title: title,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final i in items)
              FieldRow(
                key: ValueKey(i.key),
                children: [
                  AppTextField(
                    controller: _observed[i.key]!.value,
                    label:
                        '${i.label} : $label'
                        '${i.reference.isEmpty ? '' : ' (n° ${i.reference})'}',
                    helper: switch (widget.entry?.content.find(i.key)?.value) {
                      null || '' => null,
                      final v => 'À l’entrée : $v',
                    },
                    onChanged: (_) => _change(),
                  ),
                  AppTextField(
                    controller: _observed[i.key]!.note,
                    label: 'Observations',
                    onChanged: (_) => _change(),
                  ),
                ],
              ),
          ],
        ),
      );

  Widget _documents(Inspection current) {
    final d = widget.d;
    final blockers = inspectionBlockers(d);
    final warnings = inspectionWarnings(current, entry: widget.entry);
    final ready = blockers.isEmpty;
    final file = inspectionDocFile(d, current, entry: widget.entry);
    final stem = inspectionFileStem(d, current);
    // L'onglet du PDF s'ouvre pendant le clic ; l'enregistrement suit.
    VoidCallback? run(VoidCallback action) => !ready
        ? null
        : () {
            action();
            _save(quiet: true);
          };
    return AppSection(
      title: 'Document',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpace.s,
            runSpacing: AppSpace.s,
            children: [
              OutlinedButton.icon(
                onPressed: run(() => LeaseDocActions.viewPdf(file)),
                icon: const Icon(AppIcons.view),
                label: const Text('Voir l’état des lieux'),
              ),
              OutlinedButton.icon(
                onPressed: run(
                  () => LeaseDocActions.downloadPdf(context, file, stem),
                ),
                icon: const Icon(AppIcons.download),
                label: const Text('Télécharger (PDF)'),
              ),
              OutlinedButton.icon(
                onPressed: run(
                  () => LeaseDocActions.downloadRtf(context, file, stem),
                ),
                icon: const Icon(AppIcons.wordFile),
                label: const Text('Version modifiable (Word)'),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.s),
          for (final b in blockers) AppIssue(b, blocking: true),
          for (final w in warnings) AppIssue(w),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final current = _current;
    final model = widget.model;
    return PageScaffold(
      title: 'État des lieux',
      breadcrumbs: [
        ('Immeubles & lots', '/patrimoine'),
        (d.property.name, '/lots/${d.property.id}'),
      ],
      header: Text(
        d.tenants.map((t) => t.formalName).join(', '),
        style: context.text.bodySmall,
      ),
      actions: [
        AppMenuButton<String>(
          onSelected: (v) =>
              v == 'delete' ? _delete() : _leaveTo(_listUrl(d, widget.kind)),
          items: [
            AppMenuItem(
              value: 'list',
              icon: AppIcons.edit,
              label: 'Modifier la liste du lot',
            ),
            if (widget.existing != null)
              AppMenuItem(
                value: 'delete',
                icon: AppIcons.delete,
                label: 'Supprimer',
              ),
          ],
        ),
        FilledButton(onPressed: _save, child: const Text('Enregistrer')),
      ],
      body: PageContent(
        top: AppSpace.s,
        maxWidth: AppTokens.formWidth,
        spacing: context.sectionGap,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: AppSegments<InspectionKind>(
              value: widget.kind,
              items: {for (final k in InspectionKind.values) k: k.label},
              onChanged: (k) => _leaveTo(inspectionUrl(d.lease, k)),
            ),
          ),
          if (model != null && !_structure.sameStructure(model))
            AppNotice(
              'La liste de contrôle du lot a changé depuis cet état des '
              'lieux.',
              action: TextButton(
                onPressed: _applyList,
                child: const Text('Mettre à jour'),
              ),
            ),
          if (!_leaving && widget.existing == null && widget.previous != null)
            AppNotice(
              'Reprendre les états constatés le '
              '${Dates.day(widget.previous!.date)} (locataire précédent), à '
              'vérifier sur place ?',
              action: TextButton(
                onPressed: _copyPrevious,
                child: const Text('Reprendre'),
              ),
            ),
          _documents(current),
          AppSection(
            title: 'Informations',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FieldRow(
                  children: [
                    DateField(
                      label: 'Établi le',
                      value: _date,
                      onChanged: (v) => _change(() => _date = v ?? _date),
                    ),
                    AppTextField(
                      controller: _place,
                      label: 'Fait à',
                      onChanged: (_) => _change(),
                    ),
                  ],
                ),
                if (_leaving) ...[
                  AppTextField(
                    controller: _newAddress,
                    label: 'Nouvelle adresse du locataire',
                    onChanged: (_) => _change(),
                  ),
                  if (widget.entry == null)
                    DateField(
                      label: 'Date de l’état des lieux d’entrée',
                      value: _entryDate,
                      clearable: true,
                      onChanged: (v) => _change(() => _entryDate = v),
                    ),
                ],
                AppTextField(
                  controller: _representative,
                  label: 'Personne mandatée (facultatif)',
                  hint: 'Nom et adresse, si quelqu’un vous représente',
                  onChanged: (_) => _change(),
                ),
              ],
            ),
          ),
          if (_structure.meters.isNotEmpty)
            _values('Compteurs', 'relevé', _structure.meters),
          if (_structure.keys.isNotEmpty)
            _values(
              'Clés et moyens d’accès',
              _leaving ? 'nombre rendu' : 'nombre remis',
              _structure.keys,
            ),
          for (final r in _structure.rooms)
            if (r.items.isNotEmpty) _states(r.name, r.items),
          if (_structure.furniture.isNotEmpty)
            _states('Meubles', _structure.furniture),
          AppTextField(
            controller: _observations,
            label: 'Observations générales',
            maxLines: 4,
            onChanged: (_) => _change(),
          ),
        ],
      ),
    );
  }
}
