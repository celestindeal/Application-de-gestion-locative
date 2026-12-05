import 'package:flutter/material.dart';

import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';

/// Nature d'une charge d'exploitation.
enum ChargeCategory {
  copropriete('Charges de copropriété', Icons.apartment_outlined),
  taxeFonciere('Taxe foncière', Icons.account_balance_outlined),
  assurance('Assurance (PNO)', Icons.shield_outlined),
  impot('Impôts sur les revenus', Icons.receipt_long_outlined),
  cfe('CFE', Icons.request_quote_outlined),
  gestion('Gestion locative, agence', Icons.support_agent_outlined),
  comptabilite('Comptabilité, juridique', Icons.calculate_outlined),
  entretien('Entretien, petites réparations', Icons.handyman_outlined),
  energie('Eau, énergie', Icons.bolt_outlined),
  banque('Frais bancaires', Icons.credit_card_outlined),
  autre('Autre', Icons.more_horiz);

  const ChargeCategory(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// Une dépense d'exploitation d'un immeuble (ou d'un seul de ses lots) :
/// copropriété, taxe foncière, assurance, impôts, gestion…
///
/// Les travaux n'en font pas partie : ils sont suivis par chantier et
/// comptés dans le coût de revient.
class Charge implements Entity {
  Charge({
    required this.id,
    required this.buildingId,
    this.propertyId,
    this.category = ChargeCategory.autre,
    this.label = '',
    this.amountCents = 0,
    required this.date,
    this.notes = '',
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  @override
  final String id;
  final String buildingId;

  /// Lot concerné (null = tout l'immeuble, réparti entre les lots).
  final String? propertyId;
  final ChargeCategory category;

  /// Précision facultative (ex. « Appel de fonds T1 »).
  final String label;

  /// Montant payé, TTC.
  final int amountCents;

  /// Date de paiement : détermine l'année de la charge.
  final DateTime date;
  final String notes;
  final DateTime createdAt;

  int get year => date.year;

  String get title => label.isEmpty ? category.label : label;

  /// Même charge, payée un an plus tard (reprise d'une année sur l'autre).
  Charge nextYear(String newId) => Charge(
    id: newId,
    buildingId: buildingId,
    propertyId: propertyId,
    category: category,
    label: label,
    amountCents: amountCents,
    date: DateTime(date.year + 1, date.month, date.day),
    notes: notes,
  );

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'buildingId': buildingId,
    'propertyId': propertyId,
    'category': category.name,
    'label': label,
    'amountCents': amountCents,
    'date': Dates.isoDate(date),
    'notes': notes,
    'createdAt': createdAt.toIso8601String(),
  };

  factory Charge.fromJson(Map<String, Object?> j) => Charge(
    id: j['id'] as String,
    buildingId: j['buildingId'] as String? ?? '',
    propertyId: j['propertyId'] as String?,
    category: ChargeCategory.values.firstWhere(
      (c) => c.name == j['category'],
      orElse: () => ChargeCategory.autre,
    ),
    label: j['label'] as String? ?? '',
    amountCents: (j['amountCents'] as num?)?.toInt() ?? 0,
    date: Dates.tryParseIso(j['date']) ?? DateTime.now(),
    notes: j['notes'] as String? ?? '',
    createdAt: Dates.tryParseIso(j['createdAt']),
  );
}

const chargeType = EntityType<Charge>(
  store: 'charges',
  sync: SyncType('charge', '0l'),
  fromJson: Charge.fromJson,
  label: 'Charges',
);
