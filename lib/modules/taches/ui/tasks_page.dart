import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/ui/ui.dart';
import '../follow_up.dart';
import '../logic/task_items.dart';
import '../models/project_note.dart';
import '../taches_providers.dart';
import 'note_dialog.dart';
import 'note_rows.dart';

/// Tout ce qu'il reste à faire, et toutes les notes, quel que soit l'endroit
/// de l'application où elles ont été écrites.
class TasksPage extends ConsumerStatefulWidget {
  const TasksPage({super.key, this.initialTab});
  final String? initialTab;

  @override
  ConsumerState<TasksPage> createState() => _TasksPageState();
}

class _TasksPageState extends ConsumerState<TasksPage> {
  /// Domaine affiché, commun aux deux onglets (null = tout).
  TaskDomain? _domain;

  @override
  Widget build(BuildContext context) {
    void note() => addNote(context);
    return DefaultTabController(
      key: ValueKey(widget.initialTab),
      length: 2,
      initialIndex: widget.initialTab == 'notes' ? 1 : 0,
      child: PageScaffold(
        title: 'Tâches et notes',
        actions: [
          if (context.isWide)
            TextButton.icon(
              onPressed: note,
              icon: const Icon(AppIcons.note),
              label: const Text('Ajouter une note'),
            )
          else
            IconButton(
              tooltip: 'Ajouter une note',
              onPressed: note,
              icon: const Icon(AppIcons.note, size: AppSize.iconTouch),
            ),
        ],
        primary: PrimaryAction(
          label: 'Ajouter une tâche',
          onPressed: () => addNote(context, kind: NoteKind.aFaire),
        ),
        tabs: const ['À faire', 'Notes'],
        body: TabBarView(
          children: [
            _TasksView(
              domain: _domain,
              onDomain: (d) => setState(() => _domain = d),
            ),
            _AllNotesView(
              domain: _domain,
              onDomain: (d) => setState(() => _domain = d),
            ),
          ],
        ),
      ),
    );
  }
}

/// Filtres par domaine, sur une ligne qui défile sur iPhone. Seuls les
/// domaines présents sont proposés.
class _Domains extends StatelessWidget {
  const _Domains({
    required this.present,
    required this.value,
    required this.onChanged,
  });
  final Set<TaskDomain> present;
  final TaskDomain? value;
  final ValueChanged<TaskDomain?> onChanged;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      spacing: AppSpace.s,
      children: [
        ChoiceChip(
          label: const Text('Tout'),
          selected: value == null,
          onSelected: (_) => onChanged(null),
        ),
        for (final d in TaskDomain.values)
          if (present.contains(d))
            ChoiceChip(
              label: Text(d.label),
              selected: value == d,
              onSelected: (_) => onChanged(d),
            ),
      ],
    ),
  );
}

class _TasksView extends ConsumerStatefulWidget {
  const _TasksView({required this.domain, required this.onDomain});
  final TaskDomain? domain;
  final ValueChanged<TaskDomain?> onDomain;

  @override
  ConsumerState<_TasksView> createState() => _TasksViewState();
}

class _TasksViewState extends ConsumerState<_TasksView> {
  bool _showDone = false;

