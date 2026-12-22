import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';

/// Journaux. Le `name` est enregistré : ne jamais le renommer.
enum JournalCode {
  an('AN', 'À-nouveaux'),
  ha('HA', 'Achats'),
  lo('LO', 'Loyers'),
  bq('BQ', 'Banque'),
  em('EM', 'Emprunts'),
  im('IM', 'Immobilisations'),
  od('OD', 'Opérations diverses');

  const JournalCode(this.code, this.label);
  final String code;
  final String label;
}

/// D'où vient une écriture. Une source n'a jamais deux écritures actives.
enum EntryOrigin {
  ouverture('Soldes de départ'),
  interetsCourus('Intérêts courus repris'),
  depense('Dépense'),
  depensePaiement('Paiement de dépense'),
  loyer('Loyer reçu'),
  appelLoyer('Loyer appelé'),
  depot('Dépôt de garantie'),
  emprunt('Emprunt'),
  miseEnService('Mise en service'),
  dotation('Amortissement'),
  sortie("Sortie d'immobilisation"),
  regularisation('Régularisation de fin d’année'),
  extourne('Reprise de régularisation'),
  aNouveau('À-nouveaux'),
  crl('Contribution sur les revenus locatifs'),
  interetsAssocies("Intérêts des comptes d'associés"),
  impot('Impôt sur les sociétés'),
  affectation('Affectation du résultat'),

  /// Sans ligne : occupe le dernier numéro de l'exercice et le verrouille.
  cloture("Clôture de l'exercice"),
  manuelle('Saisie manuelle'),
  contrepassation('Contre-passation');

  const EntryOrigin(this.label);
  final String label;

  /// Produite par la clôture.
  bool get isClosing => switch (this) {
    dotation ||
    regularisation ||
    extourne ||
    aNouveau ||
    crl ||
    interetsAssocies ||
    impot => true,
    _ => false,
  };
}

/// Une ligne d'écriture : un débit ou un crédit, rattaché au bien concerné.
class EntryLine {
  const EntryLine({
    required this.account,
    this.debitCents = 0,
    this.creditCents = 0,
    this.auxId = '',
    this.auxLabel = '',
    this.buildingId,
    this.propertyId,
    this.letter = '',
  });

  /// Ligne au débit si [cents] est positif, au crédit sinon.
  factory EntryLine.signed(
    String account,
    int cents, {
    String auxId = '',
    String auxLabel = '',
    String? buildingId,
    String? propertyId,
    String letter = '',
  }) => EntryLine(
    account: account,
    debitCents: cents > 0 ? cents : 0,
    creditCents: cents < 0 ? -cents : 0,
    auxId: auxId,
    auxLabel: auxLabel,
    buildingId: buildingId,
    propertyId: propertyId,
    letter: letter,
  );

  final String account;
  final int debitCents;
  final int creditCents;

  /// Compte auxiliaire : prêt, associé, fournisseur, locataire.
  final String auxId;
  final String auxLabel;
  final String? buildingId;
  final String? propertyId;

  /// Lettrage : la même marque relie une dette et son paiement.
  final String letter;

  int get balanceCents => debitCents - creditCents;

  EntryLine get reversed => EntryLine(
    account: account,
    debitCents: creditCents,
    creditCents: debitCents,
    auxId: auxId,
    auxLabel: auxLabel,
    buildingId: buildingId,
    propertyId: propertyId,
    letter: letter,
  );

  /// Ce qui compte pour dire que deux écritures sont les mêmes.
  String get signature => [
    account,
    debitCents,
    creditCents,
    auxId,
    buildingId ?? '',
    propertyId ?? '',
  ].join('|');

  Map<String, Object?> toJson() => {
    'account': account,
    'debitCents': debitCents,
    'creditCents': creditCents,
    'auxId': auxId,
    'auxLabel': auxLabel,
    'buildingId': buildingId,
    'propertyId': propertyId,
    'letter': letter,
  };

