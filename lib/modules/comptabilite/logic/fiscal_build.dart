import '../../../core/format.dart';
import '../../../domain/compta/accounts.dart';
import '../../../domain/compta/fiscal_rules.dart';
import '../../../domain/compta/lmnp_tax.dart';

import '../models/journal_entry.dart';
import 'closing_checks.dart' show yearEntries;
import 'ledger_build.dart';

/// Ligne comptable retenue comme frais général, à montrer à l'utilisateur.
typedef GeneralCharge = ({String label, String account, int cents});

/// Résultat fiscal LMNP d'un exercice, avec tout ce qui l'explique.
class FiscalYear {
  const FiscalYear({
    required this.year,
    required this.input,
    required this.result,
    this.general = const [],
    this.blockers = const [],
    this.householdIncomeCents = 0,
    this.frozen = false,
  });
  final int year;
  final LmnpInput input;
  final LmnpResult result;
  final List<GeneralCharge> general;

  /// Raisons pour lesquelles le résultat n'est pas fiable (cas non couverts).
  final List<LedgerIssue> blockers;

  /// Recettes de location meublée du foyer sur l'année.
  final int householdIncomeCents;

  /// Repris de la clôture : ne change plus.
  final bool frozen;

  /// Le choix sur les frais généraux change le résultat.
  bool get generalMatters =>
      input.generalCents != 0 &&
      computeLmnp(input.copyWith(generalInLimit: true)).toJson().toString() !=
          computeLmnp(input.copyWith(generalInLimit: false))
              .toJson()
              .toString();
}

/// Frais liés à l'activité et non à un bien (BOI-BIC-AMT-20-40-10-20, § 70) :
/// sans bien rattaché, hors coût des emprunts.
bool isGeneralCharge(EntryLine l) =>
    l.buildingId == null &&
    l.account.startsWith('6') &&
    !l.account.startsWith('66') &&
    !l.account.startsWith('68') &&
    l.account != Accounts.assetsSoldValue &&
    l.account != Accounts.insuranceLoan;

/// Résultats fiscaux de l'entité, de la reprise jusqu'à [until]. Chaque année
/// part des reports de la précédente.
List<FiscalYear> fiscalYears(LedgerSources s, LedgerBuild b, int until) {
  if (s.book.isSci) return const [];
  final out = <FiscalYear>[];
  var deferred = s.book.deferred;
  var deficits = s.book.deficits;
  final endMonth = s.company.fiscalYearEndMonth;
  for (var y = fiscalYearOf(s.book.startDate, endMonth); y <= until; y++) {
    final f = _year(s, b, y, deferred, deficits);
    out.add(f);
    deferred = f.result.deferred;
    deficits = f.result.deficits;
  }
  return out;
}

