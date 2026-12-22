import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';
import '../../../domain/compta/lmnp_tax.dart';
import '../../societes/models/company.dart';

/// Régimes gérés. Les autres sont bloqués, jamais simulés.
enum BookRegime {
  lmnpReel('LMNP au réel'),
  sciIs("SCI à l'IS");

  const BookRegime(this.label);
  final String label;

  static BookRegime? forCompany(CompanyKind k) => switch (k) {
    CompanyKind.personal => lmnpReel,
    CompanyKind.sciIs => sciIs,
    _ => null,
  };
}

enum TreasuryMode {
  exploitant108("Compte personnel de l'exploitant"),
  banque512('Compte bancaire dédié');

  const TreasuryMode(this.label);
  final String label;
}

/// Frais d'acquisition : choix unique de l'entité (point V7).
enum AcquisitionFees {
  charges('Passés en charges'),
  immobilisation('Intégrés au coût du bien');

  const AcquisitionFees(this.label);
  final String label;
}

/// Un solde de départ.
class OpeningLine {
  const OpeningLine({
    required this.id,
    required this.account,
    this.label = '',
    this.debitCents = 0,
    this.creditCents = 0,
    this.buildingId,
    this.loanId,
  });
  final String id;
  final String account;
  final String label;
  final int debitCents;
  final int creditCents;
  final String? buildingId;

  /// Prêt concerné, pour suivre son capital restant dû.
  final String? loanId;

  /// Dette que des paiements de l'année viennent solder.
  bool get isDebt =>
      creditCents > 0 && (account.startsWith('40') || account.startsWith('46'));

  OpeningLine copyWith({
    String? account,
    String? label,
    int? debitCents,
    int? creditCents,
    String? Function()? buildingId,
    String? Function()? loanId,
  }) => OpeningLine(
    id: id,
    account: account ?? this.account,
    label: label ?? this.label,
    debitCents: debitCents ?? this.debitCents,
    creditCents: creditCents ?? this.creditCents,
    buildingId: buildingId == null ? this.buildingId : buildingId(),
    loanId: loanId == null ? this.loanId : loanId(),
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'account': account,
    'label': label,
    'debitCents': debitCents,
    'creditCents': creditCents,
    'buildingId': buildingId,
    'loanId': loanId,
  };

  factory OpeningLine.fromJson(Map<String, Object?> j) => OpeningLine(
    id: j['id'] as String? ?? '',
    account: j['account'] as String? ?? '',
    label: j['label'] as String? ?? '',
    debitCents: (j['debitCents'] as num?)?.toInt() ?? 0,
    creditCents: (j['creditCents'] as num?)?.toInt() ?? 0,
    buildingId: j['buildingId'] as String?,
    loanId: j['loanId'] as String?,
  );
}

/// Associé d'une société. Son compte courant porte le même nom.
class Partner {
  const Partner({
    required this.name,
    required this.shares,
    this.isPerson = true,
  });
  final String name;
  final int shares;

  /// Personne physique (et non une autre société).
  final bool isPerson;

  Map<String, Object?> toJson() => {
    'name': name,
    'shares': shares,
    'isPerson': isPerson,
  };

  factory Partner.fromJson(Map<String, Object?> j) => Partner(
    name: j['name'] as String? ?? '',
    shares: (j['shares'] as num?)?.toInt() ?? 0,
    isPerson: j['isPerson'] as bool? ?? true,
  );
}

