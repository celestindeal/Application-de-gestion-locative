import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../acquisition/ui/acquisition_actions.dart';
import '../models/project_note.dart';
import '../taches_providers.dart';
import 'note_dialog.dart';
import 'note_files.dart';

/// Échéance à droite d'une ligne : la date et le temps qui reste, abrégés sur
/// iPhone pour laisser la place au texte.
class DueDate extends StatelessWidget {
  const DueDate(this.date, {super.key, this.late = false});
  final DateTime date;
  final bool late;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      AmountText(context.isWide ? Dates.day(date) : Dates.dayMonth(date)),
      AmountText(
        context.isWide
            ? relativeDays(date)
            : relativeDays(date).replaceFirst('en retard de', 'il y a'),
        style: context.text.bodySmall?.copyWith(
          color: late ? context.colors.bad : null,
        ),
      ),
    ],
  );
}

/// Une chose à faire : la cocher, l'ouvrir.
class TodoRow extends ConsumerWidget {
  const TodoRow({
    super.key,
    required this.note,
    this.first = false,
    this.place,
    this.openable = false,
  });
  final ProjectNote note;
  final bool first;

  /// Ce qu'elle concerne, si la liste mélange plusieurs éléments.
  final String? place;
  final bool openable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = note;
    final done = n.doneDate;
    return AppListRow(
      first: first,
      leading: IconButton(
        tooltip: done == null ? 'Marquer comme fait' : 'Remettre à faire',
        onPressed: () => ref
            .read(projectNoteRepositoryProvider)
            .save(
              n.withDone(
                done == null ? DateUtils.dateOnly(DateTime.now()) : null,
              ),
            ),
        icon: Icon(done == null ? AppIcons.todo : AppIcons.done),
      ),
      title: n.text.isEmpty ? n.kind.label : n.text,
      subtitle: [
        ?place,
        if (done != null) 'Fait le ${Dates.day(done)}',
      ].join(' · '),
      below: n.files.isEmpty ? null : NoteFiles(files: n.files),
      trailing: done != null || n.dueDate == null
          ? null
          : DueDate(n.dueDate!, late: n.isLateAt(DateTime.now())),
      onTap: () => editNote(context, n, openable: openable),
    );
  }
}

/// Une note : nature et date, texte entier, pièces.
class NoteRow extends StatelessWidget {
  const NoteRow({
    super.key,
    required this.note,
    this.first = false,
    this.place,
    this.openable = false,
  });
  final ProjectNote note;
  final bool first;
  final String? place;
  final bool openable;

  @override
  Widget build(BuildContext context) {
    final n = note;
    return JournalRow(
      first: first,
      head: [
        if (n.pinned) 'Épinglée',
        n.isTask ? 'Fait' : n.kind.label,
        Dates.long(n.day),
        ?place,
      ],
      text: n.text,
      files: n.files,
      onTap: () => editNote(context, n, openable: openable),
    );
  }
}

/// Une entrée datée : note, visite…
class JournalRow extends StatelessWidget {
  const JournalRow({
    super.key,
    required this.first,
    required this.head,
    required this.text,
    required this.onTap,
    this.files = const [],
  });
  final bool first;
  final List<String> head;
  final String text;
  final List<NoteFile> files;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => AppRow(
    topLine: first,
    onTap: onTap,
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpace.s,
      vertical: AppSpace.m,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(head.join(' · '), style: context.text.bodySmall),
        if (text.isNotEmpty) Text(text, style: context.text.bodyMedium),
        if (files.isNotEmpty) ...[
          const SizedBox(height: AppSpace.s),
          NoteFiles(files: files),
        ],
      ],
    ),
  );
}
