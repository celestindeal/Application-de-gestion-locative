part of 'ledger_build.dart';

/// Contribution sur les revenus locatifs d'un immeuble.
typedef RentTaxLine = ({
  String? buildingId,
  int rentCents,
  int taxCents,
  String note,
});

/// Intérêts d'un compte courant d'associé.
typedef PartnerInterest = ({String id, String name, int cents});

/// Impôt sur les sociétés d'un exercice, avec tout ce qui l'explique.
class SciYear {
  const SciYear({
    required this.year,
    required this.input,
    required this.result,
    this.rentTax = const [],
    this.interests = const [],
    this.excessInterestCents = 0,
    this.adjustments = const [],
    this.dueCents = 0,
    this.blockers = const [],
    this.frozen = false,
  });
  final int year;
  final IsInput input;
  final IsResult result;
  final List<RentTaxLine> rentTax;
  final List<PartnerInterest> interests;

  /// Intérêts d'associés non déductibles.
  final int excessInterestCents;
  final List<TaxAdjustment> adjustments;

  /// Impôt restant à payer à la fin de l'exercice, acomptes déduits.
  final int dueCents;
  final List<LedgerIssue> blockers;

  /// Repris de la clôture : ne change plus.
  final bool frozen;
}

/// Résultat à affecter et bénéfice distribuable au début d'un exercice.
({int resultCents, int retainedCents}) allocatable(
  Iterable<JournalEntry> entries,
  int nextYear,
) {
  var result = 0;
  var retained = 0;
  for (final e in entries) {
    if (e.fiscalYear != nextYear ||
        (e.origin != EntryOrigin.aNouveau &&
            e.origin != EntryOrigin.ouverture)) {
      continue;
    }
    for (final l in e.lines) {
      if (l.account == Accounts.profit || l.account == Accounts.loss) {
        result -= l.balanceCents;
      } else if (l.account == Accounts.retained ||
          l.account == Accounts.retainedLoss) {
        retained -= l.balanceCents;
      }
    }
  }
  return (resultCents: result, retainedCents: retained);
}

extension _Sci on _Builder {
  /// Écritures d'un exercice, sans compter deux fois celles déjà validées.
  Iterable<JournalEntry> _ofYear(int y) => [
    for (final e in s.validated)
      if (e.companyId == s.company.id && e.fiscalYear == y) e,
    for (final e in _all)
      if (e.fiscalYear == y && !_activeByKey.containsKey(e.originKey)) e,
  ];

  // ---- Assemblée -----------------------------------------------------------

  /// Affectation du résultat décidée par l'assemblée annuelle.
  void _allocations() {
    for (final c in _closings) {
      final a = c.allocation;
      if (a == null || _future(a.date)) continue;
      final next = c.year + 1;
      final start = allocatable(_ofYear(next), next);
      final id = 'affectation:${c.year}';
      final route =
          '/comptabilite/${s.company.id}/fiscal?annee=${c.year}'
          '&onglet=associes';
      final available = start.resultCents + start.retainedCents;
      final given = a.dividendCents + a.reserveCents;
      String? problem;
      if (fiscalYearOf(a.date, _endMonth) != next ||
          a.date.isBefore(this.start)) {
        problem = "L'assemblée doit se tenir pendant l'exercice $next.";
      } else if (given > 0 && given > available) {
        problem =
            'Dividendes et réserves : ${Money.format(given)}, pour '
            '${Money.format(available < 0 ? 0 : available)} de bénéfice '
            'distribuable.';
      } else if (a.dividendCents > 0 && book.individualsShare == null) {
        problem = 'Renseignez les associés et leurs parts dans les réglages.';
      }
      if (problem != null) {
        _issue(id, 'Affectation du résultat ${c.year}', problem, route: route);
        continue;
      }
      if (start.resultCents == 0 && given == 0) continue;
      final moves = <String, int>{};
      void move(String account, int cents) =>
          moves[account] = (moves[account] ?? 0) + cents;
      // On vide le résultat et l'ancien report, puis on pose le nouveau.
      move(
        start.resultCents > 0 ? Accounts.profit : Accounts.loss,
        start.resultCents,
      );
      move(
        start.retainedCents > 0 ? Accounts.retained : Accounts.retainedLoss,
        start.retainedCents,
      );
      final rest = available - given;
      move(rest > 0 ? Accounts.retained : Accounts.retainedLoss, -rest);
      move(Accounts.reserves, -a.reserveCents);
      final shares = a.dividendCents == 0
          ? const <int>[]
          : allocate(a.dividendCents, [
              for (final p in book.partners) p.shares,
            ]);
      _add(
        _entry(
          origin: EntryOrigin.affectation,
          originId: '${s.company.id}:${c.year}',
          journal: JournalCode.od,
          date: a.date,
          label: 'Affectation du résultat ${c.year}',
          lines: [
            for (final m in moves.entries) EntryLine.signed(m.key, m.value),
            for (final (n, cents) in shares.indexed)
              EntryLine.signed(
                Accounts.dividends,
                -cents,
                auxId: normalizeText(book.partners[n].name),
                auxLabel: book.partners[n].name,
              ),
          ],
        ),
      );
    }
  }

