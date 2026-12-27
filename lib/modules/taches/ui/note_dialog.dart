import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/ui/ui.dart';
import '../../../data/providers.dart';
import '../../annuaire/annuaire_providers.dart';
import '../../annuaire/models/contact.dart';
import '../../financement/financement_providers.dart';
import '../../financement/models/loan.dart';
import '../../location/location_providers.dart';
import '../../location/models/tenant.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/models/property.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../../prospection/prospection_providers.dart';
import '../../societes/models/company.dart';
import '../../societes/societes_providers.dart';
import '../../travaux/models/work_project.dart';
import '../../travaux/travaux_providers.dart';
import '../models/project_note.dart';
import '../taches_providers.dart';
import 'note_files.dart';

/// Enregistre les nouvelles pièces sur l'appareil, puis la note.
Future<void> saveNote(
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

/// Ajoute une note ou une tâche ([kind]), dans une fenêtre. [target] : la
/// fiche d'où l'on vient ; sans, on choisit ce qu'elle concerne.
Future<void> addNote(
  BuildContext context, {
  NoteKind kind = NoteKind.note,
  NoteTarget? target,
}) => showDialog<void>(
  context: context,
  builder: (_) => _NoteDialog(kind: kind, fixed: target),
);

/// Modifie ou supprime une note. [openable] : propose d'ouvrir la fiche
/// concernée (inutile quand on y est déjà).
Future<void> editNote(
  BuildContext context,
  ProjectNote note, {
  bool openable = false,
}) async {
  final route = await showDialog<String>(
    context: context,
    builder: (_) => _NoteDialog(note: note, openable: openable),
  );
  if (route != null && context.mounted) context.go(route);
}

/// Bouton d'en-tête d'une fiche : noter sans quitter l'onglet ouvert.
class NoteAction extends StatelessWidget {
  const NoteAction(this.target, {super.key});
  final NoteTarget target;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Ajouter une note ou une tâche',
    onPressed: () => addNote(context, target: target),
    icon: const Icon(AppIcons.note),
  );
}

/// Choix de la liste « Concerne ».
enum _Place {
  general('Rien de précis', null),
  piste('Piste', null),
  immeuble('Immeuble', null),
  lot('Lot', NoteSubject.lot),
  chantier('Chantier', NoteSubject.chantier),
  locataire('Locataire', NoteSubject.locataire),
  emprunt('Emprunt', NoteSubject.emprunt),
  societe('Société', NoteSubject.societe),
  contact('Contact', NoteSubject.contact);

  const _Place(this.label, this.subject);
  final String label;
  final NoteSubject? subject;
}

/// Un élément à choisir : son nom, et ce qu'on enregistre.
typedef _Option = ({String label, NoteTarget target});

class _NoteDialog extends ConsumerStatefulWidget {
  const _NoteDialog({
    this.note,
    this.kind = NoteKind.note,
    this.fixed,
    this.openable = false,
  });

  /// Note modifiée ; null : nouvelle.
  final ProjectNote? note;
  final NoteKind kind;
  final NoteTarget? fixed;
  final bool openable;

