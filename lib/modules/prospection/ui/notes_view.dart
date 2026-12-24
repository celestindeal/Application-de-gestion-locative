import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../../data/providers.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../../patrimoine/ui/building_style.dart';
import '../models/opportunity.dart';
import '../models/project_note.dart';
import '../project_service.dart';
import '../prospection_providers.dart';
import 'note_files.dart';
import 'visit_page.dart';

/// Carnet : saisie rapide, choses à faire, notes et visites par date.
///
/// Avec [building], celui d'un projet ; sans, celui de toute la prospection
/// (notes générales comprises), dans l'onglet *Carnet*.
class NotesView extends ConsumerStatefulWidget {
  const NotesView({super.key, this.building});
  final Building? building;

  @override
  ConsumerState<NotesView> createState() => _NotesViewState();
}

class _NotesViewState extends ConsumerState<NotesView>
    with AutomaticKeepAliveClientMixin {
  final _search = TextEditingController();

  /// Une note en cours de saisie survit au changement d'onglet.
  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final b = widget.building;
    final all = b == null
        ? ref.watch(activeNotesProvider)
        : ref.watch(notesOfBuildingProvider(b.id));
    final buildings = {
      for (final x in ref.watch(buildingsProvider).value ?? const <Building>[])
        x.id: x,
    };
    final opportunity = b == null
        ? null
        : ref.watch(opportunityOfBuildingProvider(b.id));
    final query = _search.text.trim().toLowerCase();
    bool matches(String text, String? buildingId) =>
        query.isEmpty ||
        text.toLowerCase().contains(query) ||
        (buildings[buildingId]?.name.toLowerCase().contains(query) ?? false);
    final notes = all.where((n) => matches(n.text, n.buildingId)).toList();
    final todos = notes.where((n) => n.isOpen).toList()
      ..sort(ProjectNote.byDueDate);
    // Notes et visites mêlées, les épinglées d'abord, puis par date.
    final journal =
        <({DateTime date, bool pinned, ProjectNote? note, Visit? visit})>[
          for (final n in notes)
            if (!n.isOpen)
              (date: n.date, pinned: n.pinned, note: n, visit: null),
          for (final v in opportunity?.visits ?? const <Visit>[])
            if (matches(v.notes, b?.id))
              (date: v.date, pinned: false, note: null, visit: v),
        ]..sort(
          (x, y) => x.pinned != y.pinned
              ? (x.pinned ? -1 : 1)
              : y.date.compareTo(x.date),
        );
    String? projectOf(ProjectNote n) => b != null
        ? null
        : n.buildingId == null
        ? 'Général'
        : buildings[n.buildingId]?.name;

    return PageContent(
      top: AppSpace.l,
      spacing: context.sectionGap,
      maxWidth: AppTokens.formWidth,
      children: [
        _Composer(building: b),
        if (b != null) _VisitSheetRow(building: b),
        if (all.length > 5 || query.isNotEmpty)
          AppSearchField(
            controller: _search,
            hint: 'Rechercher dans le carnet',
            onChanged: () => setState(() {}),
          ),
        if (todos.isNotEmpty)
          AppSection(
            title: 'À faire',
            child: Column(
              children: [
                for (final (i, n) in todos.indexed)
                  TodoRow(note: n, first: i == 0, project: projectOf(n)),
              ],
            ),
          ),
        AppSection(
          title: 'Carnet',
          action: opportunity == null
              ? null
              : TextButton.icon(
                  onPressed: () => editVisit(context, ref, opportunity),
                  icon: const Icon(AppIcons.visit),
                  label: const Text('Ajouter une visite'),
                ),
          child: journal.isEmpty
              ? AppHint(
                  query.isNotEmpty
                      ? 'Aucune note ne correspond.'
                      : b == null
                      ? 'Vos notes sur les projets, les secteurs, les agences '
                            'apparaîtront ici.'
                      : 'Impressions, échanges avec l’agence, idées de '
                            'travaux ou de découpage : tout ce que vous notez '
                            'reste avec le projet.',
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, e) in journal.indexed)
                      if (e.note case final n?)
                        _JournalRow(
                          first: i == 0,
                          head: [
                            if (n.pinned) 'Épinglée',
                            n.kind == NoteKind.aFaire ? 'Fait' : n.kind.label,
                            Dates.long(n.doneDate ?? n.date),
                            ?projectOf(n),
                          ],
                          text: n.text,
                          files: n.files,
                          onTap: () => editNote(context, ref, n),
                        )
                      else if (e.visit case final v?)
                        _JournalRow(
                          first: i == 0,
                          head: ['Visite', Dates.long(v.date)],
                          text: v.notes,
                          onTap: () =>
                              editVisit(context, ref, opportunity!, visit: v),
                        ),
                  ],
                ),
        ),
      ],
    );
  }
}