  // ---- Fin d'exercice ------------------------------------------------------

  void _companyTaxes() {
    final first = fiscalYearOf(start, _endMonth);
    final prepared = {
      for (final c in _closings)
        if (!_closed.contains(c.year)) c.year,
      for (var y = _openYear; y <= (s.forecastUntil ?? 0); y++) y,
    };
    final last = [_openYear, ...prepared].reduce((a, b) => a > b ? a : b);
    var deficits = book.deficits;
    for (var y = first; y <= last; y++) {
      final year = _companyYear(y, deficits, prepared.contains(y));
      sciYears[y] = year;
      deficits = year.result.deficits;
    }
  }

  SciYear _companyYear(int y, List<TaxStock> deficits, bool prepared) {
    final end = _yearEnd(y);
    final closing = _closings.where((c) => c.year == y).firstOrNull;
    final open = !_closed.contains(y);
    final blockers = <LedgerIssue>[];
    void block(String id, String title, String message, [String? route]) =>
        blockers.add(
          LedgerIssue(
            id: 'fiscal:$id',
            title: title,
            message: message,
            route: route ?? '/comptabilite/${s.company.id}/reglages',
          ),
        );
    void closingEntry(
      EntryOrigin origin,
      String label,
      List<EntryLine> lines,
    ) => _add(
      _entry(
        origin: origin,
        originId: '${s.company.id}:$y',
        journal: JournalCode.od,
        date: end,
        label: label,
        lines: lines,
      ),
    );

    // Contribution sur les revenus locatifs.
    final rents = _rentTax(y, block);
    if (open && prepared) {
      closingEntry(
        EntryOrigin.crl,
        'Contribution sur les revenus locatifs $y',
        [
          for (final r in rents) ...[
            EntryLine.signed(
              Accounts.rentTax,
              r.taxCents,
              buildingId: r.buildingId,
            ),
            EntryLine.signed(
              Accounts.otherTaxesDue,
              -r.taxCents,
              buildingId: r.buildingId,
            ),
          ],
        ],
      );
    }

    // Intérêts des comptes courants.
    final rate = closing?.partnerRate ?? 0;
    final maxRate = closing?.partnerMaxRate;
    final interests = rate <= 0
        ? const <PartnerInterest>[]
        : _partnerInterests(y, rate);
    final interest = interests.fold(0, (t, i) => t + i.cents);
    var excess = 0;
    if (interest > 0) {
      if (maxRate == null) {
        block(
          'taux-associes:$y',
          "Taux maximal des comptes d'associés à saisir",
          'Au-delà du taux fiscal de $y, les intérêts ne sont pas déductibles.',
          '/comptabilite/${s.company.id}/fiscal?annee=$y&onglet=associes',
        );
      }
      final allowed = book.capitalPaidUp != true
          ? 0
          : _partnerInterests(
              y,
              maxRate == null || rate < maxRate ? rate : maxRate,
            ).fold(0, (t, i) => t + i.cents);
      excess = interest - allowed;
      if (open && prepared) {
        closingEntry(
          EntryOrigin.interetsAssocies,
          "Intérêts des comptes d'associés $y",
          [
            EntryLine.signed(Accounts.partnerInterest, interest),
            for (final i in interests)
              EntryLine.signed(
                Accounts.partners,
                -i.cents,
                auxId: i.id,
                auxLabel: i.name,
              ),
          ],
        );
      }
    }

    // Impôt.
    var result = 0;
    var turnover = 0;
    for (final e in _ofYear(y)) {
      for (final l in e.lines) {
        if (!Accounts.isResult(l.account) || l.account == Accounts.incomeTax) {
          continue;
        }
        result -= l.balanceCents;
        if (l.account.startsWith('70')) turnover -= l.balanceCents;
      }
    }
    final adjustments = closing?.taxAdjustments ?? const <TaxAdjustment>[];
    int sum(bool Function(int) test) =>
        adjustments.where((a) => test(a.cents)).fold(0, (t, a) => t + a.cents);
    final input = IsInput(
      year: y,
      // Avec des soldes repris, la société existait déjà : année entière.
      start: book.opening.isEmpty ? _yearStart(y) : _dayAfter(_yearEnd(y - 1)),
      end: end,
      resultCents: result,
      addedCents: excess + sum((c) => c > 0),
      removedCents: -sum((c) => c < 0),
      turnoverCents: turnover,
      capitalPaidUp: book.capitalPaidUp,
      individualsShare: book.individualsShare,
      deficits: deficits,
    );
    final data = s.validated
        .where(
          (e) =>
              e.companyId == s.company.id &&
              e.fiscalYear == y &&
              e.origin == EntryOrigin.cloture,
        )
        .firstOrNull
        ?.data?['is'];
    final frozen = data is Map;
    final tax = frozen
        ? IsResult.fromJson(data.cast<String, Object?>())
        : computeIs(input);
    if (tax.baseCents > 0 && reducedRateAllowed(input) == null) {
      block(
        'taux-reduit:$y',
        'Conditions du taux réduit à renseigner',
        'Indiquez les associés et si le capital est entièrement versé. En '
            'attendant, tout est compté au taux normal.',
      );
    }
    if (open && prepared && tax.taxCents > 0) {
      closingEntry(EntryOrigin.impot, 'Impôt sur les sociétés $y', [
        EntryLine.signed(Accounts.incomeTax, tax.taxCents),
        EntryLine.signed(Accounts.incomeTaxDue, -tax.taxCents),
      ]);
    }
    final due = _ofYear(y)
        .expand((e) => e.lines)
        .where((l) => l.account == Accounts.incomeTaxDue)
        .fold<int>(0, (t, l) => t - l.balanceCents);
    return SciYear(
      year: y,
      input: input,
      result: tax,
      rentTax: rents,
      interests: interests,
      excessInterestCents: excess,
      adjustments: adjustments,
      dueCents: due,
      blockers: frozen ? const [] : blockers,
      frozen: frozen,
    );
  }

