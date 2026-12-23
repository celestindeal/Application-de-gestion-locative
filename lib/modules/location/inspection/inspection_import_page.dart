import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/platform/file_io.dart';
import '../../../core/ui/ui.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/models/property.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../location_providers.dart';
import '../models/inspection.dart';
import '../models/lease.dart';
import '../models/tenant.dart';
import 'inspection_import.dart';

/// Import des listes de contrôle et des états des lieux extraits de
/// documents existants. Rien n'est enregistré avant la relecture.
class InspectionImportPage extends ConsumerStatefulWidget {
  const InspectionImportPage({super.key});

  @override
  ConsumerState<InspectionImportPage> createState() =>
      _InspectionImportPageState();
}

/// Un lot du fichier et ce à quoi il est rattaché.
typedef _Plan = ({
  ImportedLot data,
  Property? lot,
  List<Lease?> leases,
  List<String> replaced,
  bool ready,
});

class _InspectionImportPageState extends ConsumerState<InspectionImportPage> {
  final _text = TextEditingController();
  List<ImportedLot> _lots = const [];
  bool _saving = false;

  // Choix de l'utilisateur, par position dans le fichier. Absent : la
  // correspondance trouvée automatiquement.
  final _lotChoice = <int, String?>{};
  final _leaseChoice = <(int, int), String?>{};
  final _replace = <int>{};

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _parse() => setState(() {
    _lots = parseInspectionImport(_text.text);
    _lotChoice.clear();
    _leaseChoice.clear();
    _replace.clear();
  });

  Future<void> _pick() async {
    final content = await FileIO.pickTextFile(accept: '.json,.txt');
    if (content == null || !mounted) return;
    _text.text = [
      _text.text.trim(),
      content,
    ].where((s) => s.isNotEmpty).join('\n\n');
    _parse();
  }

