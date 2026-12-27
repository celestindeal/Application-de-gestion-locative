import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ui/ui.dart';
import '../models/project_note.dart';
import '../taches_providers.dart';
import 'note_dialog.dart';
import 'note_rows.dart';

/// Notes et tâches d'une fiche (immeuble, lot, locataire, chantier, emprunt,
/// société, contact). Tout ce qui s'y ajoute se retrouve dans l'onglet
/// *Tâches et notes*.
class NotesSection extends ConsumerStatefulWidget {
  const NotesSection(this.target, {super.key});
  final NoteTarget target;

  @override
  ConsumerState<NotesSection> createState() => _NotesSectionState();
}

class _NotesSectionState extends ConsumerState<NotesSection> {
  /// Notes affichées avant « Voir les … notes ».
  static const _shown = 3;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(notesOfProvider(widget.target));
    final placeOf = ref.watch(notePlaceProvider);
    // Sur un immeuble : dire de quel lot ou de quel chantier il s'agit.
    String? place(ProjectNote n) =>
        n.subject == widget.target.subject ? null : placeOf(n.target).name;
    final todos = all.where((n) => n.isOpen).toList()
      ..sort(ProjectNote.byDueDate);
    final notes = all.where((n) => !n.isOpen).toList()
      ..sort(ProjectNote.pinnedFirst);
    final visible = _expanded ? notes : notes.take(_shown).toList();
    return AppSection(
      title: 'Notes et tâches',
      action: OutlinedButton.icon(
        onPressed: () => addNote(context, target: widget.target),
        icon: const Icon(AppIcons.add),
        label: const Text('Ajouter'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (all.isEmpty)
            const AppHint(
              'Un échange, une panne, un devis à demander : notez-le ici, '
              'vous le retrouverez dans l’onglet Tâches et notes.',
            ),
          for (final (i, n) in todos.indexed)
            TodoRow(note: n, first: i == 0, place: place(n)),
          for (final (i, n) in visible.indexed)
            NoteRow(note: n, first: todos.isEmpty && i == 0, place: place(n)),
          if (visible.length < notes.length)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() => _expanded = true),
                child: Text('Voir les ${notes.length} notes'),
              ),
            ),
        ],
      ),
    );
  }
}
