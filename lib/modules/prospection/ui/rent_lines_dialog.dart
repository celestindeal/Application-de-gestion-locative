import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../models/simulation.dart';

class _Line {
  _Line(RentLine l)
    : label = TextEditingController(text: l.label),
      surface = TextEditingController(
        text: l.surface == null ? '' : Pct.toInput(l.surface!),
      ),
      rent = TextEditingController(
        text: l.rentCents == 0 ? '' : Money.toInput(l.rentCents),
      );
  final TextEditingController label;
  final TextEditingController surface;
  final TextEditingController rent;

  RentLine get value => RentLine(
    label: label.text.trim(),
    surface: Pct.parse(surface.text),
    rentCents: Money.parse(rent.text) ?? 0,
  );

  void dispose() {
    label.dispose();
    surface.dispose();
    rent.dispose();
  }
}

/// Détaille les loyers logement par logement, tels qu'ils seraient loués dans
/// ce scénario. Renvoie les lignes, ou null si annulé.
Future<List<RentLine>?> editRentLines(
  BuildContext context,
  List<RentLine> lines,
) => showDialog<List<RentLine>>(
  context: context,
  builder: (_) => _RentLinesDialog(lines),
);

class _RentLinesDialog extends StatefulWidget {
  const _RentLinesDialog(this.initial);
  final List<RentLine> initial;

  @override
  State<_RentLinesDialog> createState() => _RentLinesDialogState();
}

class _RentLinesDialogState extends State<_RentLinesDialog> {
  late final List<_Line> _lines = [for (final l in widget.initial) _Line(l)];

  @override
  void dispose() {
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final values = [for (final l in _lines) l.value];
    final total = values.fold<int>(0, (s, l) => s + l.rentCents);
    final numbers = [FilteringTextInputFormatter.allow(RegExp(r'[0-9,. ]'))];
    Widget number(TextEditingController c, String label, String suffix) =>
        AppTextField(
          controller: c,
          label: label,
          suffixText: suffix,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: numbers,
          onChanged: (_) => setState(() {}),
        );
    return AlertDialog(
      title: const Text('Loyers par logement'),
      scrollable: true,
      content: SizedBox(
        width: AppSize.narrowContent,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppHint(
              'Les logements tels que vous les loueriez dans ce scénario, '
              'loyers mensuels hors charges.',
            ),
            for (final (i, l) in _lines.indexed)
              Row(
                key: ObjectKey(l),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: FieldRow(
                      children: [
                        AppTextField(
                          controller: l.label,
                          label: 'Logement',
                          hint: 'Ex. T2, 1er étage',
                        ),
                        number(l.surface, 'Surface', 'm²'),
                        number(l.rent, _perSqm(values[i]), '€'),
                      ],
                    ),
                  ),
                  Padding(
                    // Hauteur du libellé (20 px) et de son espacement.
                    padding: const EdgeInsets.only(
                      top: AppSpace.s + 20 + AppSpace.xs,
                    ),
                    child: IconButton(
                      tooltip: 'Retirer',
                      onPressed: () => setState(() {
                        // Libéré après l'image : ses champs s'affichent
                        // encore.
                        final gone = _lines.removeAt(i);
                        WidgetsBinding.instance.addPostFrameCallback(
                          (_) => gone.dispose(),
                        );
                      }),
                      icon: const Icon(AppIcons.close),
                    ),
                  ),
                ],
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(
                  () => _lines.add(_Line(const RentLine(label: ''))),
                ),
                icon: const Icon(AppIcons.add),
                label: const Text('Ajouter un logement'),
              ),
            ),
            InfoRow('Total par mois', Money.format(total)),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, [
            for (final l in values)
              if (l.label.isNotEmpty || l.rentCents > 0) l,
          ]),
          child: const Text('Utiliser ce total'),
        ),
      ],
    );
  }

  /// Libellé du loyer, avec son prix au m² dès qu'il est calculable.
  static String _perSqm(RentLine l) => l.rentCents == 0 || (l.surface ?? 0) <= 0
      ? 'Loyer HC'
      : 'Loyer HC (${Money.format((l.rentCents / l.surface!).round())}/m²)';
}