  Future<void> _save(List<_Plan> plans) async {
    setState(() => _saving = true);
    final lists = ref.read(inspectionListRepositoryProvider);
    final lots = ref.read(propertyRepositoryProvider);
    final inspections = ref.read(inspectionRepositoryProvider);
    var count = 0;
    try {
      for (final p in plans) {
        final data = p.data;
        final lot = await lots.getById(p.lot!.id) ?? p.lot!;
        await lists.save(
          InspectionList(
            id: lot.id,
            content: InspectionContent(
              rooms: data.content.rooms,
              keys: data.content.keys,
              meters: data.content.meters,
            ),
          ),
        );
        if (data.furniture.isNotEmpty) {
          await lots.save(
            lot.copyWith(
              leaseInfo: lot.leaseInfo.withFurniture(data.furniture),
            ),
          );
        }
        for (final (i, lease) in p.leases.indexed) {
          final done = data.inspections[i];
          if (lease == null || done.date == null) continue;
          await inspections.save(importedInspection(done, lease));
          count++;
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMessage(context, 'Import interrompu : $e', error: true);
      return;
    }
    if (!mounted) return;
    showMessage(
      context,
      '${plans.length} lot(s) et $count état(s) des lieux importés',
    );
    context.go(
      plans.length == 1 ? '/lots/${plans.single.lot!.id}' : '/patrimoine',
    );
  }

  @override
  Widget build(BuildContext context) {
    final buildings =
        ref.watch(portfolioBuildingsProvider).value ?? const <Building>[];
    final lots = [
      for (final p in ref.watch(propertiesProvider).value ?? const <Property>[])
        if (buildings.any((b) => b.id == p.buildingId)) p,
    ];
    final leases = ref.watch(leasesProvider).value ?? const <Lease>[];
    final tenants = ref.watch(tenantsProvider).value ?? const <Tenant>[];
    final lists =
        ref.watch(inspectionListsProvider).value ?? const <InspectionList>[];
    final existing =
        ref.watch(inspectionsProvider).value ?? const <Inspection>[];

    final plans = <_Plan>[];
    for (final (n, data) in _lots.indexed) {
      final lot = _lotChoice.containsKey(n)
          ? lots.where((p) => p.id == _lotChoice[n]).firstOrNull
          : matchLot(data, lots, buildings);
      final own = leases.where((l) => l.propertyId == lot?.id).toList();
      final chosen = [
        for (final (i, e) in data.inspections.indexed)
          _leaseChoice.containsKey((n, i))
              ? own.where((l) => l.id == _leaseChoice[(n, i)]).firstOrNull
              : matchLease(e, own, tenants),
      ];
      final replaced = [
        if (lists.any((l) => l.id == lot?.id)) 'liste de contrôle',
        if (data.furniture.isNotEmpty &&
            (lot?.leaseInfo.furniture.isNotEmpty ?? false))
          'meubles',
        for (final (i, l) in chosen.indexed)
          if (l != null &&
              existing.any(
                (e) => e.id == Inspection.idFor(l.id, data.inspections[i].kind),
              ))
            'état des lieux (${data.inspections[i].kind.label.toLowerCase()})',
      ];
      final targets = [
        for (final (i, l) in chosen.indexed)
          if (l != null) Inspection.idFor(l.id, data.inspections[i].kind),
      ];
      plans.add((
        data: data,
        lot: lot,
        leases: chosen,
        replaced: replaced,
        ready:
            data.errors.isEmpty &&
            lot != null &&
            targets.toSet().length == targets.length &&
            !plans.any((p) => p.lot?.id == lot.id) &&
            (replaced.isEmpty || _replace.contains(n)),
      ));
    }
    final ready = plans.where((p) => p.ready).toList();

    return PageScaffold(
      title: 'Importer des états des lieux',
      breadcrumbs: const [('Immeubles & lots', '/patrimoine')],
      primary: FilledButton(
        onPressed: ready.isEmpty || _saving ? null : () => _save(ready),
        child: Text(
          ready.isEmpty
              ? 'Importer'
              : 'Importer ${ready.length} lot${ready.length > 1 ? 's' : ''}',
        ),
      ),
      body: PageContent(
        top: AppSpace.s,
        maxWidth: AppTokens.formWidth,
        children: [
          const AppHint(
            'Choisissez les fichiers .json extraits de vos documents, un par '
            'un, ou collez leur contenu. Rien n’est enregistré avant '
            '« Importer ».',
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: _pick,
              icon: const Icon(AppIcons.upload),
              label: const Text('Ajouter un fichier'),
            ),
          ),
          AppTextField(
            controller: _text,
            label: 'Contenu',
            maxLines: 6,
            onChanged: (_) => _parse(),
          ),
          if (_text.text.trim().isNotEmpty && _lots.isEmpty)
            const AppNotice(
              'Aucun lot trouvé dans ce texte.',
              tone: AppTone.warn,
            ),
          for (final (n, p) in plans.indexed) ...[
            SizedBox(height: context.sectionGap),
            _preview(n, p, plans, lots, buildings, leases, tenants),
          ],
        ],
      ),
    );
  }

  Widget _preview(
    int n,
    _Plan p,
    List<_Plan> plans,
    List<Property> lots,
    List<Building> buildings,
    List<Lease> leases,
    List<Tenant> tenants,
  ) {
    final data = p.data;
    final c = data.content;
    final lot = p.lot;
    String lotLabel(Property x) => [
      x.name,
      ?buildings.where((b) => b.id == x.buildingId).firstOrNull?.name,
    ].join(' · ');
    String leaseLabel(Lease l) => [
      tenants
          .where((t) => l.tenantIds.contains(t.id))
          .map((t) => t.displayName)
          .join(', '),
      'depuis le ${Dates.day(l.startDate)}',
    ].where((s) => s.isNotEmpty).join(' · ');
    String items(List<InspectionItem> l) => l
        .map((i) => i.quantity > 1 ? '${i.label} (× ${i.quantity})' : i.label)
        .join(', ');
    final elements = c.rooms.fold<int>(0, (s, r) => s + r.items.length);
    final own = leases.where((l) => l.propertyId == lot?.id).toList();
    final taken =
        lot != null && plans.take(n).any((other) => other.lot?.id == lot.id);
    final status = data.errors.isNotEmpty
        ? const StatusText('Fichier à corriger', tone: AppTone.bad)
        : p.ready
        ? const StatusText('Prêt', tone: AppTone.ok)
        : const StatusText('À confirmer', tone: AppTone.warn);
    return AppSection(
      title: data.name.isEmpty
          ? 'Lot ${n + 1}'
          : [
              data.name,
              if (data.building.isNotEmpty) data.building,
            ].join(' · '),
      trailing: status,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final e in data.errors) AppIssue(e, blocking: true),
          if (data.errors.isEmpty) ...[
            AppDropdown<String?>(
              key: ValueKey('lot-$n-${lot?.id}'),
              label: 'Lot dans l’application',
              value: lot?.id,
              items: {
                null: 'À choisir',
                for (final x in lots) x.id: lotLabel(x),
              },
              onChanged: (v) => setState(() {
                _lotChoice[n] = v;
                _leaseChoice.removeWhere((k, _) => k.$1 == n);
                _replace.remove(n);
              }),
            ),
            if (taken)
              const AppIssue(
                'Ce lot est déjà choisi plus haut.',
                blocking: true,
              ),
            for (final (i, e) in data.inspections.indexed)
              if (e.date != null && lot != null)
                AppDropdown<String?>(
                  key: ValueKey('bail-$n-$i-${lot.id}-${p.leases[i]?.id}'),
                  label:
                      '${importedInspectionLabel(e)} · lignes renseignées : '
                      '${e.content.all.where((x) => !x.isBlank).length} '
                      'sur ${e.content.all.length}',
                  value: p.leases[i]?.id,
                  items: {
                    null: own.isEmpty
                        ? 'Aucun bail sur ce lot : non importé'
                        : 'Ne pas importer',
                    for (final l in own) l.id: leaseLabel(l),
                  },
                  onChanged: (v) => setState(() => _leaseChoice[(n, i)] = v),
                ),
            if (p.replaced.isNotEmpty)
              AppCheck(
                title: 'Remplacer ce qui existe déjà',
                subtitle: 'Déjà dans l’application : ${p.replaced.join(', ')}.',
                value: _replace.contains(n),
                onChanged: (v) =>
                    setState(() => v ? _replace.add(n) : _replace.remove(n)),
              ),
            if (lot != null &&
                data.furnished != null &&
                data.furnished != lot.furnished)
              AppIssue(
                data.furnished!
                    ? 'Meublé dans le document, vide sur la fiche du lot : '
                          'corrigez la fiche si besoin.'
                    : 'Vide dans le document, meublé sur la fiche du lot : '
                          'corrigez la fiche si besoin.',
              ),
            for (final w in data.warnings) AppIssue(w),
            const SizedBox(height: AppSpace.m),
            Text(
              'Pièces : ${c.rooms.length} · Éléments : $elements · '
              'Meubles : ${c.furniture.length} · Clés : ${c.keys.length} · '
              'Compteurs : ${c.meters.length}',
              style: context.text.titleSmall,
            ),
            for (final r in c.rooms)
              InfoRow('${r.name} (${r.items.length})', items(r.items)),
            InfoRow('Meubles', items(c.furniture)),
            InfoRow('Clés', items(c.keys)),
            InfoRow(
              'Compteurs',
              c.meters
                  .map(
                    (m) => m.reference.isEmpty
                        ? m.label
                        : '${m.label} n° ${m.reference}',
                  )
                  .join(', '),
            ),
          ],
        ],
      ),
    );
  }
}
