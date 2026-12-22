import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../models/expense.dart';
import '../models/expense_category.dart';

/// Immeuble dont on attend les charges.
typedef ExpectedBuilding = ({
  String id,
  String name,
  String companyId,
  DateTime? ownedSince,
});

/// Une charge attendue et introuvable. Jamais corrigée d'office : à saisir,
/// ou à justifier.
class MissingCharge {
  MissingCharge({
    required this.companyId,
    required this.category,
    required this.year,
    this.building,
    this.months = const [],
    required this.message,
  });
  final String companyId;
  final ExpenseCategory category;
  final int year;
  final ExpectedBuilding? building;

  /// Mois manquants (vide : charge annuelle).
  final List<int> months;
  final String message;

  /// Stable tant que l'alerte dit la même chose : un nouveau mois manquant
  /// refait surface même si les précédents ont été justifiés.
  String get id => const Uuid().v5(
    Namespace.url.value,
    'manque:$companyId:${category.name}:${building?.id}:$year:'
    '${months.isEmpty ? message : months.join(',')}',
  );
}

const _syndic = {ExpenseCategory.syndicCourant, ExpenseCategory.syndicAlur};

/// Charges qui manquent peut-être en [year], vues du jour [today].
///
/// - assurances payées au mois (au moins trois mois vus cette année ou la
///   précédente) : chaque mois sans paiement ; sinon une fois par an ;
/// - taxe foncière par immeuble, CFE par entité, après leur échéance ;
/// - syndic : autant d'appels que l'année précédente (quatre par défaut).
///
/// Les intérêts d'emprunt sont contrôlés avec les échéanciers, pas ici.
List<MissingCharge> findMissingCharges({
  required int year,
  required DateTime today,
  required Iterable<Expense> expenses,
  required List<ExpectedBuilding> buildings,
}) {
  final end = today.year > year ? DateTime(year, 12, 31) : today;
  if (end.year < year) return const [];
  final out = <MissingCharge>[];
  final active = expenses.where((e) => !e.isCancelled).toList();

  final companies = buildings.map((b) => b.companyId).toSet();
  for (final company in companies) {
    final owned = buildings
        .where(
          (b) =>
              b.companyId == company && !(b.ownedSince?.isAfter(end) ?? false),
        )
        .toList();
    if (owned.isEmpty) continue;
    final mine = active.where((e) => e.companyId == company).toList();

    List<({DateTime date, ExpenseLine line})> entries(
      Set<ExpenseCategory> categories,
    ) => [
      for (final e in mine)
        for (final l in e.lines)
          if (categories.contains(l.category)) (date: e.effectiveDate, line: l),
    ];

    for (final c in [
      ExpenseCategory.assuranceEmprunteur,
      ExpenseCategory.assurancePno,
    ]) {
      final all = entries({c});
      // Par immeuble seulement si toutes les lignes en ont un.
      final split =
          all.isNotEmpty && all.every((x) => x.line.buildingId != null);
      final groups = <(ExpectedBuilding?, List<DateTime>)>[
        if (split && owned.length > 1)
          for (final b in owned)
            (
              b,
              [
                for (final x in all)
                  if (x.line.buildingId == b.id) x.date,
              ],
            )
        else
          (null, [for (final x in all) x.date]),
      ];
      for (final (b, dates) in groups) {
        final m = _insurance(c, company, b, owned, dates, year, end);
        if (m != null) out.add(m);
      }
    }

    // Taxe foncière : échéance mi-octobre.
    if (end.isAfter(DateTime(year, 10, 31))) {
      final tax = entries({ExpenseCategory.taxeFonciere})
          .where((x) => x.date.year == year)
          .toList();
      // Payée mais pas encore répartie : déjà dans « À compléter ».
      final shared = tax.any((x) => x.line.buildingId == null);
      for (final b in owned) {
        // Due par le propriétaire au 1er janvier.
        final owner = b.ownedSince;
        if (owner != null && owner.isAfter(DateTime(year))) continue;
        if (shared || tax.any((x) => x.line.buildingId == b.id)) continue;
        out.add(
          MissingCharge(
            companyId: company,
            category: ExpenseCategory.taxeFonciere,
            year: year,
            building: b,
            message: 'Aucune taxe foncière en $year',
          ),
        );
      }
    }

    // CFE : échéance au 15 décembre.
    if (end.isAfter(DateTime(year, 12, 15)) &&
        !entries({ExpenseCategory.cfe}).any((x) => x.date.year == year)) {
      out.add(
        MissingCharge(
          companyId: company,
          category: ExpenseCategory.cfe,
          year: year,
          message: 'Aucune CFE en $year',
        ),
      );
    }

    // Syndic : seulement là où l'on a déjà vu des appels de fonds.
    final calls = entries(_syndic);
    for (final id in calls.map((x) => x.line.buildingId).toSet()) {
      final b = owned.where((b) => b.id == id).firstOrNull;
      if (id != null && b == null) continue;
      int count(int y) => calls
          .where((x) => x.line.buildingId == id && x.date.year == y)
          .map((x) => Dates.isoDate(x.date))
          .toSet()
          .length;
      final expected = count(year - 1) > 0 ? count(year - 1) : 4;
      final due = expected * end.month ~/ 12;
      if (count(year) >= due) continue;
      out.add(
        MissingCharge(
          companyId: company,
          category: ExpenseCategory.syndicCourant,
          year: year,
          building: b,
          message: '${count(year)} appel(s) de syndic sur $due attendus',
        ),
      );
    }
  }
  return out;
}

MissingCharge? _insurance(
  ExpenseCategory category,
  String company,
  ExpectedBuilding? building,
  List<ExpectedBuilding> owned,
  List<DateTime> dates,
  int year,
  DateTime end,
) {
  Set<int> months(int y) => {
    for (final d in dates)
      if (d.year == y) d.month,
  };
  final seen = months(year);
  if (seen.length < 3 && months(year - 1).length < 3) {
    // Payée à l'année.
    final yearAgo = DateTime(end.year - 1, end.month, end.day);
    // L'assurance emprunteur peut être comprise dans le prêt : on n'en
    // attend pas une qu'on n'a jamais vue.
    if (dates.isEmpty && category == ExpenseCategory.assuranceEmprunteur) {
      return null;
    }
    if (dates.any((d) => d.isAfter(yearAgo) && !d.isAfter(end))) return null;
    return MissingCharge(
      companyId: company,
      category: category,
      year: year,
      building: building,
      message: 'Aucun paiement depuis un an',
    );
  }
  // Mois en cours attendu une fois passé le jour habituel du paiement.
  final days = [for (final d in dates) d.day]..sort();
  final usual = days[days.length ~/ 2];
  final last = end.day >= usual ? end.month : end.month - 1;
  final since = (building == null ? owned : [building])
      .map((b) => b.ownedSince)
      .fold<DateTime?>(
        DateTime(9999),
        (m, d) => m == null || d == null ? null : (d.isBefore(m) ? d : m),
      );
  final first = since != null && since.year == year ? since.month : 1;
  final missing = [
    for (var m = first; m <= last; m++)
      if (!seen.contains(m)) m,
  ];
  if (missing.isEmpty) return null;
  return MissingCharge(
    companyId: company,
    category: category,
    year: year,
    building: building,
    months: missing,
    message:
        'Rien en ${missing.map((m) => Dates.monthYear(year, m).split(' ').first).join(', ')}',
  );
}
