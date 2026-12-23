import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/ui/ui.dart';
import '../../patrimoine/models/lease_info.dart';
import '../../patrimoine/models/property.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../../patrimoine/ui/furniture_editor.dart';
import '../location_providers.dart';
import '../models/inspection.dart';
import 'inspection_defaults.dart';

/// Liste de contrôle d'un lot : pièces et éléments, meubles, clés,
/// compteurs. Faite une fois, elle sert à chaque état des lieux.
class InspectionListPage extends ConsumerWidget {
  const InspectionListPage({
    super.key,
    required this.propertyId,
    this.returnTo,
  });
  final String propertyId;

  /// Page où revenir après l'enregistrement (sinon la fiche du lot).
  final String? returnTo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lots = ref.watch(propertiesProvider);
    final lists = ref.watch(inspectionListsProvider);
    final lot = lots.value?.where((p) => p.id == propertyId).firstOrNull;
    if (lot == null || !lists.hasValue) {
      return PageScaffold(
        title: 'Liste de contrôle',
        breadcrumbs: const [('Immeubles & lots', '/patrimoine')],
        body: lots.isLoading || lists.isLoading
            ? const AppLoading()
            : const EmptyState(
                icon: AppIcons.notFound,
                title: 'Lot introuvable',
              ),
      );
    }
    return _ListForm(
      key: ValueKey(lot.id),
      lot: lot,
      list: lists.value!.where((l) => l.id == lot.id).firstOrNull,
      returnTo: returnTo,
    );
  }
}

/// Ligne modifiable : élément, clé ou compteur.
class _Line {
  _Line(InspectionItem i)
    : key = i.key,
      label = TextEditingController(text: i.label),
      reference = TextEditingController(text: i.reference),
      quantity = TextEditingController(text: '${i.quantity}');
  final String key;
  final TextEditingController label;
  final TextEditingController reference;
  final TextEditingController quantity;

  InspectionItem get item => InspectionItem(
    key: key,
    label: label.text.trim(),
    reference: reference.text.trim(),
    quantity: int.tryParse(quantity.text.trim()) ?? 1,
  );

  void dispose() {
    label.dispose();
    reference.dispose();
    quantity.dispose();
  }
}

class _Room {
  _Room(InspectionRoom r)
    : key = r.key,
      name = TextEditingController(text: r.name),
      lines = [for (final i in r.items) _Line(i)];
  final String key;
  final TextEditingController name;
  final List<_Line> lines;

  void dispose() {
    name.dispose();
    for (final l in lines) {
      l.dispose();
    }
  }
}

class _ListForm extends ConsumerStatefulWidget {
  const _ListForm({
    super.key,
    required this.lot,
    required this.list,
    required this.returnTo,
  });
  final Property lot;
  final InspectionList? list;
  final String? returnTo;

  @override
  ConsumerState<_ListForm> createState() => _ListFormState();
}

class _ListFormState extends ConsumerState<_ListForm> {
  late final InspectionContent _initial =
      widget.list?.content ?? suggestedContent(widget.lot);
  late final List<_Room> _rooms = [for (final r in _initial.rooms) _Room(r)];
  late final List<_Line> _keys = [for (final i in _initial.keys) _Line(i)];
  late final List<_Line> _meters = [for (final i in _initial.meters) _Line(i)];

  /// Null tant que l'inventaire n'est pas modifié.
  List<FurnitureItem>? _furniture;

  @override
  void dispose() {
    for (final r in _rooms) {
      r.dispose();
    }
    for (final l in [..._keys, ..._meters]) {
      l.dispose();
    }
    super.dispose();
  }

  static List<InspectionItem> _items(List<_Line> lines) => [
    for (final l in lines)
      if (l.label.text.trim().isNotEmpty) l.item,
  ];

  Future<void> _save() async {
    final lot = widget.lot;
    await ref
        .read(inspectionListRepositoryProvider)
        .save(
          InspectionList(
            id: lot.id,
            createdAt: widget.list?.createdAt,
            content: InspectionContent(
              rooms: [
                for (final r in _rooms)
                  if (r.name.text.trim().isNotEmpty || r.lines.isNotEmpty)
                    InspectionRoom(
                      key: r.key,
                      name: r.name.text.trim().isEmpty
                          ? 'Pièce'
                          : r.name.text.trim(),
                      items: _items(r.lines),
                    ),
              ],
              keys: _items(_keys),
              meters: _items(_meters),
            ),
          ),
        );
    final furniture = _furniture;
    if (furniture != null) {
      final lots = ref.read(propertyRepositoryProvider);
      final fresh = await lots.getById(lot.id) ?? lot;
      await lots.save(
        fresh.copyWith(leaseInfo: fresh.leaseInfo.withFurniture(furniture)),
      );
    }
    if (!mounted) return;
    showMessage(context, 'Liste enregistrée');
    context.go(widget.returnTo ?? '/lots/${lot.id}');
  }

  void _moveRoom(int from, int to) => setState(() {
    _rooms.insert(to, _rooms.removeAt(from));
  });