/// Accès à la grille de visite, avec son avancement.
class _VisitSheetRow extends ConsumerWidget {
  const _VisitSheetRow({required this.building});
  final Building building;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AppListRow(
    first: true,
    icon: AppIcons.inspection,
    title: 'Grille de visite',
    subtitle: visitSheetSummary(ref.watch(visitSheetProvider(building.id))),
    trailing: const Icon(AppIcons.chevron),
    onTap: () => context.go('/prospection/projets/${building.id}/visite'),
  );
}

/// Saisie rapide, toujours en haut du carnet.
class _Composer extends ConsumerStatefulWidget {
  const _Composer({this.building});
  final Building? building;

  @override
  ConsumerState<_Composer> createState() => _ComposerState();
}

class _ComposerState extends ConsumerState<_Composer> {
  final _text = TextEditingController();
  NoteKind _kind = NoteKind.note;
  DateTime? _due;
  String? _buildingId;
  List<NewNoteFile> _files = const [];
  bool _saving = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    if (_text.text.trim().isEmpty && _files.isEmpty) {
      showMessage(context, 'Écrivez une note ou joignez une photo');
      return;
    }
    setState(() => _saving = true);
    try {
      await _saveNote(
        ref,
        ProjectNote(
          id: const Uuid().v4(),
          buildingId: widget.building?.id ?? _buildingId,
          kind: _kind,
          text: _text.text.trim(),
          dueDate: _kind == NoteKind.aFaire ? _due : null,
          files: [for (final f in _files) f.file],
        ),
        _files,
      );
      if (!mounted) return;
      setState(() {
        _text.clear();
        _files = const [];
        _due = null;
      });
    } catch (e) {
      if (mounted) {
        showMessage(context, 'Enregistrement impossible : $e', error: true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Align(
        alignment: Alignment.centerLeft,
        child: AppSegments<NoteKind>(
          value: _kind,
          items: {for (final k in NoteKind.values) k: k.label},
          onChanged: (k) => setState(() => _kind = k),
        ),
      ),
      AppTextField(
        controller: _text,
        label: _kind == NoteKind.aFaire ? 'Que faut-il faire ?' : 'Texte',
        hint: switch (_kind) {
          NoteKind.note => 'Ce que vous voyez, ce qui vous fait hésiter…',
          NoteKind.appel => 'Avec qui, ce qui a été dit, la suite…',
          NoteKind.idee => 'Diviser, meubler, surélever, louer autrement…',
          NoteKind.aFaire => 'Rappeler l’agence, demander un devis…',
        },
        maxLines: 6,
      ),
      if (widget.building == null || _kind == NoteKind.aFaire)
        FieldRow(
          children: [
            if (widget.building == null)
              _ProjectField(
                value: _buildingId,
                onChanged: (v) => setState(() => _buildingId = v),
              ),
            if (_kind == NoteKind.aFaire)
              DateField(
                label: 'Pour le',
                value: _due,
                clearable: true,
                onChanged: (d) => setState(() => _due = d),
              ),
          ],
        ),
      if (_files.isNotEmpty) ...[
        NoteFiles(
          added: _files,
          onRemove: (f) => setState(
            () => _files = _files.where((x) => x.file.id != f.id).toList(),
          ),
        ),
        const SizedBox(height: AppSpace.s),
      ],
      Row(
        children: [
          // Dans le carnet général, le bouton plein de la page est « Nouvelle
          // piste » : un seul par écran.
          if (widget.building == null)
            OutlinedButton(
              onPressed: _saving ? null : _add,
              child: const Text('Ajouter'),
            )
          else
            FilledButton(
              onPressed: _saving ? null : _add,
              child: const Text('Ajouter'),
            ),
          const SizedBox(width: AppSpace.s),
          OutlinedButton.icon(
            onPressed: () async {
              final f = await pickNoteFile(context);
              if (f != null && mounted) setState(() => _files = [..._files, f]);
            },
            icon: const Icon(AppIcons.photo),
            label: const Text('Photo ou PDF'),
          ),
        ],
      ),
    ],
  );
}

/// Projet d'une note, « Général » compris.
class _ProjectField extends ConsumerWidget {
  const _ProjectField({required this.value, required this.onChanged});
  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final projects = ref.watch(projectBuildingsProvider);
    final current = value == null
        ? null
        : ref.watch(buildingProvider(value!))?.name;
    return AppDropdown<String?>(
      label: 'Projet',
      value: value,
      items: {
        null: 'Général',
        // Projet acquis depuis : il reste proposé pour sa note.
        value: ?current,
        for (final p in projects) p.id: p.name,
      },
      onChanged: onChanged,
    );
  }
}