  factory EntryLine.fromJson(Map<String, Object?> j) => EntryLine(
    account: j['account'] as String? ?? '',
    debitCents: (j['debitCents'] as num?)?.toInt() ?? 0,
    creditCents: (j['creditCents'] as num?)?.toInt() ?? 0,
    auxId: j['auxId'] as String? ?? '',
    auxLabel: j['auxLabel'] as String? ?? '',
    buildingId: j['buildingId'] as String?,
    propertyId: j['propertyId'] as String?,
    letter: j['letter'] as String? ?? '',
  );
}

/// Une écriture en partie double.
///
/// Tant qu'elle est au brouillard ([number] null) elle est recalculée depuis
/// sa source. Validée, elle est figée : ni modification ni suppression, on la
/// corrige par une contre-passation ([reverse]).
class JournalEntry implements Entity {
  JournalEntry({
    required this.id,
    required this.companyId,
    required this.fiscalYear,
    required this.journal,
    this.number,
    required this.date,
    this.piece = '',
    this.label = '',
    required this.lines,
    required this.origin,
    this.originId = '',
    this.reversesId = '',
    this.validatedAt,
    this.note = '',
    this.data,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  @override
  final String id;
  final String companyId;

  /// Exercice, désigné par l'année de sa clôture.
  final int fiscalYear;
  final JournalCode journal;

  /// Numéro continu par entité et par exercice ; null au brouillard.
  final int? number;
  final DateTime date;
  final String piece;
  final String label;
  final List<EntryLine> lines;
  final EntryOrigin origin;
  final String originId;

  /// Écriture annulée par celle-ci.
  final String reversesId;
  final DateTime? validatedAt;
  final String note;

  /// Résultat figé à la clôture (seulement sur l'écriture de clôture).
  final Map<String, Object?>? data;
  final DateTime createdAt;

  bool get isValidated => number != null;
  String get originKey => '${origin.name}:$originId';
  int get debitCents => lines.fold(0, (s, l) => s + l.debitCents);
  int get creditCents => lines.fold(0, (s, l) => s + l.creditCents);
  String get reference => '${journal.code} $fiscalYear-${number ?? '…'}';

  /// Raison pour laquelle l'écriture est refusée, null si elle est correcte.
  String? get problem {
    if (origin == EntryOrigin.cloture) {
      return lines.isEmpty ? null : 'Une clôture ne contient aucune ligne.';
    }
    if (lines.length < 2) return 'Une écriture a au moins deux lignes.';
    for (final l in lines) {
      if (l.debitCents < 0 || l.creditCents < 0) return 'Montant négatif.';
      if ((l.debitCents == 0) == (l.creditCents == 0)) {
        return 'Chaque ligne est soit au débit, soit au crédit.';
      }
      if (l.account.isEmpty) return 'Compte manquant.';
    }
    if (debitCents != creditCents) {
      return 'Écriture déséquilibrée : débit ${Money.format(debitCents)}, '
          'crédit ${Money.format(creditCents)}.';
    }
    return null;
  }

  /// Même contenu comptable (la date en fait partie, pas le libellé).
  bool sameAs(JournalEntry o) {
    List<String> sign(JournalEntry e) =>
        e.lines.map((l) => l.signature).toList()..sort();
    return Dates.isoDate(date) == Dates.isoDate(o.date) &&
        sign(this).join('\n') == sign(o).join('\n');
  }

  /// Identifiant de la place n° [number] : le même sur tous les appareils, si
  /// bien que le serveur refuse la seconde écriture qui prendrait ce numéro.
  static String slotId(String companyId, int fiscalYear, int number) =>
      const Uuid().v5(
        Namespace.url.value,
        'ecriture:$companyId:$fiscalYear:$number',
      );

  JournalEntry validated(int number, DateTime at) => JournalEntry(
    id: slotId(companyId, fiscalYear, number),
    companyId: companyId,
    fiscalYear: fiscalYear,
    journal: journal,
    number: number,
    date: date,
    piece: piece,
    label: label,
    lines: lines,
    origin: origin,
    originId: originId,
    reversesId: reversesId,
    validatedAt: at,
    note: note,
    data: data,
    createdAt: createdAt,
  );

  /// Copie saisie à la main, avec son propre identifiant.
  JournalEntry asManual([String? newId]) {
    final id = newId ?? const Uuid().v4();
    return JournalEntry(
      id: id,
      companyId: companyId,
      fiscalYear: fiscalYear,
      journal: journal,
      date: date,
      piece: piece,
      label: label,
      lines: lines,
      origin: EntryOrigin.manuelle,
      originId: id,
      note: note,
    );
  }

  /// Écriture inverse, datée du [date], qui annule celle-ci.
  JournalEntry reverse(DateTime date, int fiscalYear, String reason) =>
      JournalEntry(
        id: 'contrepassation:$id',
        companyId: companyId,
        fiscalYear: fiscalYear,
        journal: journal,
        date: date,
        piece: piece,
        label: 'Annulation de $reference · $label',
        lines: [for (final l in lines) l.reversed],
        origin: EntryOrigin.contrepassation,
        originId: id,
        reversesId: id,
        note: reason,
      );

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'companyId': companyId,
    'fiscalYear': fiscalYear,
    'journal': journal.name,
    'number': number,
    'date': Dates.isoDate(date),
    'piece': piece,
    'label': label,
    'lines': lines.map((l) => l.toJson()).toList(),
    'origin': origin.name,
    'originId': originId,
    'reversesId': reversesId,
    'validatedAt': validatedAt?.toIso8601String(),
    'note': note,
    // Absent plutôt que nul : l'empreinte des anciennes écritures ne bouge pas.
    if (data != null) 'data': data,
    'createdAt': createdAt.toIso8601String(),
  };

  factory JournalEntry.fromJson(Map<String, Object?> j) {
    final date = Dates.tryParseIso(j['date']) ?? DateTime.now();
    return JournalEntry(
      id: j['id'] as String,
      companyId: j['companyId'] as String? ?? '',
      fiscalYear: (j['fiscalYear'] as num?)?.toInt() ?? date.year,
      journal: JournalCode.values.firstWhere(
        (c) => c.name == j['journal'],
        orElse: () => JournalCode.od,
      ),
      number: (j['number'] as num?)?.toInt(),
      date: date,
      piece: j['piece'] as String? ?? '',
      label: j['label'] as String? ?? '',
      lines: [
        for (final l in (j['lines'] as List?) ?? const [])
          EntryLine.fromJson((l as Map).cast<String, Object?>()),
      ],
      origin: EntryOrigin.values.firstWhere(
        (o) => o.name == j['origin'],
        orElse: () => EntryOrigin.manuelle,
      ),
      originId: j['originId'] as String? ?? '',
      reversesId: j['reversesId'] as String? ?? '',
      validatedAt: Dates.tryParseIso(j['validatedAt']),
      note: j['note'] as String? ?? '',
      data: (j['data'] as Map?)?.cast<String, Object?>(),
      createdAt: Dates.tryParseIso(j['createdAt']),
    );
  }
}

String? _problem(JournalEntry e) => e.problem;

/// Écritures validées : ajoutées une fois pour toutes.
const journalEntryType = EntityType<JournalEntry>(
  store: 'journal_entries',
  sync: SyncType('ecriture', '0r'),
  fromJson: JournalEntry.fromJson,
  label: 'Écritures validées',
  appendOnly: true,
  check: _problem,
);

/// Écritures saisies à la main, encore au brouillard (modifiables).
const manualEntryType = EntityType<JournalEntry>(
  store: 'manual_entries',
  sync: SyncType('brouillard', '0s'),
  fromJson: JournalEntry.fromJson,
  label: 'Écritures manuelles au brouillard',
  check: _problem,
);
