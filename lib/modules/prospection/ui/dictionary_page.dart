import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ui/ui.dart';
import '../listing_providers.dart';
import '../logic/listing_catalog.dart';
import '../models/study_settings.dart';
import 'zone_bar.dart';

const dictionaryPath = '/prospection/annonces/dictionnaire';

/// Expressions cherchées dans le texte des annonces, modifiables.
class DictionaryPage extends ConsumerWidget {
  const DictionaryPage({super.key});

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    FindingType type,
    List<String> current,
  ) async {
    final result = await showDialog<List<String>>(
      context: context,
      builder: (_) => _ExpressionsDialog(type: type, current: current),
    );
    if (result == null) return;
    await updateStudySettings(ref.read(studySettingsRepositoryProvider), (s) {
      final next = {...s.dictionary};
      result.join('|') == type.expressions.join('|')
          ? next.remove(type.key)
          : next[type.key] = result;
      return s.copyWith(dictionary: next);
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dictionary =
        (ref.watch(studySettingsProvider).value ?? StudySettings()).dictionary;
    return PageScaffold(
      title: 'Dictionnaire de lecture',
      breadcrumbs: const [
        ('Prospection', '/prospection'),
        ('Réglages', prospectSettingsPath),
      ],
      maxWidth: AppTokens.formWidth,
      children: [
        const AppHint(
          'Accents, pluriels et majuscules sont ignorés ; « sans garage » ou '
          '« aucune cave » ne comptent pas.',
        ),
        for (final family in FindingFamily.values)
          AppSection(
            title: family.label,
            child: Column(
              children: [
                for (final t in findingCatalog)
                  if (t.family == family)
                    AppListRow(
                      title: t.label,
                      subtitle: [
                        (dictionary[t.key] ?? t.expressions).join(', '),
                        if (dictionary.containsKey(t.key)) 'Modifié',
                      ].join('\n'),
                      onTap: () => _edit(
                        context,
                        ref,
                        t,
                        dictionary[t.key] ?? t.expressions,
                      ),
                    ),
              ],
            ),
          ),
      ],
    );
  }
}

class _ExpressionsDialog extends StatefulWidget {
  const _ExpressionsDialog({required this.type, required this.current});
  final FindingType type;
  final List<String> current;

  @override
  State<_ExpressionsDialog> createState() => _ExpressionsDialogState();
}

class _ExpressionsDialogState extends State<_ExpressionsDialog> {
  late final _text = TextEditingController(text: widget.current.join('\n'));

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.type.label),
    content: SizedBox(
      width: AppSize.reading,
      child: AppTextField(
        controller: _text,
        label: 'Une expression par ligne',
        maxLines: 10,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, widget.type.expressions),
        child: const Text('Valeurs de départ'),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, [
          for (final e in _text.text.split('\n'))
            if (e.trim().isNotEmpty) e.trim(),
        ]),
        child: const Text('Enregistrer'),
      ),
    ],
  );
}