FiscalYear _year(
  LedgerSources s,
  LedgerBuild b,
  int year,
  List<TaxStock> deferred,
  List<TaxStock> deficits,
) {
  final company = s.company.id;
  final base = '/comptabilite/$company';
  final end = fiscalYearEnd(year, s.company.fiscalYearEndMonth);
  final entries = yearEntries(s, b, year);
  final closing = s.closings
      .where((c) => c.companyId == company && c.year == year)
      .firstOrNull;
  final blockers = <LedgerIssue>[];
  void block(String id, String title, String message, {String? route}) =>
      blockers.add(
        LedgerIssue(
          id: 'fiscal:$id',
          title: title,
          message: message,
          route: route,
        ),
      );

  final assets = {for (final a in s.assets) a.id: a};
  final byEntry = {for (final e in s.validated) e.id: e};
  var income = 0;
  var charges = 0;
  var generalTotal = 0;
  final general = <GeneralCharge>[];
  final surplus = <String?, int>{};
  final booked = <String, int>{};
  final places = <String, String?>{};
  var disposal = false;
  for (final e in entries) {
    for (final l in e.lines) {
      if (!Accounts.isResult(l.account)) continue;
      if (l.account == Accounts.assetsSoldPrice ||
          l.account == Accounts.assetsSoldValue) {
        disposal = true;
        continue;
      }
      if (l.account.startsWith('68')) {
        final source = e.origin == EntryOrigin.contrepassation
            ? byEntry[e.reversesId]
            : e;
        final id = source?.originId.split(':').first ?? '';
        if (source?.origin != EntryOrigin.dotation || !assets.containsKey(id)) {
          block(
            'dotation:${e.id}',
            'Amortissement sans immobilisation',
            '${e.label} : ${Money.format(l.balanceCents)}. Rattachez-le à une '
                "immobilisation pour que l'impôt puisse le suivre.",
            route: '$base/immobilisations',
          );
          continue;
        }
        booked[id] = (booked[id] ?? 0) + l.balanceCents;
        places[id] = l.buildingId;
        continue;
      }
      if (l.account.startsWith('7')) {
        income -= l.balanceCents;
      } else {
        charges += l.balanceCents;
      }
      if (isGeneralCharge(l)) {
        generalTotal += l.balanceCents;
        general.add((
          label: e.label,
          account: l.account,
          cents: l.balanceCents,
        ));
      } else {
        surplus[l.buildingId] = (surplus[l.buildingId] ?? 0) - l.balanceCents;
      }
    }
  }
  if (disposal) {
    block(
      'cession:$year',
      "Sortie d'immobilisation : traitement fiscal à faire valider",
      'La plus-value ou la perte sur un bien vendu ou jeté suit des règles '
          "que l'application ne connaît pas. Elle est laissée hors du calcul : "
          "faites valider son traitement par un comptable.",
      route: '$base/immobilisations',
    );
  }

  final household = _household(s, year, end);
  final threshold = FiscalRules.at(FiscalRules.professionalIncome, end).value;
  final receipts = income + household.incomeCents;
  if (receipts > threshold) {
    final other = closing?.otherIncomeCents;
    if (other == null) {
      block(
        'lmp:$year',
        'Statut professionnel (LMP) à vérifier',
        'Les locations meublées du foyer dépassent ${Money.format(threshold)} '
            '(${Money.format(receipts)}). Saisissez les autres revenus '
            "d'activité du foyer (salaires, retraites…).",
        route: '$base/fiscal?annee=$year',
      );
    } else if (receipts > other) {
      block(
        'lmp:$year',
        'Vous passez loueur professionnel (LMP)',
        'Les recettes meublées (${Money.format(receipts)}) dépassent '
            '${Money.format(threshold)} et les autres revenus du foyer '
            '(${Money.format(other)}). Ce régime a d\'autres règles : voyez un '
            'comptable. Le calcul ci-dessous ne vaut plus.',
        route: '$base/fiscal?annee=$year',
      );
    }
  }

  final premisesBase = s.assets
      .where(
        (a) =>
            a.companyId == company &&
            a.partOfPremises &&
            !a.isLand &&
            a.inServiceOn != null &&
            !a.inServiceOn!.isAfter(end) &&
            (a.disposedOn == null || a.disposedOn!.isAfter(end)),
      )
      .fold<int>(0, (t, a) => t + a.valueCents);
  final list = <AssetCharge>[
    for (final e in booked.entries)
      (
        assetId: e.key,
        buildingId: places[e.key],
        cents: e.value,
        premises: assets[e.key]!.partOfPremises,
      ),
  ];
  final mine = premisesAllowance(
    list.where((a) => a.premises).fold(0, (t, a) => t + a.cents),
    premisesBase,
    year,
  );
  final input = LmnpInput(
    year: year,
    incomeCents: income,
    chargesCents: charges,
    generalCents: generalTotal,
    generalInLimit: closing?.generalInLimit ?? true,
    assets: list,
    premisesBaseCents: premisesBase,
    householdShareCents: household.allowances.isEmpty
        ? null
        : shareHouseholdCap([mine, ...household.allowances], year).first,
    surplus: surplus,
    deferred: deferred,
    deficits: deficits,
    deficitsFirst: closing?.deficitsFirst ?? false,
  );
  final frozen = s.validated
      .where(
        (e) =>
            e.companyId == company &&
            e.fiscalYear == year &&
            e.origin == EntryOrigin.cloture,
      )
      .firstOrNull
      ?.data?['lmnp'];
  return FiscalYear(
    year: year,
    input: input,
    result: frozen is Map
        ? LmnpResult.fromJson(frozen.cast<String, Object?>())
        : computeLmnp(input),
    general: general,
    blockers: frozen is Map ? const [] : blockers,
    householdIncomeCents: receipts,
    frozen: frozen is Map,
  );
}