/// Une note ou une visite : nature et date, texte entier, pièces.
class _JournalRow extends StatelessWidget {
  const _JournalRow({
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

/// Une chose à faire : la cocher, l'ouvrir.
class TodoRow extends ConsumerWidget {
  const TodoRow({
    super.key,
    required this.note,
    this.first = false,
    this.project,
  });
  final ProjectNote note;
  final bool first;

  /// Nom du projet, si la liste en mélange plusieurs.
  final String? project;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = note;
    final late = n.isLateAt(DateTime.now());
    return AppListRow(
      first: first,
      leading: IconButton(
        tooltip: 'Marquer comme fait',
        onPressed: () => ref
            .read(projectNoteRepositoryProvider)
            .save(n.withDone(DateUtils.dateOnly(DateTime.now()))),
        icon: const Icon(AppIcons.todo),
      ),
      title: n.text.isEmpty ? n.kind.label : n.text,
      subtitle: [
        ?project,
        if (n.dueDate != null)
          '${late ? 'En retard : ' : 'Pour le '}${Dates.day(n.dueDate!)}',
      ].join(' · '),
      subtitleTone: late ? AppTone.bad : AppTone.neutral,
      onTap: () => editNote(context, ref, n),
    );
  }
}

/// Enregistre les nouvelles pièces sur l'appareil, puis la note.
Future<void> _saveNote(
  WidgetRef ref,
  ProjectNote note,
  List<NewNoteFile> added,
) async {
  final store = ref.read(fileStoreProvider);
  final notes = ref.read(projectNoteRepositoryProvider);
  for (final f in added) {
    await store.add(f.file.id, f.bytes);
  }
  await notes.save(note);
}

/// Modifie ou supprime une note, dans une fenêtre.
Future<void> editNote(
  BuildContext context,
  WidgetRef ref,
  ProjectNote note,
) async {
  final text = TextEditingController(text: note.text);
  var kind = note.kind;
  var date = note.date;
  var due = note.dueDate;
  var done = note.doneDate;
  var pinned = note.pinned;
  var buildingId = note.buildingId;
  var files = note.files;
  var added = const <NewNoteFile>[];
  final result = await showDialog<String>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (dialog, setState) => AlertDialog(
        title: const Text('Note'),
        scrollable: true,
        content: SizedBox(
          width: AppSize.fieldRow,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FieldRow(
                children: [
                  AppDropdown<NoteKind>(
                    label: 'Nature',
                    value: kind,
                    items: {for (final k in NoteKind.values) k: k.label},
                    onChanged: (v) => setState(() => kind = v ?? kind),
                  ),
                  _ProjectField(
                    value: buildingId,
                    onChanged: (v) => setState(() => buildingId = v),
                  ),
                ],
              ),
              AppTextField(controller: text, label: 'Texte', maxLines: 10),
              FieldRow(
                children: [
                  DateField(
                    label: 'Date',
                    value: date,
                    onChanged: (d) => setState(() => date = d ?? date),
                  ),
                  if (kind == NoteKind.aFaire)
                    DateField(
                      label: 'Pour le',
                      value: due,
                      clearable: true,
                      onChanged: (d) => setState(() => due = d),
                    ),
                ],
              ),
              if (kind == NoteKind.aFaire)
                AppCheck(
                  title: 'Fait',
                  value: done != null,
                  onChanged: (v) => setState(
                    () => done = v ? DateUtils.dateOnly(DateTime.now()) : null,
                  ),
                ),
              AppCheck(
                title: 'Épingler en haut du carnet',
                value: pinned,
                onChanged: (v) => setState(() => pinned = v),
              ),
              const SizedBox(height: AppSpace.s),
              NoteFiles(
                files: files,
                added: added,
                onRemove: (f) => setState(() {
                  files = files.where((x) => x.id != f.id).toList();
                  added = added.where((x) => x.file.id != f.id).toList();
                }),
              ),
              const SizedBox(height: AppSpace.s),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final f = await pickNoteFile(dialog);
                    if (f != null && dialog.mounted) {
                      setState(() => added = [...added, f]);
                    }
                  },
                  icon: const Icon(AppIcons.photo),
                  label: const Text('Photo ou PDF'),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, 'delete'),
            child: const Text('Supprimer'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, 'save'),
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    ),
  );
  final body = text.text.trim();
  text.dispose();
  if (result == null || !context.mounted) return;
  if (result == 'delete') {
    final ok = await confirmDialog(
      context,
      title: 'Supprimer cette note ?',
      message: 'Cette action est définitive.',
      confirmLabel: 'Supprimer',
      destructive: true,
    );
    if (ok) await ref.read(projectNoteRepositoryProvider).delete(note.id);
    return;
  }
  try {
    await _saveNote(
      ref,
      ProjectNote(
        id: note.id,
        buildingId: buildingId,
        kind: kind,
        text: body,
        date: date,
        dueDate: kind == NoteKind.aFaire ? due : null,
        doneDate: kind == NoteKind.aFaire ? done : null,
        pinned: pinned,
        files: [...files, for (final f in added) f.file],
        createdAt: note.createdAt,
      ),
      added,
    );
  } catch (e) {
    if (context.mounted) {
      showMessage(context, 'Enregistrement impossible : $e', error: true);
    }
  }
}

