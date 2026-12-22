import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';

/// Élément de l'application auquel correspond une ligne de relevé.
enum BankLinkKind { depense, loyer, depot, echeance, ecriture }

typedef BankLink = ({BankLinkKind kind, String id});

/// Ligne d'un relevé bancaire importé. Elle sert à vérifier que tout est
/// saisi : elle ne crée jamais d'écriture.
class BankLine implements Entity {
  BankLine({
    required this.id,
    required this.companyId,
    required this.account,
    required this.date,
    required this.amountCents,
    this.label = '',
    this.balanceCents,
    this.links = const [],
    this.ignoredReason = '',
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  /// Même ligne, même identifiant sur tous les appareils. [rank] distingue
  /// deux opérations du même jour et du même montant.
  static String idFor(
    String companyId,
    String account,
    DateTime date,
    int cents,
    int rank,
  ) => const Uuid().v5(
    Namespace.url.value,
    'releve:$companyId:$account:${Dates.isoDate(date)}:$cents:$rank',
  );

  @override
  final String id;
  final String companyId;

  /// Nom du compte bancaire, choisi à l'import.
  final String account;
  final DateTime date;

  /// Positif : argent reçu.
  final int amountCents;
  final String label;

  /// Solde du compte à la fin de ce jour, si le fichier le donne.
  final int? balanceCents;
  final List<BankLink> links;

  /// Motif quand la ligne ne concerne pas l'entité.
  final String ignoredReason;
  final DateTime createdAt;

  bool get isIgnored => ignoredReason.isNotEmpty;

  BankLine copyWith({
    List<BankLink>? links,
    String? ignoredReason,
    int? balanceCents,
  }) => BankLine(
    id: id,
    companyId: companyId,
    account: account,
    date: date,
    amountCents: amountCents,
    label: label,
    balanceCents: balanceCents ?? this.balanceCents,
    links: links ?? this.links,
    ignoredReason: ignoredReason ?? this.ignoredReason,
    createdAt: createdAt,
  );

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'companyId': companyId,
    'account': account,
    'date': Dates.isoDate(date),
    'amountCents': amountCents,
    'label': label,
    'balanceCents': balanceCents,
    'links': [
      for (final l in links) {'kind': l.kind.name, 'id': l.id},
    ],
    'ignoredReason': ignoredReason,
    'createdAt': createdAt.toIso8601String(),
  };

  factory BankLine.fromJson(Map<String, Object?> j) => BankLine(
    id: j['id'] as String,
    companyId: j['companyId'] as String? ?? '',
    account: j['account'] as String? ?? '',
    date: Dates.tryParseIso(j['date']) ?? DateTime.now(),
    amountCents: (j['amountCents'] as num?)?.toInt() ?? 0,
    label: j['label'] as String? ?? '',
    balanceCents: (j['balanceCents'] as num?)?.toInt(),
    links: [
      for (final l in (j['links'] as List?) ?? const [])
        if (BankLinkKind.values
                .where((k) => k.name == (l as Map)['kind'])
                .firstOrNull
            case final kind?)
          (kind: kind, id: (l as Map)['id'] as String? ?? ''),
    ],
    ignoredReason: j['ignoredReason'] as String? ?? '',
    createdAt: Dates.tryParseIso(j['createdAt']),
  );
}

const bankLineType = EntityType<BankLine>(
  store: 'bank_lines',
  sync: SyncType('ligne_releve', '0w'),
  fromJson: BankLine.fromJson,
  label: 'Lignes de relevé',
);
