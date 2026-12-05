import 'package:flutter/material.dart';

import '../../../core/ui/form_fields.dart';
import '../models/lease_info.dart';

/// Saisie de l'inventaire du mobilier d'un logement meublé : les éléments
/// obligatoires (décret n° 2015-981) puis les autres meubles.
class FurnitureEditor extends StatefulWidget {
  const FurnitureEditor({
    super.key,
    required this.initial,
    required this.onChanged,
  });
  final List<FurnitureItem> initial;
  final ValueChanged<List<FurnitureItem>> onChanged;

  @override
  State<FurnitureEditor> createState() => _FurnitureEditorState();
}

class _Row {
  _Row({
    this.minimal,
    String label = '',
    int quantity = 1,
    String condition = '',
    this.present = true,
  }) : label = TextEditingController(text: label),
       quantity = TextEditingController(text: '$quantity'),
       condition = TextEditingController(text: condition);

  final MinimalFurniture? minimal;
  bool present;
  final TextEditingController label;
  final TextEditingController quantity;
  final TextEditingController condition;

  void dispose() {
    label.dispose();
    quantity.dispose();
    condition.dispose();
  }
}

class _FurnitureEditorState extends State<FurnitureEditor> {
  late final List<_Row> _minimal;
  final List<_Row> _others = [];

  @override
  void initState() {
    super.initState();
    _minimal = [
      for (final m in MinimalFurniture.values)
        () {
          final f = widget.initial.where((f) => f.minimal == m).firstOrNull;
          return _Row(
            minimal: m,
            label: f?.label ?? m.label,
            quantity: f?.quantity ?? 1,
            condition: f?.condition ?? '',
            present: f != null,
          );
        }(),
    ];
    for (final f in widget.initial.where((f) => f.minimal == null)) {
      _others.add(
        _Row(label: f.label, quantity: f.quantity, condition: f.condition),
      );
    }
  }

  @override
  void dispose() {
    for (final r in [..._minimal, ..._others]) {
      r.dispose();
    }
    super.dispose();
  }

  void _emit() {
    FurnitureItem item(_Row r) => FurnitureItem(
      minimal: r.minimal,
      label: r.label.text.trim(),
      quantity: int.tryParse(r.quantity.text.trim()) ?? 1,
      condition: r.condition.text.trim(),
    );
    widget.onChanged([
      for (final r in _minimal)
        if (r.present) item(r),
      for (final r in _others)
        if (r.label.text.trim().isNotEmpty) item(r),
    ]);
  }

  Widget _row(_Row r, {VoidCallback? onDelete}) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (r.minimal != null)
          Checkbox(
            value: r.present,
            onChanged: (v) {
              setState(() => r.present = v ?? false);
              _emit();
            },
          ),
        Expanded(
          flex: 5,
          child: AppTextField(
            controller: r.label,
            label: r.minimal == null ? 'Meuble' : 'Élément obligatoire',
            maxLines: 2,
            onChanged: (_) => _emit(),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 64,
          child: AppTextField(
            controller: r.quantity,
            label: 'Qté',
            keyboardType: TextInputType.number,
            onChanged: (_) => _emit(),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 3,
          child: AppTextField(
            controller: r.condition,
            label: 'État à l’entrée',
            onChanged: (_) => _emit(),
          ),
        ),
        if (onDelete != null)
          IconButton(
            tooltip: 'Retirer',
            icon: const Icon(Icons.close),
            onPressed: onDelete,
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Mobilier minimal obligatoire : cochez chaque élément présent. Tous '
        'doivent l’être pour que le logement soit juridiquement meublé.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      const SizedBox(height: 8),
      for (final r in _minimal) _row(r),
      const SizedBox(height: 8),
      Text('Autres meubles', style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 4),
      for (final r in _others)
        _row(
          r,
          onDelete: () {
            setState(() => _others.remove(r));
            _emit();
          },
        ),
      TextButton.icon(
        onPressed: () => setState(() => _others.add(_Row())),
        icon: const Icon(Icons.add),
        label: const Text('Ajouter un meuble'),
      ),
    ],
  );
}
