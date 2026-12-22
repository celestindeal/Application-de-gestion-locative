import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';

/// Régularisation de fin d'année, annulée au premier jour de l'année suivante.
/// Le `name` est enregistré : ne jamais le renommer.
enum AdjustmentKind {
  factureARecevoir('Facture à recevoir', '408100'),
  chargeAvance("Charge payée d'avance", '486000'),
  loyerDu('Loyer dû, pas encore reçu', '411000'),
  loyerAvance("Loyer reçu d'avance", '487000'),
  interetsCourus('Intérêts courus', '168840');

  const AdjustmentKind(this.label, this.balanceAccount);
  final String label;

  /// Compte de bilan mouvementé.
  final String balanceAccount;

  /// Augmente les charges ou les produits de l'année (sinon les diminue).
  int get balanceSign => switch (this) {
    factureARecevoir || loyerAvance || interetsCourus => -1,
    chargeAvance || loyerDu => 1,
  };
}

/// Régularisation ajoutée à la main.
class ManualAdjustment {
  const ManualAdjustment({
    required this.id,
    required this.kind,
    required this.label,
    required this.account,
    required this.amountCents,
    this.buildingId,
  });
  final String id;
  final AdjustmentKind kind;
  final String label;

  /// Compte de charge ou de produit.
  final String account;
  final int amountCents;
  final String? buildingId;

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'label': label,
    'account': account,
    'amountCents': amountCents,
    'buildingId': buildingId,
  };

  factory ManualAdjustment.fromJson(Map<String, Object?> j) => ManualAdjustment(
    id: j['id'] as String? ?? '',
    kind: AdjustmentKind.values.firstWhere(
      (k) => k.name == j['kind'],
      orElse: () => AdjustmentKind.factureARecevoir,
    ),
    label: j['label'] as String? ?? '',
    account: j['account'] as String? ?? '',
    amountCents: (j['amountCents'] as num?)?.toInt() ?? 0,
    buildingId: j['buildingId'] as String?,
  );
}

/// Préparation de la clôture d'un exercice. L'exercice n'est clos que par
/// l'écriture de clôture (`EntryOrigin.cloture`), créée une seule fois sur le
/// serveur.
class FiscalClosing implements Entity {
  FiscalClosing({
    required this.companyId,
    required this.year,
    this.excluded = const {},
    this.extra = const [],
    this.loanBalances = const {},
    this.bankCents,
    this.rulesCheckedOn,
    this.generalInLimit,
    this.deficitsFirst = false,
    this.otherIncomeCents,
    DateTime? createdAt,
  }) : id = idFor(companyId, year),
       createdAt = createdAt ?? DateTime.now();

  /// Le même sur tous les appareils.
  static String idFor(String companyId, int year) =>
      const Uuid().v5(Namespace.url.value, 'exercice:$companyId:$year');

  @override
  final String id;
  final String companyId;

  /// Exercice, désigné par l'année de sa clôture.
  final int year;

  /// Régularisations proposées et écartées, avec leur motif.
  final Map<String, String> excluded;
  final List<ManualAdjustment> extra;

  /// Capital restant dû d'après l'attestation de la banque, par prêt.
  final Map<String, int> loanBalances;

  /// Solde du relevé bancaire à la clôture.
  final int? bankCents;

  /// Règles fiscales relues par l'utilisateur.
  final DateTime? rulesCheckedOn;

  /// LMNP : les frais généraux réduisent la limite d'amortissement (null :
  /// choix pas encore fait).
  final bool? generalInLimit;

  /// Utiliser les déficits avant les amortissements différés.
  final bool deficitsFirst;

  /// Autres revenus d'activité du foyer, pour surveiller le statut
  /// professionnel.
  final int? otherIncomeCents;
  final DateTime createdAt;

  FiscalClosing copyWith({
    Map<String, String>? excluded,
    List<ManualAdjustment>? extra,
    Map<String, int>? loanBalances,
    int? Function()? bankCents,
    DateTime? Function()? rulesCheckedOn,
    bool? generalInLimit,
    bool? deficitsFirst,
    int? otherIncomeCents,
  }) => FiscalClosing(
    companyId: companyId,
    year: year,
    excluded: excluded ?? this.excluded,
    extra: extra ?? this.extra,
    loanBalances: loanBalances ?? this.loanBalances,
    bankCents: bankCents == null ? this.bankCents : bankCents(),
    rulesCheckedOn: rulesCheckedOn == null
        ? this.rulesCheckedOn
        : rulesCheckedOn(),
    generalInLimit: generalInLimit ?? this.generalInLimit,
    deficitsFirst: deficitsFirst ?? this.deficitsFirst,
    otherIncomeCents: otherIncomeCents ?? this.otherIncomeCents,
    createdAt: createdAt,
  );

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'companyId': companyId,
    'year': year,
    'excluded': excluded,
    'extra': extra.map((e) => e.toJson()).toList(),
    'loanBalances': loanBalances,
    'bankCents': bankCents,
    'rulesCheckedOn': rulesCheckedOn == null
        ? null
        : Dates.isoDate(rulesCheckedOn!),
    'generalInLimit': generalInLimit,
    'deficitsFirst': deficitsFirst,
    'otherIncomeCents': otherIncomeCents,
    'createdAt': createdAt.toIso8601String(),
  };

  factory FiscalClosing.fromJson(Map<String, Object?> j) => FiscalClosing(
    companyId: j['companyId'] as String? ?? '',
    year: (j['year'] as num?)?.toInt() ?? 0,
    excluded: ((j['excluded'] as Map?) ?? const {}).cast<String, String>(),
    extra: [
      for (final e in (j['extra'] as List?) ?? const [])
        ManualAdjustment.fromJson((e as Map).cast<String, Object?>()),
    ],
    loanBalances: {
      for (final e in ((j['loanBalances'] as Map?) ?? const {}).entries)
        e.key as String: (e.value as num).toInt(),
    },
    bankCents: (j['bankCents'] as num?)?.toInt(),
    rulesCheckedOn: Dates.tryParseIso(j['rulesCheckedOn']),
    generalInLimit: j['generalInLimit'] as bool?,
    deficitsFirst: j['deficitsFirst'] as bool? ?? false,
    otherIncomeCents: (j['otherIncomeCents'] as num?)?.toInt(),
    createdAt: Dates.tryParseIso(j['createdAt']),
  );
}

const fiscalClosingType = EntityType<FiscalClosing>(
  store: 'fiscal_closings',
  sync: SyncType('exercice', '0v'),
  fromJson: FiscalClosing.fromJson,
  label: 'Clôtures',
);