  @override
  Widget build(BuildContext context) {
    final place = ref.watch(notePlaceProvider);
    final open = ref.watch(allTasksProvider);
    final done = ref
        .watch(scopedNotesProvider)
        .where((n) => n.isTask && !n.isOpen)
        .toList();
    if (open.isEmpty && done.isEmpty) {
      return EmptyState(
        icon: AppIcons.tasks,
        title: 'Rien à faire',
        message:
            'Notez ici ce qu’il vous reste à faire : une piste à rappeler, un '
            'devis à demander, un locataire à recontacter. Les loyers en '
            'retard, les factures et les échéances de chantier s’ajoutent '
            'tout seuls.',
        action: OutlinedButton(
          onPressed: () => addNote(context, kind: NoteKind.aFaire),
          child: const Text('Ajouter une tâche'),
        ),
      );
    }
    final present = {for (final t in open) t.domain};
    final domain = present.contains(widget.domain) ? widget.domain : null;
    final shown = open.where((t) => domain == null || t.domain == domain);
    final groups = groupTasks(shown, DateTime.now());
    final doneShown =
        done
            .where((n) => domain == null || place(n.target).domain == domain)
            .toList()
          ..sort((a, b) => b.doneDate!.compareTo(a.doneDate!));

    return PageContent(
      top: AppSpace.m,
      spacing: context.sectionGap,
      maxWidth: AppSize.wideContent,
      children: [
        _Domains(present: present, value: domain, onChanged: widget.onDomain),
        if (groups.isEmpty) const AppHint('Tout est fait.'),
        for (final MapEntry(key: group, value: items) in groups.entries)
          AppSection(
            title: group.label,
            child: Column(
              children: [
                for (final (i, t) in items.indexed) TaskRow(t, first: i == 0),
              ],
            ),
          ),
        if (shown.any((t) => t.note == null))
          const AppHint(
            'Les lignes sans rond à cocher viennent de l’application (loyers, '
            'lots vides, chantiers, achats, factures) : elles disparaissent '
            'une fois réglées sur leur fiche.',
          ),
        if (doneShown.isNotEmpty)
          if (_showDone)
            AppSection(
              title: 'Faites',
              child: Column(
                children: [
                  for (final (i, n) in doneShown.indexed)
                    TodoRow(
                      key: ValueKey(n.id),
                      note: n,
                      first: i == 0,
                      place: place(n.target).label,
                      openable: true,
                    ),
                ],
              ),
            )
          else
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() => _showDone = true),
                child: Text('Voir les tâches faites (${doneShown.length})'),
              ),
            ),
      ],
    );
  }
}

/// Une ligne à faire : une tâche à cocher, ou un suivi déduit par
/// l'application, qui ouvre la fiche où le régler.
class TaskRow extends StatelessWidget {
  const TaskRow(this.item, {super.key, this.first = false});
  final TaskItem item;
  final bool first;

  @override
  Widget build(BuildContext context) {
    if (item.note case final n?) {
      return TodoRow(
        key: ValueKey(n.id),
        note: n,
        first: first,
        place: item.subtitle,
        openable: true,
      );
    }
    return AppListRow(
      first: first,
      // Aligné sur le rond à cocher des autres lignes.
      leading: SizedBox(
        width: context.isWide ? AppSize.control : AppSize.controlTouch,
        child: Icon(item.icon),
      ),
      title: item.title,
      subtitle: item.subtitle,
      trailing: item.date == null ? null : DueDate(item.date!, late: item.late),
      onTap: () => context.go(item.route),
    );
  }
}

class _AllNotesView extends ConsumerStatefulWidget {
  const _AllNotesView({required this.domain, required this.onDomain});
  final TaskDomain? domain;
  final ValueChanged<TaskDomain?> onDomain;

  @override
  ConsumerState<_AllNotesView> createState() => _AllNotesViewState();
}

class _AllNotesViewState extends ConsumerState<_AllNotesView> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final place = ref.watch(notePlaceProvider);
    final all = [
      for (final n in ref.watch(scopedNotesProvider))
        if (!n.isTask) (note: n, place: place(n.target)),
    ]..sort((a, b) => ProjectNote.pinnedFirst(a.note, b.note));
    if (all.isEmpty) {
      return EmptyState(
        icon: AppIcons.note,
        title: 'Aucune note',
        message:
            'Notez ce qui compte depuis chaque fiche (piste, immeuble, lot, '
            'locataire, chantier, emprunt) ou ici : tout se retrouve au même '
            'endroit.',
        action: OutlinedButton(
          onPressed: () => addNote(context),
          child: const Text('Ajouter une note'),
        ),
      );
    }
    final present = {for (final e in all) e.place.domain};
    final domain = present.contains(widget.domain) ? widget.domain : null;
    final query = _search.text.trim().toLowerCase();
    final shown = [
      for (final e in all)
        if ((domain == null || e.place.domain == domain) &&
            (query.isEmpty ||
                e.note.text.toLowerCase().contains(query) ||
                e.place.label.toLowerCase().contains(query)))
          e,
    ];
    return PageContent(
      top: AppSpace.m,
      spacing: AppSpace.l,
      maxWidth: AppSize.wideContent,
      children: [
        _Domains(present: present, value: domain, onChanged: widget.onDomain),
        AppSearchField(
          controller: _search,
          hint: 'Rechercher dans les notes',
          onChanged: () => setState(() {}),
        ),
        if (shown.isEmpty)
          const AppHint('Aucune note ne correspond.')
        else
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, e) in shown.indexed)
                NoteRow(
                  note: e.note,
                  first: i == 0,
                  place: e.place.label,
                  openable: true,
                ),
            ],
          ),
      ],
    );
  }
}