  @override
  ConsumerState<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends ConsumerState<_NoteDialog> {
  late final _text = TextEditingController(text: widget.note?.text ?? '');
  late NoteKind _kind = widget.note?.kind ?? widget.kind;
  late DateTime _date = widget.note?.date ?? DateUtils.dateOnly(DateTime.now());
  late DateTime? _due = widget.note?.dueDate;
  late DateTime? _done = widget.note?.doneDate;
  late bool _pinned = widget.note?.pinned ?? false;
  late List<NoteFile> _files = widget.note?.files ?? const [];
  List<NewNoteFile> _added = const [];

  /// Ce que la note concerne ; null : l'élément reste à choisir.
  late NoteTarget? _target =
      widget.fixed ?? widget.note?.target ?? const NoteTarget.general();
  late _Place _place = _placeOf(_target!);
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  _Place _placeOf(NoteTarget t) {
    if (t.subject != null) {
      return _Place.values.firstWhere((p) => p.subject == t.subject);
    }
    if (t.buildingId == null) return _Place.general;
    final b = ref.read(buildingProvider(t.buildingId!));
    return b?.isProject ?? false ? _Place.piste : _Place.immeuble;
  }

  /// Éléments à choisir pour [place], par nom.
  List<_Option> _options(_Place place) {
    final buildings = ref.watch(buildingsProvider).value ?? const <Building>[];
    final hidden = ref.watch(abandonedBuildingIdsProvider);
    String? nameOf(String? id) =>
        buildings.where((b) => b.id == id).firstOrNull?.name;
    _Option inBuilding(String name, NoteSubject s, String id, String? b) {
      final building = nameOf(b);
      return (
        label: building == null || building == name
            ? name
            : '$name · $building',
        target: NoteTarget.of(s, id, buildingId: b),
      );
    }

    final list = <_Option>[
      ...switch (place) {
        _Place.general => const <_Option>[],
        _Place.piste => [
          for (final b in ref.watch(projectBuildingsProvider))
            (label: b.name, target: NoteTarget.building(b.id)),
        ],
        _Place.immeuble => [
          for (final b in buildings)
            if (!b.isProject)
              (label: b.name, target: NoteTarget.building(b.id)),
        ],
        _Place.lot => [
          for (final p
              in ref.watch(propertiesProvider).value ?? const <Property>[])
            if (!hidden.contains(p.buildingId))
              inBuilding(p.name, NoteSubject.lot, p.id, p.buildingId),
        ],
        _Place.chantier => [
          for (final w
              in ref.watch(workProjectsProvider).value ?? const <WorkProject>[])
            if (!hidden.contains(w.buildingId))
              inBuilding(w.name, NoteSubject.chantier, w.id, w.buildingId),
        ],
        _Place.locataire => [
          for (final t in ref.watch(tenantsProvider).value ?? const <Tenant>[])
            (
              label: t.displayName,
              target: NoteTarget.of(NoteSubject.locataire, t.id),
            ),
        ],
        _Place.emprunt => [
          for (final l in ref.watch(loansProvider).value ?? const <Loan>[])
            if (!hidden.contains(l.buildingId))
              inBuilding(l.label, NoteSubject.emprunt, l.id, l.buildingId),
        ],
        _Place.societe => [
          for (final c
              in ref.watch(companiesProvider).value ?? const <Company>[])
            (label: c.name, target: NoteTarget.of(NoteSubject.societe, c.id)),
        ],
        _Place.contact => [
          for (final c
              in ref.watch(contactsProvider).value ?? const <Contact>[])
            (
              label: c.displayName,
              target: NoteTarget.of(NoteSubject.contact, c.id),
            ),
        ],
      },
    ]..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
    return list;
  }

  /// Même élément, quel que soit l'immeuble enregistré avec.
  static bool _same(NoteTarget? a, NoteTarget b) =>
      a != null &&
      a.subject == b.subject &&
      (a.subject == null ? a.buildingId == b.buildingId : a.id == b.id);

  void _setPlace(_Place place) => setState(() {
    _place = place;
    _error = null;
    final options = _options(place);
    _target = place == _Place.general
        ? const NoteTarget.general()
        : options.length == 1
        ? options.single.target
        : null;
  });

  Future<void> _save({String? open}) async {
    final target = _target;
    final body = _text.text.trim();
    if (body.isEmpty && _files.isEmpty && _added.isEmpty) {
      setState(() => _error = 'Écrivez un texte ou joignez une photo.');
      return;
    }
    if (target == null) {
      setState(() => _error = 'Choisissez l’élément concerné.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final task = _kind == NoteKind.aFaire;
    try {
      await saveNote(
        ref,
        ProjectNote(
          id: widget.note?.id ?? const Uuid().v4(),
          buildingId: target.buildingId,
          subject: target.subject,
          subjectId: target.id,
          kind: _kind,
          text: body,
          date: _date,
          dueDate: task ? _due : null,
          doneDate: task ? _done : null,
          pinned: _pinned,
          files: [..._files, for (final f in _added) f.file],
          createdAt: widget.note?.createdAt,
        ),
        _added,
      );
      if (mounted) Navigator.pop(context, open);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Enregistrement impossible : $e';
        });
      }
    }
  }

