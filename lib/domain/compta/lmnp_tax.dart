import 'allocation.dart';
import 'fiscal_rules.dart';

/// Amortissements différés ou déficits d'une année, encore utilisables.
class TaxStock {
  const TaxStock({required this.year, required this.cents});
  final int year;
  final int cents;

  Map<String, Object?> toJson() => {'year': year, 'cents': cents};
  factory TaxStock.fromJson(Map<String, Object?> j) => TaxStock(
    year: (j['year'] as num?)?.toInt() ?? 0,
    cents: (j['cents'] as num?)?.toInt() ?? 0,
  );
}

int stockTotal(Iterable<TaxStock> l) => l.fold(0, (t, s) => t + s.cents);

/// Amortissement comptable d'une immobilisation, et ce que l'impôt en fait.
class AssetTaxShare {
  const AssetTaxShare({
    required this.assetId,
    required this.bookedCents,
    this.deductedCents = 0,
    this.deferredCents = 0,
    this.lostCents = 0,
  });
  final String assetId;
  final int bookedCents;
  final int deductedCents;
  final int deferredCents;
  final int lostCents;

  Map<String, Object?> toJson() => {
    'assetId': assetId,
    'booked': bookedCents,
    'deducted': deductedCents,
    'deferred': deferredCents,
    'lost': lostCents,
  };
  factory AssetTaxShare.fromJson(Map<String, Object?> j) => AssetTaxShare(
    assetId: j['assetId'] as String? ?? '',
    bookedCents: (j['booked'] as num?)?.toInt() ?? 0,
    deductedCents: (j['deducted'] as num?)?.toInt() ?? 0,
    deferredCents: (j['deferred'] as num?)?.toInt() ?? 0,
    lostCents: (j['lost'] as num?)?.toInt() ?? 0,
  );
}

/// Dotation d'une immobilisation pour l'année.
typedef AssetCharge = ({
  String assetId,
  String? buildingId,
  int cents,
  bool premises,
});

/// Données d'un exercice de location meublée non professionnelle.
class LmnpInput {
  const LmnpInput({
    required this.year,
    required this.incomeCents,
    required this.chargesCents,
    this.generalCents = 0,
    this.generalInLimit = true,
    this.assets = const [],
    this.premisesBaseCents = 0,
    this.householdShareCents,
    this.surplus = const {},
    this.deferred = const [],
    this.deficits = const [],
    this.deficitsFirst = false,
  });
  final int year;
  final int incomeCents;

  /// Toutes les charges hors amortissement, frais généraux compris.
  final int chargesCents;

  /// Dont frais liés à l'activité et non à un bien (comptable…).
  final int generalCents;

  /// Les frais généraux réduisent aussi la limite d'amortissement.
  final bool generalInLimit;
  final List<AssetCharge> assets;

  /// Valeur brute des locaux, hors terrain (règles 2027).
  final int premisesBaseCents;

  /// Part du plafond du foyer (null : ce contribuable est seul).
  final int? householdShareCents;

  /// Loyers − charges de chaque bien, pour répartir la part non déduite.
  final Map<String?, int> surplus;
  final List<TaxStock> deferred;
  final List<TaxStock> deficits;

  /// Utiliser les déficits avant les amortissements différés.
  final bool deficitsFirst;

  int get bookedCents => assets.fold(0, (t, a) => t + a.cents);
  int get premisesCents =>
      assets.where((a) => a.premises).fold(0, (t, a) => t + a.cents);

  LmnpInput copyWith({
    int? chargesCents,
    bool? generalInLimit,
    bool? deficitsFirst,
    int? householdShareCents,
    List<TaxStock>? deferred,
    List<TaxStock>? deficits,
  }) => LmnpInput(
    year: year,
    incomeCents: incomeCents,
    chargesCents: chargesCents ?? this.chargesCents,
    generalCents: generalCents,
    generalInLimit: generalInLimit ?? this.generalInLimit,
    assets: assets,
    premisesBaseCents: premisesBaseCents,
    householdShareCents: householdShareCents ?? this.householdShareCents,
    surplus: surplus,
    deferred: deferred ?? this.deferred,
    deficits: deficits ?? this.deficits,
    deficitsFirst: deficitsFirst ?? this.deficitsFirst,
  );
}

/// Résultat fiscal, étape par étape.
class LmnpResult {
  const LmnpResult({
    required this.year,
    required this.beforeCents,
    required this.limitCents,
    required this.bookedCents,
    required this.allowedCents,
    required this.deductedCents,
    required this.newDeferredCents,
    required this.lostCents,
    required this.usedDeferredCents,
    required this.usedDeficitCents,
    required this.newDeficitCents,
    required this.expiredCents,
    required this.taxableCents,
    required this.deferred,
    required this.deficits,
    required this.shares,
    this.pendingRules = false,
  });

  final int year;

  /// Produits − charges, avant amortissement.
  final int beforeCents;

