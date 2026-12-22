import '../../../core/format.dart';
import '../../../domain/compta/accounts.dart';
import '../../../domain/compta/fiscal_rules.dart';
import '../../depenses/logic/duplicates.dart';
import '../../depenses/logic/missing_charges.dart';
import '../../depenses/logic/text_match.dart';
import '../../depenses/models/expense.dart';
import '../models/fiscal_closing.dart';
import '../models/journal_entry.dart';
import 'bank_match.dart';
import 'fiscal_build.dart';
import 'ledger_build.dart';
import 'ledger_reports.dart';

/// Écritures d'un exercice : validées, au brouillard et de clôture.
List<JournalEntry> yearEntries(LedgerSources s, LedgerBuild b, int year) => [
  for (final e in s.validated)
    if (e.companyId == s.company.id && e.fiscalYear == year) e,
  for (final e in [...b.drafts, ...b.previews])
    if (e.fiscalYear == year) e,
];

/// Contrôles avant clôture : les points bloquants doivent disparaître, les
/// autres être corrigés ou acceptés avec un motif.
List<LedgerIssue> closingChecks(LedgerSources s, LedgerBuild b, int year) {
  final company = s.company.id;
  final base = '/comptabilite/$company';
  final end = fiscalYearEnd(year, s.company.fiscalYearEndMonth);
  final closing = s.closings
      .where((c) => c.companyId == company && c.year == year)
      .firstOrNull;
  final entries = yearEntries(s, b, year);
  final balances = {for (final x in trialBalance(entries)) x.account: x};
  int balance(String account) => balances[account]?.balanceCents ?? 0;
  final out = <LedgerIssue>[
    for (final i in b.issues)
      if ((i.date == null || !i.date!.isAfter(end)) &&
          !i.id.startsWith('a-cloturer:'))
        i,
  ];
  void add(
    String id,
    String title,
    String message, {
    bool blocking = true,
    String? route,
  }) {
    if (!blocking && s.accepted.contains(id)) return;
    out.add(
      LedgerIssue(
        id: id,
        title: title,
        message: message,
        blocking: blocking,
        kind: blocking ? IssueKind.corriger : IssueKind.confirmer,
        route: route,
      ),
    );
  }

  // ---- Bloquants
  final gap = balances.values.fold(0, (t, x) => t + x.balanceCents);
  if (gap != 0) {
    add(
      'balance',
      'Balance déséquilibrée',
      'Écart de ${Money.format(gap.abs())}.',
      route: '$base?onglet=comptes',
    );
  }
  for (final x in balances.values) {
    if (x.account.startsWith('47') && x.balanceCents != 0) {
      add(
        'attente:${x.account}',
        "Compte d'attente ${x.account} non soldé",
        Money.format(x.balanceCents.abs()),
        route: '$base/compte/${x.account}?annee=$year',
      );
    }
  }
  for (final (gross, contra) in const [
    ('213100', '281310'),
    ('213500', '281350'),
    ('218400', '281840'),
  ]) {
    if (-balance(contra) > balance(gross)) {
      add(
        'amortissements:$gross',
        '${Accounts.label(gross)} : amortissements supérieurs à la valeur',
        '${Money.format(-balance(contra))} amortis pour '
            '${Money.format(balance(gross))}.',
        route: '$base/immobilisations',
      );
    }
  }
  final loanBalances = auxiliaryBalances(entries, Accounts.loan);
  for (final loan in s.loans.where((l) => belongs(l, s))) {
    final booked = -(loanBalances[loan.id]?.cents ?? 0);
    final bank = closing?.loanBalances[loan.id];
    if (bank == null) {
      if (booked == 0) continue;
      add(
        'attestation:${loan.id}',
        '${loan.label} : capital restant dû à confirmer',
        "Recopiez le montant de l'attestation de la banque au "
            '${Dates.day(end)}. En comptabilité : ${Money.format(booked)}.',
      );
    } else if (bank != booked) {
      add(
        'attestation:${loan.id}',
        '${loan.label} : écart de ${Money.format((bank - booked).abs())}',
        'Banque : ${Money.format(bank)} ; comptabilité : '
            '${Money.format(booked)}.',
        route: '/emprunts/${loan.id}',
      );
    }
  }
  final bankUsed = balances.containsKey(Accounts.bank);
  if (bankUsed && closing?.bankCents != balance(Accounts.bank)) {
    add(
      'releve',
      closing?.bankCents == null
          ? 'Solde bancaire à confirmer'
          : 'Solde bancaire différent du relevé',
      'En comptabilité : ${Money.format(balance(Accounts.bank))}'
          '${closing?.bankCents == null ? '' : ' ; relevé : ${Money.format(closing!.bankCents!)}'}.',
    );
  }
  final buildings = {
    for (final x in s.buildings)
      if (x.companyId == company && !x.isProject) x.id: x,
  };
  final lots = {
    for (final p in s.lots)
      if (buildings.containsKey(p.buildingId)) p.id,
  };
  final deposits = s.leases
      .where(
        (l) =>
            lots.contains(l.propertyId) &&
            l.depositReceivedOn != null &&
            !l.depositReceivedOn!.isAfter(end) &&
            (l.endDate == null || !l.endDate!.isBefore(end)),
      )
      .fold(0, (t, l) => t + l.depositCents);
  if (deposits != -balance(Accounts.deposits)) {
    add(
      'depots',
      'Dépôts de garantie : écart de '
          '${Money.format((deposits + balance(Accounts.deposits)).abs())}',
      'Baux en cours : ${Money.format(deposits)} ; comptabilité : '
          '${Money.format(-balance(Accounts.deposits))}. Notez les dépôts '
          'rendus, ou la date de réception sur le bail.',
      route: '/location',
    );
  }
  final waiting = [
    for (final r in FiscalRules.awaiting(end))
      if (FiscalRules.concerns(r.code, sci: s.book.isSci)) r,
  ];
  if (waiting.isNotEmpty) {
    add(
      'regles-attente',
      'Règles fiscales $year pas encore confirmées',
      'Texte en attente de publication : ${waiting.first.source}. La clôture '
          'est impossible tant que ces règles ne sont pas confirmées.',
    );
  }
  if (closing?.rulesCheckedOn == null) {
    add(
      'regles',
      'Règles fiscales à relire',
      'Cochez leur vérification avant de clôturer.',
    );
  }
  final tax = b.sciYears[year];
  if (tax != null) out.addAll(tax.blockers);
  // Le résultat de l'an passé attend encore la décision des associés.
  if (s.book.isSci &&
      [
        Accounts.profit,
        Accounts.loss,
      ].any((account) => balance(account) != 0)) {
    add(
      'affectation:${year - 1}',
      'Résultat ${year - 1} à affecter',
      "Notez la décision de l'assemblée annuelle : réserves, dividendes ou "
          'report à nouveau.',
      route: '$base/fiscal?annee=${year - 1}&onglet=associes',
    );
  }

  // ---- Avertissements
  final lines = [
    for (final l in s.bankLines)
      if (l.companyId == company) l,
  ];
  if (lines.isNotEmpty) {
    final review = reviewBank(lines, bankCandidates(s));
    final open =
        [
              for (final l in [
                ...review.todo,
                ...review.proposals.keys,
                ...review.broken,
              ])
                l.date,
              for (final c in review.missing) c.date,
            ]
            .where((d) => fiscalYearOf(d, s.company.fiscalYearEndMonth) == year)
            .length;
    if (open > 0) {
      add(
        'releve-lignes:$company:$year:$open',
        '$open ligne(s) de relevé à rapprocher',
        'Une dépense ou un loyer manque peut-être, ou est saisi en trop.',
        blocking: false,
        route: '$base/releve',
      );
    }
  }
  out.addAll(fiscalChecks(s, b, year));
  if (balance(Accounts.construction) != 0) {
    add(
      'chantier:$company:$year:${balance(Accounts.construction)}',
      '${Money.format(balance(Accounts.construction))} encore en chantier',
      'À mettre en service si le logement est prêt à être loué.',
      blocking: false,
      route: '$base/immobilisations',
    );
  }
  final expenses = [
    for (final e in s.expenses)
      if (e.companyId == company && !e.isCancelled) e,
  ];
  for (final m in findMissingCharges(
    year: year,
    today: end,
    expenses: expenses,
    buildings: [
      for (final x in buildings.values)
        (
          id: x.id,
          name: x.name,
          companyId: x.companyId,
          ownedSince: x.purchaseDate,
        ),
    ],
  )) {
    if (m.companyId != company) continue;
    add(
      m.id,
      'Il manque peut-être · ${m.building?.name ?? s.company.name}',
      m.message,
      blocking: false,
      route: '/depenses?onglet=verifier',
    );
  }
  final first = fiscalYearEnd(year - 1, s.company.fiscalYearEndMonth);
  final ofYear = [
    for (final e in expenses)
      if (e.effectiveDate.isAfter(first) && !e.effectiveDate.isAfter(end)) e,
  ];
  for (final (a, b) in duplicatePairs(ofYear)) {
    add(
      duplicateKey(a.id, b.id),
      'Doublon possible · ${a.title}',
      '${Money.format(a.totalCents)}, le ${Dates.day(a.effectiveDate)} et le '
          '${Dates.day(b.effectiveDate)}.',
      blocking: false,
      route: '/depenses?onglet=verifier',
    );
  }
  final noReceipt = ofYear.where((e) => !e.hasReceipt).toList();
  if (noReceipt.isNotEmpty) {
    add(
      'justificatifs:$company:$year:${noReceipt.length}',
      '${noReceipt.length} dépense(s) sans justificatif',
      '${Money.format(noReceipt.fold(0, (t, e) => t + e.totalCents))} au total. '
          "En cas de contrôle, elles risquent d'être refusées.",
      blocking: false,
      route: '/depenses',
    );
  }
  bool personal(Expense e) {
    final t = normalizeText('${e.supplier} ${e.label}');
    return const [
      'carburant',
      'essence',
      'gasoil',
      'station service',
      'outillage',
      'restaurant',
    ].any(t.contains);
  }

  for (final e in ofYear.where(personal)) {
    add(
      'perso:${e.id}',
      'Dépense personnelle ? · ${e.title}',
      '${Money.format(e.totalCents)}, le ${Dates.day(e.effectiveDate)}.',
      blocking: false,
      route: '/depenses/${e.id}',
    );
  }
  final before = {
    for (final x in trialBalance([
      for (final e in s.validated)
        if (e.companyId == company && e.fiscalYear == year - 1) e,
    ]))
      x.account: x.balanceCents,
  };
  for (final e in before.entries) {
    if (!Accounts.isResult(e.key) || e.value == 0) continue;
    final now = balance(e.key);
    final change = (now - e.value) / e.value.abs();
    if (change.abs() <= 0.3) continue;
    add(
      'variation:$company:$year:${e.key}:$now',
      '${Accounts.label(e.key)} : ${change > 0 ? '+' : ''}'
          '${(change * (e.key.startsWith('7') ? -100 : 100)).round()} %',
      '${Money.format(e.value.abs())} en ${year - 1}, '
          '${Money.format(now.abs())} en $year.',
      blocking: false,
      route: '$base/compte/${e.key}?annee=$year',
    );
  }
  return out;
}