/// Les autres entités LMNP du même foyer : loyers encaissés dans l'année et
/// amortissement admissible des locaux.
({int incomeCents, List<int> allowances}) _household(
  LedgerSources s,
  int year,
  DateTime end,
) {
  final name = s.book.household.trim().toLowerCase();
  if (name.isEmpty) return (incomeCents: 0, allowances: const []);
  var income = 0;
  final allowances = <int>[];
  for (final o in s.books) {
    if (o.id == s.book.id ||
        o.isSci ||
        o.household.trim().toLowerCase() != name) {
      continue;
    }
    final buildings = {
      for (final x in s.buildings)
        if (x.companyId == o.id && !x.isProject) x.id,
    };
    final lots = {
      for (final p in s.lots)
        if (buildings.contains(p.buildingId)) p.id,
    };
    final leases = {
      for (final l in s.leases)
        if (lots.contains(l.propertyId)) l.id,
    };
    income += s.payments
        .where(
          (p) => leases.contains(p.leaseId) && p.paymentDate.year == end.year,
        )
        .fold<int>(0, (t, p) => t + p.paidCents);
    var charge = 0;
    var value = 0;
    for (final a in s.assets) {
      if (a.companyId != o.id || !a.partOfPremises || a.isLand) continue;
      if (a.inServiceOn == null || a.inServiceOn!.isAfter(end)) continue;
      if (a.disposedOn != null && !a.disposedOn!.isAfter(end)) continue;
      value += a.valueCents;
      charge += a
          .plan(o.startDate)
          .between(DateTime(year), DateTime(year, 12, 31));
    }
    allowances.add(premisesAllowance(charge, value, year));
  }
  return (incomeCents: income, allowances: allowances);
}

/// Contrôles fiscaux avant clôture.
List<LedgerIssue> fiscalChecks(LedgerSources s, LedgerBuild b, int year) {
  final f = fiscalYears(s, b, year).lastOrNull;
  if (f == null) return const [];
  final base = '/comptabilite/${s.company.id}';
  final closing = s.closings
      .where((c) => c.companyId == s.company.id && c.year == year)
      .firstOrNull;
  final departure = 'fiscal:depart:${s.company.id}';
  return [
    ...f.blockers,
    if (closing?.generalInLimit == null && f.generalMatters)
      LedgerIssue(
        id: 'fiscal:frais:$year',
        title: 'Frais généraux : choix à faire',
        message:
            '${Money.format(f.input.generalCents)} de frais liés à votre '
            "activité et non à un bien : dites s'ils réduisent la limite "
            "d'amortissement (point V1). Les deux résultats sont affichés.",
        route: '$base/fiscal?annee=$year',
      ),
    if (s.book.opening.isNotEmpty &&
        s.book.deferred.isEmpty &&
        s.book.deficits.isEmpty &&
        !s.accepted.contains(departure))
      LedgerIssue(
        id: departure,
        title: 'Aucun report fiscal au départ',
        message:
            "Si l'ancienne liasse montre des amortissements différés ou des "
            'déficits, saisissez-les dans les réglages : ils réduisent vos '
            'impôts à venir.',
        kind: IssueKind.confirmer,
        blocking: false,
        route: '$base/reglages',
      ),
  ];
}