  /// Limite d'amortissement : loyers − charges retenues.
  final int limitCents;
  final int bookedCents;

  /// Amortissement après les plafonds propres aux locaux.
  final int allowedCents;
  final int deductedCents;
  final int newDeferredCents;
  final int lostCents;
  final int usedDeferredCents;
  final int usedDeficitCents;
  final int newDeficitCents;

  /// Reports arrivés à leur terme cette année sans avoir servi.
  final int expiredCents;

  /// Bénéfice imposable (0 en cas de déficit : voir [newDeficitCents]).
  final int taxableCents;
  final List<TaxStock> deferred;
  final List<TaxStock> deficits;
  final List<AssetTaxShare> shares;

  /// Calculé avec des règles annoncées, pas encore publiées.
  final bool pendingRules;

  /// Résultat comptable, amortissements compris.
  int get bookResultCents => beforeCents - bookedCents;

  /// Résultat fiscal avant imputation des déficits antérieurs.
  int get beforeDeficitsCents =>
      taxableCents + usedDeficitCents - newDeficitCents;

  Map<String, Object?> toJson() => {
    'year': year,
    'before': beforeCents,
    'limit': limitCents,
    'booked': bookedCents,
    'allowed': allowedCents,
    'deducted': deductedCents,
    'newDeferred': newDeferredCents,
    'lost': lostCents,
    'usedDeferred': usedDeferredCents,
    'usedDeficit': usedDeficitCents,
    'newDeficit': newDeficitCents,
    'expired': expiredCents,
    'taxable': taxableCents,
    'deferred': [for (final s in deferred) s.toJson()],
    'deficits': [for (final s in deficits) s.toJson()],
    'shares': [for (final s in shares) s.toJson()],
  };

  factory LmnpResult.fromJson(Map<String, Object?> j) {
    int n(String k) => (j[k] as num?)?.toInt() ?? 0;
    List<T> l<T>(String k, T Function(Map<String, Object?>) f) => [
      for (final x in (j[k] as List?) ?? const [])
        f((x as Map).cast<String, Object?>()),
    ];
    return LmnpResult(
      year: n('year'),
      beforeCents: n('before'),
      limitCents: n('limit'),
      bookedCents: n('booked'),
      allowedCents: n('allowed'),
      deductedCents: n('deducted'),
      newDeferredCents: n('newDeferred'),
      lostCents: n('lost'),
      usedDeferredCents: n('usedDeferred'),
      usedDeficitCents: n('usedDeficit'),
      newDeficitCents: n('newDeficit'),
      expiredCents: n('expired'),
      taxableCents: n('taxable'),
      deferred: l('deferred', TaxStock.fromJson),
      deficits: l('deficits', TaxStock.fromJson),
      shares: l('shares', AssetTaxShare.fromJson),
    );
  }
}

/// Amortissement des locaux admis avant partage du plafond du foyer.
int premisesAllowance(int chargeCents, int baseCents, int year) {
  final rate = FiscalRules.find(
    FiscalRules.premisesMaxRate,
    DateTime(year, 12, 31),
  );
  if (rate == null) return chargeCents;
  final max = (baseCents * rate.value / 10000).round();
  return chargeCents < max ? chargeCents : max;
}

/// Partage le plafond du foyer au prorata des amortissements admissibles.
List<int> shareHouseholdCap(List<int> allowed, int year) {
  final cap = FiscalRules.find(
    FiscalRules.premisesHouseholdCap,
    DateTime(year, 12, 31),
  );
  final total = allowed.fold(0, (t, a) => t + a);
  return cap == null || total <= cap.value
      ? allowed
      : allocate(cap.value, allowed);
}