/// Comptabilité d'une entité : régime, début, soldes de départ. Son
/// identifiant est celui de la société.
class AccountingBook implements Entity {
  AccountingBook({
    required this.id,
    this.regime = BookRegime.lmnpReel,
    this.treasury = TreasuryMode.exploitant108,
    required this.startDate,
    this.ownerName = '',
    this.acquisitionFees,
    this.openingDone = false,
    this.opening = const [],
    this.household = '',
    this.deferred = const [],
    this.deficits = const [],
    this.partners = const [],
    this.capitalPaidUp,
    this.rentTaxExemptions = const {},
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  @override
  final String id;
  final BookRegime regime;
  final TreasuryMode treasury;

  /// Premier jour tenu dans l'application ; avant, tout est dans les soldes.
  final DateTime startDate;

  /// Exploitant en LMNP : ses avances vont au compte 108, celles d'une autre
  /// personne sont une dette envers elle.
  final String ownerName;
  final AcquisitionFees? acquisitionFees;

  /// Soldes de départ relus (ou activité nouvelle, sans solde).
  final bool openingDone;
  final List<OpeningLine> opening;

  /// Foyer fiscal (LMNP) : les entités du même foyer partagent les plafonds.
  final String household;

  /// Reports fiscaux au départ : amortissements différés et déficits.
  final List<TaxStock> deferred;
  final List<TaxStock> deficits;

  /// SCI : associés, et capital entièrement versé (null : à renseigner).
  final List<Partner> partners;
  final bool? capitalPaidUp;

  /// SCI : immeubles exonérés de contribution sur les revenus locatifs, avec
  /// leur motif.
  final Map<String, String> rentTaxExemptions;
  final DateTime createdAt;

  /// Part du capital détenue par des personnes, en centièmes de pour cent.
  int? get individualsShare {
    final all = partners.fold(0, (t, p) => t + p.shares);
    if (all <= 0) return null;
    final people = partners
        .where((p) => p.isPerson)
        .fold(0, (t, p) => t + p.shares);
    return people * 10000 ~/ all;
  }

  bool get isSci => regime == BookRegime.sciIs;
  int get openingDebit => opening.fold(0, (s, l) => s + l.debitCents);
  int get openingCredit => opening.fold(0, (s, l) => s + l.creditCents);
  int get openingGap => openingDebit - openingCredit;

  AccountingBook copyWith({bool? openingDone, List<OpeningLine>? opening}) =>
      AccountingBook(
        id: id,
        regime: regime,
        treasury: treasury,
        startDate: startDate,
        ownerName: ownerName,
        acquisitionFees: acquisitionFees,
        openingDone: openingDone ?? this.openingDone,
        opening: opening ?? this.opening,
        household: household,
        deferred: deferred,
        deficits: deficits,
        partners: partners,
        capitalPaidUp: capitalPaidUp,
        rentTaxExemptions: rentTaxExemptions,
        createdAt: createdAt,
      );

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'regime': regime.name,
    'treasury': treasury.name,
    'startDate': Dates.isoDate(startDate),
    'ownerName': ownerName,
    'acquisitionFees': acquisitionFees?.name,
    'openingDone': openingDone,
    'opening': opening.map((l) => l.toJson()).toList(),
    'household': household,
    'deferred': deferred.map((s) => s.toJson()).toList(),
    'deficits': deficits.map((s) => s.toJson()).toList(),
    'partners': partners.map((p) => p.toJson()).toList(),
    'capitalPaidUp': capitalPaidUp,
    'rentTaxExemptions': rentTaxExemptions,
    'createdAt': createdAt.toIso8601String(),
  };

  factory AccountingBook.fromJson(Map<String, Object?> j) => AccountingBook(
    id: j['id'] as String,
    regime: BookRegime.values.firstWhere(
      (r) => r.name == j['regime'],
      orElse: () => BookRegime.lmnpReel,
    ),
    treasury: TreasuryMode.values.firstWhere(
      (t) => t.name == j['treasury'],
      orElse: () => TreasuryMode.exploitant108,
    ),
    startDate: Dates.tryParseIso(j['startDate']) ?? DateTime(2026),
    ownerName: j['ownerName'] as String? ?? '',
    acquisitionFees: AcquisitionFees.values
        .where((f) => f.name == j['acquisitionFees'])
        .firstOrNull,
    openingDone: j['openingDone'] as bool? ?? false,
    opening: [
      for (final l in (j['opening'] as List?) ?? const [])
        OpeningLine.fromJson((l as Map).cast<String, Object?>()),
    ],
    household: j['household'] as String? ?? '',
    deferred: _stocks(j['deferred']),
    deficits: _stocks(j['deficits']),
    partners: [
      for (final p in (j['partners'] as List?) ?? const [])
        Partner.fromJson((p as Map).cast<String, Object?>()),
    ],
    capitalPaidUp: j['capitalPaidUp'] as bool?,
    rentTaxExemptions: ((j['rentTaxExemptions'] as Map?) ?? const {})
        .cast<String, String>(),
    createdAt: Dates.tryParseIso(j['createdAt']),
  );
}

List<TaxStock> _stocks(Object? l) => [
  for (final s in (l as List?) ?? const [])
    TaxStock.fromJson((s as Map).cast<String, Object?>()),
];

const accountingBookType = EntityType<AccountingBook>(
  store: 'accounting_books',
  sync: SyncType('comptabilite', '0q'),
  fromJson: AccountingBook.fromJson,
  label: 'Comptabilités',
);