/// Ajoute ([visit] null), modifie ou supprime une visite de la piste.
Future<void> editVisit(
  BuildContext context,
  WidgetRef ref,
  Opportunity opportunity, {
  Visit? visit,
}) async {
  var date = visit?.date ?? DateUtils.dateOnly(DateTime.now());
  final notes = TextEditingController(text: visit?.notes ?? '');
  final result = await showDialog<String>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (dialog, setState) => AlertDialog(
        title: Text(visit == null ? 'Nouvelle visite' : 'Visite'),
        scrollable: true,
        content: SizedBox(
          width: AppSize.reading,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DateField(
                label: 'Date',
                value: date,
                onChanged: (d) => setState(() => date = d ?? date),
              ),
              AppTextField(
                controller: notes,
                label: 'Impressions, points à vérifier',
                maxLines: 8,
              ),
            ],
          ),
        ),
        actions: [
          if (visit != null)
            TextButton(
              onPressed: () => Navigator.pop(dialog, 'delete'),
              child: const Text('Supprimer'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, 'save'),
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    ),
  );
  final text = notes.text.trim();
  notes.dispose();
  if (result == null) return;
  final o = opportunity;
  final updated = o.copyWith(
    visits: [
      ...o.visits.where((v) => !identical(v, visit)),
      if (result == 'save') Visit(date: date, notes: text),
    ],
  );
  await ref.read(opportunityRepositoryProvider).save(updated);
  // Première visite : la piste passe automatiquement à « Visité ».
  if (o.status == OpportunityStatus.repere && result == 'save') {
    await ref
        .read(projectStoreProvider)
        .setStatus(updated, OpportunityStatus.visite);
  }
}

/// Résumé du carnet sur l'onglet Projet : choses à faire, grille de visite,
/// dernières notes.
class NotesSummary extends ConsumerWidget {
  const NotesSummary({super.key, required this.building, required this.visits});
  final Building building;
  final List<Visit> visits;

  static const _max = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final b = building;
    final notes = ref.watch(notesOfBuildingProvider(b.id));
    final todos = notes.where((n) => n.isOpen).toList()
      ..sort(ProjectNote.byDueDate);
    final latest = <(DateTime, String, String)>[
      for (final n in notes)
        if (!n.isOpen) (n.date, n.kind.label, n.headline),
      for (final v in visits)
        (v.date, 'Visite', v.notes.trim().split('\n').first),
    ]..sort((x, y) => y.$1.compareTo(x.$1));
    void open() => context.go(buildingPath(b, tab: 'notes'));
    return AppSection(
      title: 'Carnet',
      action: TextButton.icon(
        onPressed: open,
        icon: const Icon(AppIcons.edit),
        label: const Text('Noter'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _VisitSheetRow(building: b),
          for (final n in todos.take(_max)) TodoRow(note: n),
          for (final (date, kind, text) in latest.take(_max))
            AppListRow(
              title: text.isEmpty ? kind : text,
              subtitle: '$kind · ${Dates.day(date)}',
              onTap: open,
            ),
        ],
      ),
    );
  }
}
