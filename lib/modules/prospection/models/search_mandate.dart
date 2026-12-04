import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';

/// Une recherche de biens : objectif et critères.
class SearchMandate implements Entity {
  SearchMandate({
    required this.id,
    required this.name,
    this.objective = '',
    this.cities = '',
    this.budgetMaxCents,
    this.minYieldPct,
    this.minCashflowCents,
    this.criteria = '',
    this.active = true,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  @override
  final String id;
  final String name;

  /// Ex. « Immeuble de rapport 4-6 lots, cash-flow positif ».
  final String objective;

  /// Villes ou secteurs, texte libre.
  final String cities;
  final int? budgetMaxCents;

  /// Rendement brut minimum visé, en %.
  final double? minYieldPct;

  /// Cash-flow mensuel minimum visé.
  final int? minCashflowCents;
  final String criteria;
  final bool active;
  final DateTime createdAt;

  SearchMandate copyWith({
    String? name,
    String? objective,
    String? cities,
    int? budgetMaxCents,
    double? minYieldPct,
    int? minCashflowCents,
    String? criteria,
    bool? active,
  }) => SearchMandate(
    id: id,
    name: name ?? this.name,
    objective: objective ?? this.objective,
    cities: cities ?? this.cities,
    budgetMaxCents: budgetMaxCents ?? this.budgetMaxCents,
    minYieldPct: minYieldPct ?? this.minYieldPct,
    minCashflowCents: minCashflowCents ?? this.minCashflowCents,
    criteria: criteria ?? this.criteria,
    active: active ?? this.active,
    createdAt: createdAt,
  );

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'objective': objective,
    'cities': cities,
    'budgetMaxCents': budgetMaxCents,
    'minYieldPct': minYieldPct,
    'minCashflowCents': minCashflowCents,
    'criteria': criteria,
    'active': active,
    'createdAt': createdAt.toIso8601String(),
  };

  factory SearchMandate.fromJson(Map<String, Object?> j) => SearchMandate(
    id: j['id'] as String,
    name: j['name'] as String? ?? '',
    objective: j['objective'] as String? ?? '',
    cities: j['cities'] as String? ?? '',
    budgetMaxCents: (j['budgetMaxCents'] as num?)?.toInt(),
    minYieldPct: (j['minYieldPct'] as num?)?.toDouble(),
    minCashflowCents: (j['minCashflowCents'] as num?)?.toInt(),
    criteria: j['criteria'] as String? ?? '',
    active: j['active'] as bool? ?? true,
    createdAt: Dates.tryParseIso(j['createdAt']),
  );
}

const searchMandateType = EntityType<SearchMandate>(
  store: 'searches',
  sync: SyncType('recherche', '0c'),
  fromJson: SearchMandate.fromJson,
  label: 'Recherches',
);