  Future<void> _delete() async {
    final ok = await confirmDialog(
      context,
      title: _kind == NoteKind.aFaire
          ? 'Supprimer cette tâche ?'
          : 'Supprimer cette note ?',
      message: 'Cette action est définitive.',
      confirmLabel: 'Supprimer',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await ref.read(projectNoteRepositoryProvider).delete(widget.note!.id);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.note == null;
    final task = _kind == NoteKind.aFaire;
    final fixed = widget.fixed;
    final options = _options(_place);
    final selected = options.where((o) => _same(_target, o.target)).firstOrNull;
    final place = _target == null
        ? null
        : ref.watch(notePlaceProvider)(_target!);

    return AlertDialog(
      title: Text(switch ((isNew, task)) {
        (true, true) => 'Nouvelle tâche',
        (true, false) => 'Nouvelle note',
        (false, true) => 'Tâche',
        (false, false) => 'Note',
      }),
      scrollable: true,
      content: SizedBox(
        width: AppSize.fieldRow,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (fixed != null && place != null) ...[
              AppHint(place.label),
              const SizedBox(height: AppSpace.s),
            ],
            // Quatre boutons ne tiennent pas dans une fenêtre d'iPhone.
            if (context.isWide)
              Align(
                alignment: Alignment.centerLeft,
                child: AppSegments<NoteKind>(
                  value: _kind,
                  items: {for (final k in NoteKind.values) k: k.label},
                  onChanged: (k) => setState(() => _kind = k),
                ),
              )
            else
              AppDropdown<NoteKind>(
                label: 'Nature',
                value: _kind,
                items: {for (final k in NoteKind.values) k: k.label},
                onChanged: (k) => setState(() => _kind = k ?? _kind),
              ),
            AppTextField(
              controller: _text,
              label: task ? 'Que faut-il faire ?' : 'Texte',
              maxLines: 6,
            ),
            if (fixed == null)
              FieldRow(
                children: [
                  AppDropdown<_Place>(
                    label: 'Concerne',
                    value: _place,
                    items: {
                      for (final p in _Place.values)
                        if (p == _Place.general ||
                            p == _place ||
                            _options(p).isNotEmpty)
                          p: p.label,
                    },
                    onChanged: (v) => _setPlace(v ?? _place),
                  ),
                  if (_place != _Place.general)
                    AppDropdown<NoteTarget?>(
                      // Une autre liste : un autre champ.
                      key: ValueKey(_place),
                      label: _place.label,
                      // Élément absent de la liste (piste abandonnée,
                      // supprimé) : proposé tel quel, pour ne pas le perdre.
                      value: selected?.target ?? _target,
                      items: {
                        if (_target == null) null: 'Choisir…',
                        if (selected == null && _target != null)
                          _target: place!.label,
                        for (final o in options) o.target: o.label,
                      },
                      onChanged: (v) => setState(() {
                        _target = v;
                        _error = null;
                      }),
                    ),
                ],
              ),
            FieldRow(
              children: [
                if (task)
                  DateField(
                    label: 'Pour le',
                    value: _due,
                    clearable: true,
                    onChanged: (d) => setState(() => _due = d),
                  ),
                if (!isNew || !task)
                  DateField(
                    label: task ? 'Notée le' : 'Date',
                    value: _date,
                    onChanged: (d) => setState(() => _date = d ?? _date),
                  ),
              ],
            ),
            if (task && !isNew)
              AppCheck(
                title: 'Fait',
                value: _done != null,
                onChanged: (v) => setState(
                  () => _done = v ? DateUtils.dateOnly(DateTime.now()) : null,
                ),
              ),
            if (!task)
              AppCheck(
                title: 'Épingler en haut des notes',
                value: _pinned,
                onChanged: (v) => setState(() => _pinned = v),
              ),
            const SizedBox(height: AppSpace.s),
            NoteFiles(
              files: _files,
              added: _added,
              onRemove: (f) => setState(() {
                _files = _files.where((x) => x.id != f.id).toList();
                _added = _added.where((x) => x.file.id != f.id).toList();
              }),
            ),
            const SizedBox(height: AppSpace.s),
            Wrap(
              spacing: AppSpace.s,
              runSpacing: AppSpace.s,
              children: [
                OutlinedButton.icon(
                  onPressed: () async {
                    final f = await pickNoteFile(context);
                    if (f != null && mounted) {
                      setState(() => _added = [..._added, f]);
                    }
                  },
                  icon: const Icon(AppIcons.photo),
                  label: const Text('Photo ou PDF'),
                ),
                if (widget.openable && place?.route != null)
                  TextButton.icon(
                    onPressed: _saving ? null : () => _save(open: place!.route),
                    icon: const Icon(AppIcons.forward),
                    label: const Text('Ouvrir la fiche'),
                  ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: AppSpace.s),
              StatusText(_error!, tone: AppTone.bad),
            ],
          ],
        ),
      ),
      actions: [
        if (!isNew)
          TextButton(
            onPressed: _saving ? null : _delete,
            child: const Text('Supprimer'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}
