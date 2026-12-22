import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';
import '../../../domain/compta/depreciation.dart';

/// Part d'une ligne de dépense qui compose une immobilisation.
class AssetSource {
  const AssetSource({
    required this.expenseId,
    required this.line,
    required this.amountCents,
  });
  final String expenseId;

  /// Rang de la ligne dans la dépense.
  final int line;
  final int amountCents;

  Map<String, Object?> toJson() => {
    'expenseId': expenseId,
    'line': line,
    'amountCents': amountCents,
  };

  factory AssetSource.fromJson(Map<String, Object?> j) => AssetSource(
    expenseId: j['expenseId'] as String? ?? '',
    line: (j['line'] as num?)?.toInt() ?? 0,
    amountCents: (j['amountCents'] as num?)?.toInt() ?? 0,
  );
}

enum DisposalKind {
  rebut('Mise au rebut'),
  vente('Vente');

  const DisposalKind(this.label);
  final String label;
}

/// Un bien immobilisé : terrain, composant du bâti, travaux, meuble.
class FixedAsset implements Entity {
  FixedAsset({
    required this.id,
    required this.companyId,
    this.buildingId,
    this.propertyId,
    required this.account,
    required this.label,
    this.valueCents = 0,
    required this.acquiredOn,
    this.inServiceOn,
    this.years = 0,
    this.annualCents,
    this.partOfPremises = true,
    this.sources = const [],
    this.openingLineId = '',
    this.priorCents = 0,
    this.disposedOn,
    this.disposal,
    this.salePriceCents = 0,
    this.disposalReason = '',
    this.notes = '',
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  @override
  final String id;
  final String companyId;
  final String? buildingId;
  final String? propertyId;
  final String account;
  final String label;

  /// Valeur brute.
  final int valueCents;
  final DateTime acquiredOn;

  /// Logement prêt à être loué : départ de l'amortissement.
  final DateTime? inServiceOn;
  final int years;

  /// Dotation annuelle du plan repris (null : valeur ÷ durée).
  final int? annualCents;

  /// Fait partie des locaux (et non du mobilier) : utile aux règles 2027.
  final bool partOfPremises;
  final List<AssetSource> sources;

  /// Solde de départ dont vient ce bien (repris d'une comptabilité
  /// précédente) ; vide sinon.
  final String openingLineId;

  /// Amortissements déjà comptés à la reprise.
  final int priorCents;
  final DateTime? disposedOn;
  final DisposalKind? disposal;
  final int salePriceCents;
  final String disposalReason;

  /// Justification (part du terrain, choix de la durée…).
  final String notes;
  final DateTime createdAt;

  bool get isResumed => openingLineId.isNotEmpty;
  bool get isLand => account.startsWith('211');

  /// Compte d'amortissement (null : ne s'amortit pas).
  String? get contraAccount => contraOf(account);
  static String? contraOf(String account) => switch (account) {
    '213100' => '281310',
    '213500' => '281350',
    '218400' => '281840',
    _ => null,
  };

  /// [bookStart] : premier jour tenu dans l'application.
  DepreciationPlan plan(DateTime bookStart) => DepreciationPlan(
    valueCents: valueCents,
    start: inServiceOn,
    years: contraAccount == null ? 0 : years,
    annualCents: contraAccount == null ? null : annualCents,
    priorCents: priorCents,
    resumedOn: isResumed ? bookStart : null,
  );

  FixedAsset copyWith({
    String? label,
    String? account,
    int? valueCents,
    DateTime? acquiredOn,
    DateTime? Function()? inServiceOn,
    int? years,
    int? Function()? annualCents,
    bool? partOfPremises,
    int? priorCents,
    DateTime? Function()? disposedOn,
    DisposalKind? Function()? disposal,
    int? salePriceCents,
    String? disposalReason,
    String? notes,
    String? Function()? buildingId,
    String? Function()? propertyId,
  }) => FixedAsset(
    id: id,
    companyId: companyId,
    buildingId: buildingId == null ? this.buildingId : buildingId(),
    propertyId: propertyId == null ? this.propertyId : propertyId(),
    account: account ?? this.account,
    label: label ?? this.label,
    valueCents: valueCents ?? this.valueCents,
    acquiredOn: acquiredOn ?? this.acquiredOn,
    inServiceOn: inServiceOn == null ? this.inServiceOn : inServiceOn(),
    years: years ?? this.years,
    annualCents: annualCents == null ? this.annualCents : annualCents(),
    partOfPremises: partOfPremises ?? this.partOfPremises,
    sources: sources,
    openingLineId: openingLineId,
    priorCents: priorCents ?? this.priorCents,
    disposedOn: disposedOn == null ? this.disposedOn : disposedOn(),
    disposal: disposal == null ? this.disposal : disposal(),
    salePriceCents: salePriceCents ?? this.salePriceCents,
    disposalReason: disposalReason ?? this.disposalReason,
    notes: notes ?? this.notes,
    createdAt: createdAt,
  );

  static String? _iso(DateTime? d) => d == null ? null : Dates.isoDate(d);

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'companyId': companyId,
    'buildingId': buildingId,
    'propertyId': propertyId,
    'account': account,
    'label': label,
    'valueCents': valueCents,
    'acquiredOn': Dates.isoDate(acquiredOn),
    'inServiceOn': _iso(inServiceOn),
    'years': years,
    'annualCents': annualCents,
    'partOfPremises': partOfPremises,
    'sources': sources.map((s) => s.toJson()).toList(),
    'openingLineId': openingLineId,
    'priorCents': priorCents,
    'disposedOn': _iso(disposedOn),
    'disposal': disposal?.name,
    'salePriceCents': salePriceCents,
    'disposalReason': disposalReason,
    'notes': notes,
    'createdAt': createdAt.toIso8601String(),
  };

  factory FixedAsset.fromJson(Map<String, Object?> j) => FixedAsset(
    id: j['id'] as String,
    companyId: j['companyId'] as String? ?? '',
    buildingId: j['buildingId'] as String?,
    propertyId: j['propertyId'] as String?,
    account: j['account'] as String? ?? '213500',
    label: j['label'] as String? ?? '',
    valueCents: (j['valueCents'] as num?)?.toInt() ?? 0,
    acquiredOn: Dates.tryParseIso(j['acquiredOn']) ?? DateTime.now(),
    inServiceOn: Dates.tryParseIso(j['inServiceOn']),
    years: (j['years'] as num?)?.toInt() ?? 0,
    annualCents: (j['annualCents'] as num?)?.toInt(),
    partOfPremises: j['partOfPremises'] as bool? ?? true,
    sources: [
      for (final s in (j['sources'] as List?) ?? const [])
        AssetSource.fromJson((s as Map).cast<String, Object?>()),
    ],
    openingLineId: j['openingLineId'] as String? ?? '',
    priorCents: (j['priorCents'] as num?)?.toInt() ?? 0,
    disposedOn: Dates.tryParseIso(j['disposedOn']),
    disposal: DisposalKind.values
        .where((d) => d.name == j['disposal'])
        .firstOrNull,
    salePriceCents: (j['salePriceCents'] as num?)?.toInt() ?? 0,
    disposalReason: j['disposalReason'] as String? ?? '',
    notes: j['notes'] as String? ?? '',
    createdAt: Dates.tryParseIso(j['createdAt']),
  );
}

const fixedAssetType = EntityType<FixedAsset>(
  store: 'fixed_assets',
  sync: SyncType('immobilisation', '0u'),
  fromJson: FixedAsset.fromJson,
  label: 'Immobilisations',
);
