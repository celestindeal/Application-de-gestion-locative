import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';

/// Nature d'une note du carnet.
enum NoteKind {
  note('Note'),
  appel('Appel'),
  idee('Idée'),
  aFaire('À faire');

  const NoteKind(this.label);
  final String label;

  static NoteKind fromName(Object? name) => NoteKind.values.firstWhere(
    (k) => k.name == name,
    orElse: () => NoteKind.note,
  );
}

/// Photo ou document joint à une note. Le contenu est dans le `FileStore`,
/// sous le même identifiant.
class NoteFile {
  const NoteFile({
    required this.id,
    required this.fileName,
    required this.mimeType,
  });
  final String id;
  final String fileName;
  final String mimeType;

  bool get isImage => mimeType.startsWith('image/');

  Map<String, Object?> toJson() => {
    'id': id,
    'fileName': fileName,
    'mimeType': mimeType,
  };

  factory NoteFile.fromJson(Map<String, Object?> j) => NoteFile(
    id: j['id'] as String? ?? '',
    fileName: j['fileName'] as String? ?? '',
    mimeType: j['mimeType'] as String? ?? '',
  );
}

/// Une note du carnet de prospection : impression, appel, idée ou chose à
/// faire, rattachée à un projet ou générale.
class ProjectNote implements Entity {
  ProjectNote({
    required this.id,
    this.buildingId,
    this.kind = NoteKind.note,
    this.text = '',
    DateTime? date,
    this.dueDate,
    this.doneDate,
    this.pinned = false,
    this.files = const [],
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now(),
       date = date ?? createdAt ?? DateTime.now();

  @override
  final String id;

  /// Immeuble du projet ; null = note générale.
  final String? buildingId;
  final NoteKind kind;
  final String text;
  final DateTime date;

  /// À faire : échéance et date de réalisation.
  final DateTime? dueDate;
  final DateTime? doneDate;

  /// Épinglée : toujours en tête du carnet.
  final bool pinned;
  final List<NoteFile> files;
  final DateTime createdAt;

  /// Chose à faire pas encore faite.
  bool get isOpen => kind == NoteKind.aFaire && doneDate == null;

  bool isLateAt(DateTime at) =>
      isOpen &&
      dueDate != null &&
      dueDate!.isBefore(DateTime(at.year, at.month, at.day));

  /// Première ligne, pour les listes.
  String get headline {
    final line = text.trim().split('\n').first.trim();
    return line.isEmpty ? kind.label : line;
  }

  static int newestFirst(ProjectNote a, ProjectNote b) {
    final d = b.date.compareTo(a.date);
    return d != 0 ? d : b.createdAt.compareTo(a.createdAt);
  }

  /// Ordre des choses à faire : l'échéance la plus proche d'abord, puis sans
  /// échéance.
  static int byDueDate(ProjectNote a, ProjectNote b) {
    final d = (a.dueDate ?? DateTime(9999)).compareTo(
      b.dueDate ?? DateTime(9999),
    );
    return d != 0 ? d : a.createdAt.compareTo(b.createdAt);
  }

  /// Même note, faite (à [doneDate]) ou de nouveau à faire (null).
  ProjectNote withDone(DateTime? doneDate) => ProjectNote(
    id: id,
    buildingId: buildingId,
    kind: kind,
    text: text,
    date: date,
    dueDate: dueDate,
    doneDate: doneDate,
    pinned: pinned,
    files: files,
    createdAt: createdAt,
  );

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'buildingId': buildingId,
    'kind': kind.name,
    'text': text,
    'date': Dates.isoDate(date),
    'dueDate': dueDate == null ? null : Dates.isoDate(dueDate!),
    'doneDate': doneDate == null ? null : Dates.isoDate(doneDate!),
    'pinned': pinned,
    'files': files.map((f) => f.toJson()).toList(),
    'createdAt': createdAt.toIso8601String(),
  };

  factory ProjectNote.fromJson(Map<String, Object?> j) => ProjectNote(
    id: j['id'] as String,
    buildingId: j['buildingId'] as String?,
    kind: NoteKind.fromName(j['kind']),
    text: j['text'] as String? ?? '',
    date: Dates.tryParseIso(j['date']),
    dueDate: Dates.tryParseIso(j['dueDate']),
    doneDate: Dates.tryParseIso(j['doneDate']),
    pinned: j['pinned'] as bool? ?? false,
    files: ((j['files'] as List?) ?? const [])
        .map((f) => NoteFile.fromJson((f as Map).cast<String, Object?>()))
        .toList(),
    createdAt: Dates.tryParseIso(j['createdAt']),
  );
}

const projectNoteType = EntityType<ProjectNote>(
  store: 'project_notes',
  sync: SyncType('note', '1a'),
  fromJson: ProjectNote.fromJson,
  label: 'Notes de prospection',
);
