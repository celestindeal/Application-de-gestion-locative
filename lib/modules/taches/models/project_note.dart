import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';

/// Nature d'une note.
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

/// Ce qu'une note peut concerner, en plus d'un immeuble ou d'une piste (qui
/// sont rangés par `buildingId`). Le nom est enregistré : ne pas le changer.
enum NoteSubject {
  lot('Lot'),
  chantier('Chantier'),
  locataire('Locataire'),
  emprunt('Emprunt'),
  societe('Société'),
  contact('Contact');

  const NoteSubject(this.label);
  final String label;

  static NoteSubject? fromName(Object? name) =>
      NoteSubject.values.where((s) => s.name == name).firstOrNull;
}

/// Ce que concerne une note : un élément de l'application, un immeuble (ou
/// une piste), ou rien de précis.
class NoteTarget {
  const NoteTarget.general() : subject = null, id = null, buildingId = null;

  /// Immeuble du patrimoine ou piste.
  const NoteTarget.building(String this.buildingId) : subject = null, id = null;

  /// [buildingId] : immeuble de l'élément, s'il en a un. La note s'affiche
  /// alors aussi sur sa fiche, et disparaît avec un projet supprimé.
  const NoteTarget.of(
    NoteSubject this.subject,
    String this.id, {
    this.buildingId,
  });

  final NoteSubject? subject;
  final String? id;
  final String? buildingId;

  bool get isGeneral => subject == null && buildingId == null;

  /// Cette note va-t-elle sur la fiche de cet élément ?
  bool covers(ProjectNote n) => subject != null
      ? n.subject == subject && n.subjectId == id
      : buildingId != null && n.buildingId == buildingId;

  @override
  bool operator ==(Object other) =>
      other is NoteTarget &&
      other.subject == subject &&
      other.id == id &&
      other.buildingId == buildingId;

  @override
  int get hashCode => Object.hash(subject, id, buildingId);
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

/// Une note ou une tâche : impression, appel, idée ou chose à faire, sur un
/// élément de l'application ([target]) ou générale. Le nom de la classe et le
/// store viennent de la prospection, où les notes sont nées.
class ProjectNote implements Entity {
  ProjectNote({
    required this.id,
    this.buildingId,
    NoteSubject? subject,
    String? subjectId,
    this.kind = NoteKind.note,
    this.text = '',
    DateTime? date,
    this.dueDate,
    this.doneDate,
    this.pinned = false,
    this.files = const [],
    DateTime? createdAt,
  }) : // L'un ne va pas sans l'autre.
       subject = subjectId == null ? null : subject,
       subjectId = subject == null ? null : subjectId,
       createdAt = createdAt ?? DateTime.now(),
       date = date ?? createdAt ?? DateTime.now();

  @override
  final String id;

  /// Immeuble ou piste ; pour une note sur un lot, un chantier ou un emprunt,
  /// l'immeuble de celui-ci.
  final String? buildingId;

  /// Élément précis (lot, locataire…) ; null : l'immeuble, ou rien.
  final NoteSubject? subject;
  final String? subjectId;
  final NoteKind kind;
  final String text;
  final DateTime date;

  /// À faire : échéance et date de réalisation.
  final DateTime? dueDate;
  final DateTime? doneDate;

  /// Épinglée : toujours en tête.
  final bool pinned;
  final List<NoteFile> files;
  final DateTime createdAt;

  NoteTarget get target => subject != null
      ? NoteTarget.of(subject!, subjectId!, buildingId: buildingId)
      : buildingId != null
      ? NoteTarget.building(buildingId!)
      : const NoteTarget.general();

  /// Tâche, faite ou non.
  bool get isTask => kind == NoteKind.aFaire;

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

  /// Jour affiché dans une liste : celui de la réalisation, sinon de la note.
  DateTime get day => doneDate ?? date;

  static int newestFirst(ProjectNote a, ProjectNote b) {
    final d = b.day.compareTo(a.day);
    return d != 0 ? d : b.createdAt.compareTo(a.createdAt);
  }

  /// Ordre d'une liste de notes : les épinglées, puis les plus récentes.
  static int pinnedFirst(ProjectNote a, ProjectNote b) =>
      a.pinned != b.pinned ? (a.pinned ? -1 : 1) : newestFirst(a, b);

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
    subject: subject,
    subjectId: subjectId,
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
    'subjectType': subject?.name,
    'subjectId': subjectId,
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
    subject: NoteSubject.fromName(j['subjectType']),
    subjectId: j['subjectId'] as String?,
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
  label: 'Notes et tâches',
);
