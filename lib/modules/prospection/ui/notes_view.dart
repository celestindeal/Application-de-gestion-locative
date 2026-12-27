import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../patrimoine/models/building.dart';
import '../../taches/models/project_note.dart';
import '../../taches/taches_providers.dart';
import '../../taches/ui/note_dialog.dart';
import '../../taches/ui/note_files.dart';
import '../../taches/ui/note_rows.dart';
import '../models/opportunity.dart';
import '../project_service.dart';
import '../prospection_providers.dart';
import 'visit_page.dart';

/// Notes d'une piste, sur sa page (onglet *Projet*) : saisie rapide, choses à
/// faire, notes et visites par date. Les notes des autres fiches passent par
/// `NotesSection` ; toutes se retrouvent dans l'onglet *Tâches et notes*.
class NotesView extends ConsumerStatefulWidget {
  const NotesView({super.key, required this.building});
  final Building building;

  @override
  ConsumerState<NotesView> createState() => _NotesViewState();
}

class _NotesViewState extends ConsumerState<NotesView>
    with AutomaticKeepAliveClientMixin {
  /// Notes affichées avant « Voir les … notes » : l'étude suit, la liste
  /// reste courte.
  static const _shown = 5;

  final _search = TextEditingController();
  bool _expanded = false;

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
    final all = ref.watch(notesOfProvider(NoteTarget.building(b.id)));
    final placeOf = ref.watch(notePlaceProvider);
    // Note sur un lot, un chantier ou un emprunt de la piste : le dire.
    String? place(ProjectNote n) =>
        n.subject == null ? null : placeOf(n.target).name;
    final opportunity = ref.watch(opportunityOfBuildingProvider(b.id));
    final query = _search.text.trim().toLowerCase();
    bool matches(String text) =>
        query.isEmpty || text.toLowerCase().contains(query);
    final notes = all.where((n) => matches(n.text)).toList();
    final todos = notes.where((n) => n.isOpen).toList()
      ..sort(ProjectNote.byDueDate);
    // Notes et visites mêlées, les épinglées d'abord, puis par date.
    final journal =
        <({DateTime date, bool pinned, ProjectNote? note, Visit? visit})>[
          for (final n in notes)
            if (!n.isOpen)
              (date: n.day, pinned: n.pinned, note: n, visit: null),
          for (final v in opportunity?.visits ?? const <Visit>[])
            if (matches(v.notes))
              (date: v.date, pinned: false, note: null, visit: v),
        ]..sort(
          (x, y) => x.pinned != y.pinned
              ? (x.pinned ? -1 : 1)
              : y.date.compareTo(x.date),
        );
    final visible = _expanded || query.isNotEmpty
        ? journal
        : journal.take(_shown).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSection(
          title: 'Notes',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Composer(building: b),
              const SizedBox(height: AppSpace.l),
              if (all.length > _shown || query.isNotEmpty) ...[
                AppSearchField(
                  controller: _search,
                  hint: 'Rechercher dans les notes',
                  onChanged: () => setState(() {}),
                ),
                const SizedBox(height: AppSpace.m),
              ],
              for (final (i, n) in todos.indexed)
                TodoRow(note: n, first: i == 0, place: place(n)),
              for (final (i, e) in visible.indexed)
                if (e.note case final n?)
                  NoteRow(
                    note: n,
                    first: todos.isEmpty && i == 0,
                    place: place(n),
                  )
                else if (e.visit case final v?)
                  JournalRow(
                    first: todos.isEmpty && i == 0,
                    head: ['Visite', Dates.long(v.date)],
                    text: v.notes,
                    onTap: () =>
                        editVisit(context, ref, opportunity!, visit: v),
                  ),
              if (todos.isEmpty && journal.isEmpty)
                AppHint(
                  query.isNotEmpty
                      ? 'Aucune note ne correspond.'
                      : 'Impressions, échanges avec l’agence, idées de travaux '
                            'ou de découpage : tout ce que vous notez reste '
                            'avec la piste.',
                ),
              if (visible.length < journal.length)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => setState(() => _expanded = true),
                    child: Text('Voir les ${journal.length} notes'),
                  ),
                ),
            ],
          ),
        ),
        SizedBox(height: context.sectionGap),
        AppSection(
          title: 'Visite',
          action: opportunity == null
              ? null
              : TextButton.icon(
                  onPressed: () => editVisit(context, ref, opportunity),
                  icon: const Icon(AppIcons.visit),
                  label: const Text('Ajouter une visite'),
                ),
          child: _VisitSheetRow(building: b),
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

/// Saisie rapide, toujours en haut des notes.
class _Composer extends ConsumerStatefulWidget {
  const _Composer({required this.building});
  final Building building;

  @override
  ConsumerState<_Composer> createState() => _ComposerState();
}

class _ComposerState extends ConsumerState<_Composer> {
  final _text = TextEditingController();
  NoteKind _kind = NoteKind.note;
  DateTime? _due;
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
      await saveNote(
        ref,
        ProjectNote(
          id: const Uuid().v4(),
          buildingId: widget.building.id,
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
      if (_kind == NoteKind.aFaire)
        DateField(
          label: 'Pour le',
          value: _due,
          clearable: true,
          onChanged: (d) => setState(() => _due = d),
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
          // Le bouton plein de la page est l'étape suivante du projet : un
          // seul par écran.
          OutlinedButton(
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
