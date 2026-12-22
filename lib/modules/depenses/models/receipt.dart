import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';

/// Description d'un justificatif. Le fichier lui-même est rangé à part
/// (`ReceiptFiles`), sous le même identifiant.
class Receipt implements Entity {
  Receipt({
    required this.id,
    required this.fileName,
    required this.mimeType,
    required this.sha256,
    this.size = 0,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  @override
  final String id;
  final String fileName;
  final String mimeType;

  /// Empreinte du fichier : repère un même justificatif ajouté deux fois.
  final String sha256;
  final int size;
  final DateTime createdAt;

  String get extension {
    final dot = fileName.lastIndexOf('.');
    return dot < 0 ? '' : fileName.substring(dot).toLowerCase();
  }

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'fileName': fileName,
    'mimeType': mimeType,
    'sha256': sha256,
    'size': size,
    'createdAt': createdAt.toIso8601String(),
  };

  factory Receipt.fromJson(Map<String, Object?> j) => Receipt(
    id: j['id'] as String,
    fileName: j['fileName'] as String? ?? '',
    mimeType: j['mimeType'] as String? ?? '',
    sha256: j['sha256'] as String? ?? '',
    size: (j['size'] as num?)?.toInt() ?? 0,
    createdAt: Dates.tryParseIso(j['createdAt']),
  );
}

const receiptType = EntityType<Receipt>(
  store: 'receipts',
  sync: SyncType('justificatif', '0n'),
  fromJson: Receipt.fromJson,
  label: 'Justificatifs',
);

/// Nom de classement : « Fournisseur - JJ-MM-AAAA.pdf », suffixe « -2 » si le
/// nom est déjà pris.
String receiptFileName(
  String supplier,
  DateTime date,
  String extension, {
  Set<String> taken = const {},
}) {
  final who = supplier.replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ').trim();
  final base =
      '${who.isEmpty ? 'Justificatif' : who} - '
      '${Dates.day(date).replaceAll('/', '-')}';
  var name = '$base$extension';
  for (var n = 2; taken.contains(name); n++) {
    name = '$base-$n$extension';
  }
  return name;
}