  List<RentTaxLine> _rentTax(
    int y,
    void Function(String, String, String, [String?]) block,
  ) {
    final buildings = {for (final b in s.buildings) b.id: b};
    return [
      for (final e in _rentReceived.entries)
        if (e.key.$1 == y && e.value > 0)
          () {
            final b = buildings[e.key.$2];
            final exempt = book.rentTaxExemptions[e.key.$2];
            final due = exempt != null
                ? false
                : rentTaxDue(b?.constructionYear, y);
            if (due == null) {
              block(
                'crl:${e.key.$2}',
                "${b?.name ?? 'Immeuble'} : année de construction inconnue",
                'Elle décide de la contribution sur les revenus locatifs, due '
                    'pour les logements anciens. Une exonération se note dans '
                    'les réglages.',
                b == null ? null : '/patrimoine/${b.id}/modifier',
              );
            }
            return (
              buildingId: e.key.$2,
              rentCents: e.value,
              taxCents: due ?? false ? rentTaxOf(e.value, y) : 0,
              note: exempt != null
                  ? 'Exonéré : $exempt'
                  : due == null
                  ? 'Année de construction inconnue'
                  : due
                  ? 'Construit en ${b!.constructionYear}'
                  : 'Logement récent : non due',
            );
          }(),
    ];
  }

  /// Intérêts calculés sur le solde de chaque jour, année de 365 jours.
  List<PartnerInterest> _partnerInterests(int y, int rate) {
    final end = _yearEnd(y);
    final names = <String, String>{};
    final sums = <String, double>{};
    for (final e in _ofYear(y)) {
      if (e.origin == EntryOrigin.interetsAssocies) continue;
      // Jours à partir de l'opération, jusqu'à la fin de l'exercice.
      final days =
          DateTime.utc(end.year, end.month, end.day)
              .difference(DateTime.utc(e.date.year, e.date.month, e.date.day))
              .inDays +
          1;
      for (final l in e.lines) {
        if (l.account != Accounts.partners) continue;
        if (l.auxLabel.isNotEmpty) names[l.auxId] = l.auxLabel;
        sums[l.auxId] =
            (sums[l.auxId] ?? 0) - l.balanceCents * days * rate / 10000 / 365;
      }
    }
    return [
      for (final e in sums.entries)
        if (e.value.round() > 0)
          (id: e.key, name: names[e.key] ?? '', cents: e.value.round()),
    ];
  }
}