/// Étapes déjà possibles : l'exercice est terminé et le précédent est clos.
String? closingUnavailable(LedgerSources s, LedgerBuild b, int year) {
  final end = fiscalYearEnd(year, s.company.fiscalYearEndMonth);
  if (b.closedYears.contains(year)) return 'Cet exercice est clos.';
  if (year > fiscalYearOf(s.book.startDate, s.company.fiscalYearEndMonth) &&
      !b.closedYears.contains(year - 1)) {
    return "Clôturez d'abord l'exercice ${year - 1}.";
  }
  if (!s.today.isAfter(end)) {
    return 'La clôture sera possible à partir du '
        '${Dates.day(DateTime(end.year, end.month, end.day + 1))}. Vous pouvez '
        'déjà la préparer.';
  }
  return null;
}

/// Compte de bilan touché et effet d'une régularisation, en clair.
String adjustmentEffect(AdjustmentKind k) => switch (k) {
  AdjustmentKind.factureARecevoir => "ajoutée aux charges de l'année",
  AdjustmentKind.chargeAvance => "retirée des charges de l'année",
  AdjustmentKind.loyerDu => "ajouté aux loyers de l'année",
  AdjustmentKind.loyerAvance => "retiré des loyers de l'année",
  AdjustmentKind.interetsCourus => "ajoutés aux charges de l'année",
};
