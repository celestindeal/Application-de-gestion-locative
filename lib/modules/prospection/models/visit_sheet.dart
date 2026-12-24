import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';

/// État d'un point vu pendant la visite.
enum CheckState {
  bon('Bon'),
  moyen('Moyen'),
  aReprendre('À reprendre');

  const CheckState(this.label);
  final String label;
}

/// Où en est un document demandé au vendeur ou à l'agence.
enum DocumentState {
  demande('Demandé'),
  recu('Reçu'),
  sansObjet('Sans objet');

  const DocumentState(this.label);
  final String label;
}

/// Réponse à un point de la grille : état et remarque.
class VisitAnswer {
  const VisitAnswer({this.state, this.note = ''});
  final CheckState? state;
  final String note;

  bool get isEmpty => state == null && note.isEmpty;

  Map<String, Object?> toJson() => {'state': state?.name, 'note': note};

  factory VisitAnswer.fromJson(Map<String, Object?> j) => VisitAnswer(
    state: CheckState.values.where((s) => s.name == j['state']).firstOrNull,
    note: j['note'] as String? ?? '',
  );
}

/// Grille de visite d'un projet (une par projet, id = immeuble) : réponses aux
/// points de `visitSections` et suivi des documents, par clé stable.
class VisitSheet implements Entity {
  VisitSheet({
    required this.id,
    this.answers = const {},
    this.documents = const {},
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? DateTime.now();

  @override
  final String id;
  final Map<String, VisitAnswer> answers;
  final Map<String, DocumentState> documents;
  final DateTime updatedAt;

  int count(CheckState s) => answers.values.where((a) => a.state == s).length;

  /// Points auxquels un état a été donné.
  int get checkedCount => answers.values.where((a) => a.state != null).length;

  /// Documents demandés, pas encore reçus.
  int get awaitedCount =>
      documents.values.where((d) => d == DocumentState.demande).length;

  bool get isEmpty => answers.isEmpty && documents.isEmpty;

  VisitSheet withAnswer(String key, VisitAnswer answer) => VisitSheet(
    id: id,
    answers: {
      for (final e in answers.entries)
        if (e.key != key) e.key: e.value,
      if (!answer.isEmpty) key: answer,
    },
    documents: documents,
  );

  VisitSheet withDocument(String key, DocumentState? state) => VisitSheet(
    id: id,
    answers: answers,
    documents: {
      for (final e in documents.entries)
        if (e.key != key) e.key: e.value,
      key: ?state,
    },
  );

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'answers': {for (final e in answers.entries) e.key: e.value.toJson()},
    'documents': {for (final e in documents.entries) e.key: e.value.name},
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory VisitSheet.fromJson(Map<String, Object?> j) => VisitSheet(
    id: j['id'] as String,
    answers: {
      for (final e in ((j['answers'] as Map?) ?? const {}).entries)
        '${e.key}': VisitAnswer.fromJson(
          (e.value as Map).cast<String, Object?>(),
        ),
    },
    documents: {
      for (final e in ((j['documents'] as Map?) ?? const {}).entries)
        '${e.key}': ?DocumentState.values
            .where((s) => s.name == e.value)
            .firstOrNull,
    },
    updatedAt: Dates.tryParseIso(j['updatedAt']),
  );
}

const visitSheetType = EntityType<VisitSheet>(
  store: 'visit_sheets',
  sync: SyncType('visite', '1b'),
  fromJson: VisitSheet.fromJson,
  label: 'Grilles de visite',
);
