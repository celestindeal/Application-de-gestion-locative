import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';

/// Catégories de la carte des loyers.
enum PublicRentKind {
  small('appartement de 1 ou 2 pièces'),
  large('appartement de 3 pièces ou plus'),
  house('maison');

  const PublicRentKind(this.label);
  final String label;
}

/// Loyers d'annonce estimés par l'ANIL, par commune : logement vide, charges
/// comprises, en centimes par m² et par mois. Une seule fiche, relevée une
/// fois par an.
class PublicRents implements Entity {
  PublicRents({this.year = 0, this.communes = const {}, DateTime? fetchedAt})
    : fetchedAt = fetchedAt ?? DateTime.now();

  static const fixedId = '00000000-0000-4000-8000-000000000004';

  /// Mention demandée par la licence.
  static const credit =
      'Estimations ANIL, à partir des données du Groupe SeLoger et de leboncoin';

  @override
  String get id => fixedId;

  final int year;

  /// Par code INSEE, puis par nom de [PublicRentKind].
  final Map<String, Map<String, int>> communes;
  final DateTime fetchedAt;

  int? centsPerSqm(String cityCode, PublicRentKind kind) =>
      communes[cityCode]?[kind.name];

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'year': year,
    'communes': communes,
    'fetchedAt': fetchedAt.toIso8601String(),
  };

  factory PublicRents.fromJson(Map<String, Object?> j) => PublicRents(
    year: (j['year'] as num?)?.toInt() ?? 0,
    communes: {
      for (final e in ((j['communes'] as Map?) ?? const {}).entries)
        '${e.key}': {
          for (final r in (e.value as Map).entries)
            '${r.key}': (r.value as num).toInt(),
        },
    },
    fetchedAt: Dates.tryParseIso(j['fetchedAt']),
  );
}

const publicRentsType = EntityType<PublicRents>(
  store: 'public_rents',
  sync: SyncType('loyers_anil', '1g'),
  fromJson: PublicRents.fromJson,
  label: 'Loyers par commune',
);