  Widget _remove(List<_Line> lines, _Line l) => IconButton(
    tooltip: 'Retirer',
    icon: const Icon(AppIcons.close),
    onPressed: () => setState(() => lines.remove(l)),
  );

  Widget _add(String label, List<_Line> lines) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton.icon(
      onPressed: () => setState(() => lines.add(_Line(newItem('')))),
      icon: const Icon(AppIcons.add),
      label: Text(label),
    ),
  );

  Widget _room(int index, _Room r) => Column(
    key: ValueKey(r.key),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: AppTextField(controller: r.name, label: 'Pièce'),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.s),
            child: AppMenuButton<String>(
              onSelected: (v) {
                switch (v) {
                  case 'up':
                    _moveRoom(index, index - 1);
                  case 'down':
                    _moveRoom(index, index + 1);
                  case 'delete':
                    setState(() => _rooms.remove(r));
                }
              },
              items: [
                if (index > 0) AppMenuItem(value: 'up', label: 'Monter'),
                if (index < _rooms.length - 1)
                  AppMenuItem(value: 'down', label: 'Descendre'),
                AppMenuItem(
                  value: 'delete',
                  icon: AppIcons.delete,
                  label: 'Retirer la pièce',
                ),
              ],
            ),
          ),
        ],
      ),
      for (final l in r.lines)
        Padding(
          key: ValueKey(l.key),
          padding: const EdgeInsets.only(left: AppSpace.l, bottom: AppSpace.xs),
          child: TextFormField(
            controller: l.label,
            decoration: InputDecoration(
              hintText: 'Élément à contrôler',
              suffixIcon: _remove(r.lines, l),
            ),
          ),
        ),
      Padding(
        padding: const EdgeInsets.only(left: AppSpace.s),
        child: _add('Ajouter un élément', r.lines),
      ),
      const SizedBox(height: AppSpace.m),
    ],
  );

  Widget _line(
    List<_Line> lines,
    _Line l, {
    required String label,
    required String detail,
    required TextEditingController controller,
    TextInputType? keyboardType,
  }) => Row(
    key: ValueKey(l.key),
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      Expanded(
        flex: 3,
        child: AppTextField(controller: l.label, label: label),
      ),
      const SizedBox(width: AppSpace.s),
      Expanded(
        flex: 2,
        child: AppTextField(
          controller: controller,
          label: detail,
          keyboardType: keyboardType,
        ),
      ),
      Padding(
        padding: const EdgeInsets.only(bottom: AppSpace.s),
        child: _remove(lines, l),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final lot = widget.lot;
    return PageScaffold(
      title: 'Liste de contrôle',
      breadcrumbs: [
        ('Immeubles & lots', '/patrimoine'),
        (lot.name, '/lots/${lot.id}'),
      ],
      actions: [
        FilledButton(onPressed: _save, child: const Text('Enregistrer')),
      ],
      body: PageContent(
        top: AppSpace.s,
        maxWidth: AppTokens.formWidth,
        children: [
          AppHint(
            widget.list == null
                ? 'Liste proposée d’après la fiche du lot : adaptez-la une '
                      'fois, elle servira à chaque nouveau locataire.'
                : 'Cette liste sert à chaque nouveau locataire. La modifier '
                      'ne change pas les états des lieux déjà enregistrés.',
          ),
          const SectionTitle('Pièces'),
          for (final (i, r) in _rooms.indexed) _room(i, r),
          Text('Ajouter une pièce', style: context.text.labelMedium),
          const SizedBox(height: AppSpace.s),
          Wrap(
            spacing: AppSpace.s,
            runSpacing: AppSpace.s,
            children: [
              for (final type in roomSuggestions.keys)
                ActionChip(
                  label: Text(type),
                  onPressed: () =>
                      setState(() => _rooms.add(_Room(newRoom(type)))),
                ),
              ActionChip(
                label: const Text('Autre'),
                onPressed: () => setState(
                  () => _rooms.add(_Room(newRoom('Autre', name: ''))),
                ),
              ),
            ],
          ),
          const SectionTitle('Meubles'),
          if (lot.furnished)
            FurnitureEditor(
              initial: lot.leaseInfo.furniture,
              onChanged: (f) => _furniture = f,
            )
          else
            const AppHint(
              'Ce lot est loué vide. Pour faire l’inventaire des meubles, '
              'indiquez « meublé » sur sa fiche.',
            ),
          const SectionTitle('Clés et moyens d’accès'),
          for (final l in _keys)
            _line(
              _keys,
              l,
              label: 'Clé ou badge de',
              detail: 'Nombre',
              controller: l.quantity,
              keyboardType: TextInputType.number,
            ),
          _add('Ajouter une clé', _keys),
          const SectionTitle('Compteurs'),
          for (final l in _meters)
            _line(
              _meters,
              l,
              label: 'Compteur',
              detail: 'Numéro',
              controller: l.reference,
            ),
          _add('Ajouter un compteur', _meters),
        ],
      ),
    );
  }
}
