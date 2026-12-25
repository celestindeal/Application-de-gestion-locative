import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';

/// Mail d'alerte rangé par le module de la Raspberry Pi
/// (`serveur/pb_hooks/courrier.pb.js`), qui l'efface après 90 jours.
class ReceivedMail implements Entity {
  ReceivedMail({
    required this.id,
    this.from = '',
    this.subject = '',
    this.text = '',
    this.handled = false,
    DateTime? receivedAt,
  }) : receivedAt = receivedAt ?? DateTime.now();

  @override
  final String id;
  final String from;
  final String subject;

  /// Texte lisible ; un lien est sur sa ligne, après « → ».
  final String text;

  /// Lu et rangé par l'utilisateur.
  final bool handled;
  final DateTime receivedAt;

  ReceivedMail copyWith({bool? handled}) => ReceivedMail(
    id: id,
    from: from,
    subject: subject,
    text: text,
    handled: handled ?? this.handled,
    receivedAt: receivedAt,
  );

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'from': from,
    'subject': subject,
    'text': text,
    'state': handled ? 'traite' : 'nouveau',
    'receivedAt': receivedAt.toIso8601String(),
  };

  factory ReceivedMail.fromJson(Map<String, Object?> j) => ReceivedMail(
    id: j['id'] as String,
    from: j['from'] as String? ?? '',
    subject: j['subject'] as String? ?? '',
    text: j['text'] as String? ?? '',
    handled: j['state'] == 'traite',
    receivedAt: Dates.tryParseIso(j['receivedAt'])?.toLocal(),
  );
}

/// Dernier relevé de la boîte mail (une seule fiche, écrite par le module).
class MailboxStatus implements Entity {
  MailboxStatus({this.error = '', this.added = 0, DateTime? checkedAt})
    : checkedAt = checkedAt ?? DateTime.now();

  static const fixedId = '00000000-0000-4000-8000-000000000005';

  @override
  String get id => fixedId;
  final DateTime checkedAt;

  /// Vide si le relevé a réussi.
  final String error;
  final int added;

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'checkedAt': checkedAt.toIso8601String(),
    'error': error,
    'added': added,
  };

  factory MailboxStatus.fromJson(Map<String, Object?> j) => MailboxStatus(
    checkedAt: Dates.tryParseIso(j['checkedAt'])?.toLocal(),
    error: j['error'] as String? ?? '',
    added: (j['added'] as num?)?.toInt() ?? 0,
  );
}

const receivedMailType = EntityType<ReceivedMail>(
  store: 'received_mails',
  sync: SyncType('courrier', '1h'),
  fromJson: ReceivedMail.fromJson,
  label: 'Mails d’alerte',
);

const mailboxStatusType = EntityType<MailboxStatus>(
  store: 'mailbox_status',
  sync: SyncType('courrier_etat', '1i'),
  fromJson: MailboxStatus.fromJson,
  label: 'Relevé des mails',
);