/// Résultat fiscal d'une location meublée non professionnelle au réel.
LmnpResult computeLmnp(LmnpInput i) {
  int low(int a, int b) => a < b ? a : b;
  int positive(int a) => a < 0 ? 0 : a;
  final day = DateTime(i.year, 12, 31);
  final before = i.incomeCents - i.chargesCents;
  final limit = positive(before + (i.generalInLimit ? 0 : i.generalCents));

  // 1. Plafonds propres aux locaux.
  var premises = premisesAllowance(
    i.premisesCents,
    i.premisesBaseCents,
    i.year,
  );
  premises = low(
    premises,
    i.householdShareCents ?? shareHouseholdCap([premises], i.year).single,
  );
  final allowed = premises + i.bookedCents - i.premisesCents;

  // 2. Limite des loyers.
  final deducted = low(allowed, limit);
  final refused = i.bookedCents - deducted;
  final carry = FiscalRules.find(FiscalRules.deferralAllowed, day)!.value == 1;
  final after = before - deducted;

  // 3. Reports.
  final years = FiscalRules.find(FiscalRules.deficitYears, day)!.value;
  final end = FiscalRules.find(FiscalRules.deferralEnd, day)?.value;
  final deficits = [
    for (final s in i.deficits)
      if (s.year + years >= i.year && s.cents > 0) s,
  ]..sort((a, b) => a.year - b.year);
  final deferred = [
    for (final s in i.deferred)
      if ((end == null || i.year <= end) && s.cents > 0) s,
  ]..sort((a, b) => a.year - b.year);
  final expired =
      stockTotal(i.deficits) +
      stockTotal(i.deferred) -
      stockTotal(deficits) -
      stockTotal(deferred);
  (int, List<TaxStock>) use(List<TaxStock> from, int max) {
    var left = positive(max);
    final rest = <TaxStock>[];
    for (final s in from) {
      final take = low(left, s.cents);
      left -= take;
      if (s.cents > take) {
        rest.add(TaxStock(year: s.year, cents: s.cents - take));
      }
    }
    return (stockTotal(from) - stockTotal(rest), rest);
  }

  var profit = positive(after);
  int usedDeferred;
  int usedDeficit;
  List<TaxStock> restDeferred;
  List<TaxStock> restDeficits;
  if (i.deficitsFirst) {
    (usedDeficit, restDeficits) = use(deficits, profit);
    profit -= usedDeficit;
    (usedDeferred, restDeferred) = use(deferred, low(limit - deducted, profit));
    profit -= usedDeferred;
  } else {
    (usedDeferred, restDeferred) = use(deferred, low(limit - deducted, profit));
    profit -= usedDeferred;
    (usedDeficit, restDeficits) = use(deficits, profit);
    profit -= usedDeficit;
  }
  final deficit = positive(-after);
  return LmnpResult(
    year: i.year,
    beforeCents: before,
    limitCents: limit,
    bookedCents: i.bookedCents,
    allowedCents: allowed,
    deductedCents: deducted,
    newDeferredCents: carry ? refused : 0,
    lostCents: carry ? 0 : refused,
    usedDeferredCents: usedDeferred,
    usedDeficitCents: usedDeficit,
    newDeficitCents: deficit,
    expiredCents: expired,
    taxableCents: profit,
    deferred: [
      ...restDeferred,
      if (carry && refused > 0) TaxStock(year: i.year, cents: refused),
    ],
    deficits: [
      ...restDeficits,
      if (deficit > 0) TaxStock(year: i.year, cents: deficit),
    ],
    shares: _shares(i, allowed, deducted, carry: carry),
    pendingRules: FiscalRules.awaiting(day).isNotEmpty,
  );
}

/// Répartit ce qui n'est pas déduit.
///
/// Les plafonds des locaux se partagent au prorata des dotations. La part
/// écartée par la limite des loyers va aux biens dont l'amortissement dépasse
/// leur propre excédent loyers − charges, au prorata de ces excédents
/// (BOI-BIC-AMT-20-40-10-20, § 100), puis à leurs immobilisations.
List<AssetTaxShare> _shares(
  LmnpInput i,
  int allowed,
  int deducted, {
  required bool carry,
}) {
  final charges = [
    for (final a in i.assets)
      if (a.cents > 0) a,
  ];
  final refused = {for (final a in charges) a.assetId: 0};
  void spread(int cents, List<AssetCharge> on) {
    if (cents <= 0 || on.isEmpty) return;
    final parts = allocate(cents, [
      for (final a in on) a.cents - refused[a.assetId]!,
    ]);
    for (final (n, a) in on.indexed) {
      refused[a.assetId] = refused[a.assetId]! + parts[n];
    }
  }

  spread(i.bookedCents - allowed, charges.where((a) => a.premises).toList());
  int room(String? place) => charges
      .where((a) => a.buildingId == place)
      .fold(0, (t, a) => t + a.cents - refused[a.assetId]!);
  int surplus(String? place) {
    final v = i.surplus[place] ?? 0;
    return v > 0 ? v : 0;
  }

  final places = {for (final a in charges) a.buildingId}.toList();
  var left = allowed - deducted;
  final concerned = [
    for (final k in places)
      if (room(k) > surplus(k)) k,
  ];
  for (var group = concerned; left > 0; group = places) {
    final open = [
      for (final k in group)
        if (room(k) > 0) k,
    ];
    if (open.isEmpty) {
      if (identical(group, places)) break;
      continue;
    }
    var weights = [for (final k in open) surplus(k)];
    if (weights.every((w) => w == 0)) {
      weights = [for (final k in open) room(k)];
    }
    final parts = allocate(left, weights);
    for (final (n, k) in open.indexed) {
      final max = room(k);
      final take = parts[n] < max ? parts[n] : max;
      spread(take, charges.where((a) => a.buildingId == k).toList());
      left -= take;
    }
  }
  return [
    for (final a in charges)
      AssetTaxShare(
        assetId: a.assetId,
        bookedCents: a.cents,
        deductedCents: a.cents - refused[a.assetId]!,
        deferredCents: carry ? refused[a.assetId]! : 0,
        lostCents: carry ? 0 : refused[a.assetId]!,
      ),
  ];
}
