import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';
import 'lease_contract.dart';

/// Un bail : relie un bien à un ou plusieurs locataires, avec les montants.
class Lease implements Entity {
  Lease({
    required this.id,
    required this.propertyId,
    required this.tenantIds,
    required this.startDate,
    this.endDate,
    required this.rentCents,
    this.chargesCents = 0,
    this.dueDay = 1,
    this.paymentDay = 5,
    this.sendReceipts = true,
    this.depositCents = 0,
    this.depositReceivedOn,
    this.notes = '',
    this.durationMonths,
    this.irlQuarter = '',
    this.irlValue,
    this.chargesFlat = false,
    this.paymentMethod = '',
    this.tenseZone = false,
    this.referenceRentCents,
    this.majoredReferenceRentCents,
    this.rentSupplementCents,
    this.previousRentCents,
    this.worksDescription = '',
    this.specialConditions = '',
    this.contract = const LeaseContract(),
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  @override
  final String id;
  final String propertyId;
  final List<String> tenantIds;
  final DateTime startDate;

  /// Null tant que le bail est en cours.
  final DateTime? endDate;

  /// Loyer hors charges, en centimes.
  final int rentCents;

  /// Provision pour charges, en centimes.
  final int chargesCents;

  /// Jour d'échéance du loyer dans le mois.
  final int dueDay;

  /// Jour où le locataire paie habituellement (date proposée par défaut).
  final int paymentDay;

  /// Envoyer la quittance par e-mail à chaque paiement validé.
  final bool sendReceipts;
  final int depositCents;

  /// Encaissement du dépôt de garantie (null = non renseigné).
  final DateTime? depositReceivedOn;
  final String notes;

  // Clauses du contrat de bail (document généré). Vide = laissé en blanc
  // sur le document, à compléter à la main.

  /// Durée du bail en mois (null = durée minimale légale du régime).
  final int? durationMonths;

  /// Trimestre de référence de l'IRL (ex. « 2e trimestre 2026 »).
  final String irlQuarter;
  final double? irlValue;

  /// Charges au forfait (sinon provisions avec régularisation annuelle).
  final bool chargesFlat;

  /// Modalité de paiement (virement, prélèvement…).
  final String paymentMethod;

  /// Zone tendue : encadrement des loyers.
  final bool tenseZone;
  final int? referenceRentCents;
  final int? majoredReferenceRentCents;
  final int? rentSupplementCents;

  /// Dernier loyer acquitté par le précédent locataire.
  final int? previousRentCents;

  /// Travaux réalisés depuis le dernier bail.
  final String worksDescription;

  /// Conditions particulières.
  final String specialConditions;

  /// Autres clauses du contrat de bail généré.
  final LeaseContract contract;
  final DateTime createdAt;

  int get totalCents => rentCents + chargesCents;

  /// Le bail couvre-t-il (au moins en partie) le mois donné ?
  bool coversMonth(int year, int month) {
    final first = Dates.firstDayOfMonth(year, month);
    final last = Dates.lastDayOfMonth(year, month);
    if (startDate.isAfter(last)) return false;
    if (endDate != null && endDate!.isBefore(first)) return false;
    return true;
  }

  /// Bail en vigueur ce jour-là : locataire entré et pas encore sorti (la
  /// date de fin est le dernier jour d'occupation).
  bool isActiveOn(DateTime day) {
    final d = _day(day);
    if (_day(startDate).isAfter(d)) return false;
    return endDate == null || !_day(endDate!).isBefore(d);
  }

  /// Bail en cours aujourd'hui : c'est lui qui rend le lot « loué » (stats,
  /// occupation, vacance). Un bail terminé, même ce mois-ci, ne compte plus.
  /// Pour les loyers d'un mois, voir [coversMonth] : le mois de sortie reste
  /// dû, au prorata.
  bool get isActive => isActiveOn(DateTime.now());

  /// Bail signé qui n'a pas encore commencé.
  bool get isUpcoming => _day(startDate).isAfter(_day(DateTime.now()));

  /// Bail terminé (date de fin passée).
  bool get isEnded =>
      endDate != null && _day(endDate!).isBefore(_day(DateTime.now()));

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  /// Premier jour du mois couvert par le bail (date d'entrée si en cours de mois).
  DateTime periodStart(int year, int month) {
    final first = Dates.firstDayOfMonth(year, month);
    final start = _day(startDate);
    return start.isAfter(first) ? start : first;
  }

  /// Dernier jour du mois couvert par le bail (date de sortie si en cours de mois).
  DateTime periodEnd(int year, int month) {
    final last = Dates.lastDayOfMonth(year, month);
    if (endDate == null) return last;
    final end = _day(endDate!);
    return end.isBefore(last) ? end : last;
  }

  /// Nombre de jours occupés dans le mois.
  int occupiedDays(int year, int month) {
    if (!coversMonth(year, month)) return 0;
    return Dates.daysInclusive(
      periodStart(year, month),
      periodEnd(year, month),
    );
  }

  /// Entrée ou sortie en cours de mois : loyer et charges au prorata des jours.
  bool isProrated(int year, int month) =>
      occupiedDays(year, month) < Dates.lastDayOfMonth(year, month).day;

  int _prorata(int cents, int year, int month) {
    if (!isProrated(year, month)) return cents;
    final days = Dates.lastDayOfMonth(year, month).day;
    return (cents * occupiedDays(year, month) / days).round();
  }

  int rentForMonth(int year, int month) => _prorata(rentCents, year, month);
  int chargesForMonth(int year, int month) =>
      _prorata(chargesCents, year, month);
  int totalForMonth(int year, int month) =>
      rentForMonth(year, month) + chargesForMonth(year, month);

  /// Date de paiement proposée par défaut : le jour de paiement habituel du
  /// mois du loyer (même s'il est à venir), jamais avant l'entrée dans les lieux.
  DateTime defaultPaymentDate(int year, int month) {
    final lastDay = Dates.lastDayOfMonth(year, month).day;
    final date = DateTime(year, month, paymentDay.clamp(1, lastDay));
    final start = periodStart(year, month);
    return date.isBefore(start) ? start : date;
  }

  Lease copyWith({
    String? propertyId,
    List<String>? tenantIds,
    DateTime? startDate,
    DateTime? endDate,
    bool clearEndDate = false,
    int? rentCents,
    int? chargesCents,
    int? dueDay,
    int? paymentDay,
    bool? sendReceipts,
    int? depositCents,
    String? notes,
  }) => Lease(
    id: id,
    propertyId: propertyId ?? this.propertyId,
    tenantIds: tenantIds ?? this.tenantIds,
    startDate: startDate ?? this.startDate,
    endDate: clearEndDate ? null : (endDate ?? this.endDate),
    rentCents: rentCents ?? this.rentCents,
    chargesCents: chargesCents ?? this.chargesCents,
    dueDay: dueDay ?? this.dueDay,
    paymentDay: paymentDay ?? this.paymentDay,
    sendReceipts: sendReceipts ?? this.sendReceipts,
    depositCents: depositCents ?? this.depositCents,
    depositReceivedOn: depositReceivedOn,
    notes: notes ?? this.notes,
    durationMonths: durationMonths,
    irlQuarter: irlQuarter,
    irlValue: irlValue,
    chargesFlat: chargesFlat,
    paymentMethod: paymentMethod,
    tenseZone: tenseZone,
    referenceRentCents: referenceRentCents,
    majoredReferenceRentCents: majoredReferenceRentCents,
    rentSupplementCents: rentSupplementCents,
    previousRentCents: previousRentCents,
    worksDescription: worksDescription,
    specialConditions: specialConditions,
    contract: contract,
    createdAt: createdAt,
  );

  /// Même bail avec d'autres clauses de contrat.
  Lease withDocumentTerms({
    required int? durationMonths,
    required String irlQuarter,
    required double? irlValue,
    required bool chargesFlat,
    required String paymentMethod,
    required int? previousRentCents,
    required String worksDescription,
    required String specialConditions,
    required LeaseContract contract,
  }) => Lease(
    id: id,
    propertyId: propertyId,
    tenantIds: tenantIds,
    startDate: startDate,
    endDate: endDate,
    rentCents: rentCents,
    chargesCents: chargesCents,
    dueDay: dueDay,
    paymentDay: paymentDay,
    sendReceipts: sendReceipts,
    depositCents: depositCents,
    depositReceivedOn: depositReceivedOn,
    notes: notes,
    durationMonths: durationMonths,
    irlQuarter: irlQuarter,
    irlValue: irlValue,
    chargesFlat: chargesFlat,
    paymentMethod: paymentMethod,
    tenseZone: tenseZone,
    referenceRentCents: referenceRentCents,
    majoredReferenceRentCents: majoredReferenceRentCents,
    rentSupplementCents: rentSupplementCents,
    previousRentCents: previousRentCents,
    worksDescription: worksDescription,
    specialConditions: specialConditions,
    contract: contract,
    createdAt: createdAt,
  );

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'propertyId': propertyId,
    'tenantIds': tenantIds,
    'startDate': Dates.isoDate(startDate),
    'endDate': endDate == null ? null : Dates.isoDate(endDate!),
    'rentCents': rentCents,
    'chargesCents': chargesCents,
    'dueDay': dueDay,
    'paymentDay': paymentDay,
    'sendReceipts': sendReceipts,
    'depositCents': depositCents,
    'depositReceivedOn': depositReceivedOn == null
        ? null
        : Dates.isoDate(depositReceivedOn!),
    'notes': notes,
    'durationMonths': durationMonths,
    'irlQuarter': irlQuarter,
    'irlValue': irlValue,
    'chargesFlat': chargesFlat,
    'paymentMethod': paymentMethod,
    'tenseZone': tenseZone,
    'referenceRentCents': referenceRentCents,
    'majoredReferenceRentCents': majoredReferenceRentCents,
    'rentSupplementCents': rentSupplementCents,
    'previousRentCents': previousRentCents,
    'worksDescription': worksDescription,
    'specialConditions': specialConditions,
    'contract': contract.toJson(),
    'createdAt': createdAt.toIso8601String(),
  };

  factory Lease.fromJson(Map<String, Object?> json) => Lease(
    id: json['id'] as String,
    propertyId: json['propertyId'] as String,
    tenantIds:
        (json['tenantIds'] as List?)?.cast<String>().toList() ?? const [],
    startDate: Dates.tryParseIso(json['startDate']) ?? DateTime.now(),
    endDate: Dates.tryParseIso(json['endDate']),
    rentCents: (json['rentCents'] as num?)?.toInt() ?? 0,
    chargesCents: (json['chargesCents'] as num?)?.toInt() ?? 0,
    dueDay: (json['dueDay'] as num?)?.toInt() ?? 1,
    paymentDay: (json['paymentDay'] as num?)?.toInt() ?? 5,
    sendReceipts: json['sendReceipts'] as bool? ?? true,
    depositCents: (json['depositCents'] as num?)?.toInt() ?? 0,
    depositReceivedOn: Dates.tryParseIso(json['depositReceivedOn']),
    notes: json['notes'] as String? ?? '',
    durationMonths: (json['durationMonths'] as num?)?.toInt(),
    irlQuarter: json['irlQuarter'] as String? ?? '',
    irlValue: (json['irlValue'] as num?)?.toDouble(),
    chargesFlat: json['chargesFlat'] as bool? ?? false,
    paymentMethod: json['paymentMethod'] as String? ?? '',
    tenseZone: json['tenseZone'] as bool? ?? false,
    referenceRentCents: (json['referenceRentCents'] as num?)?.toInt(),
    majoredReferenceRentCents: (json['majoredReferenceRentCents'] as num?)
        ?.toInt(),
    rentSupplementCents: (json['rentSupplementCents'] as num?)?.toInt(),
    previousRentCents: (json['previousRentCents'] as num?)?.toInt(),
    worksDescription: json['worksDescription'] as String? ?? '',
    specialConditions: json['specialConditions'] as String? ?? '',
    contract: LeaseContract.fromJson(json['contract']),
    createdAt: Dates.tryParseIso(json['createdAt']),
  );
}

const leaseType = EntityType<Lease>(
  store: 'leases',
  sync: SyncType.lease,
  fromJson: Lease.fromJson,
  label: 'Baux',
);
