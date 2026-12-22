part of 'ledger_build.dart';

/// Une régularisation proposée à la clôture.
class ClosingItem {
  const ClosingItem({
    required this.year,
    required this.key,
    required this.kind,
    required this.title,
    required this.detail,
    required this.amountCents,
    this.excludedReason,
    this.isManual = false,
  });
  final int year;
  final String key;
  final AdjustmentKind kind;
  final String title;

  /// D'où vient le montant.
  final String detail;
  final int amountCents;

  /// Écartée par l'utilisateur, avec son motif.
  final String? excludedReason;
  final bool isManual;
}

/// Ligne de dépense à immobiliser.
typedef CapitalLine = ({
  Expense expense,
  int index,
  ExpenseLine line,
  String account,
  int leftCents,
});

/// Exercices clos d'une entité.
Set<int> closedYears(Iterable<JournalEntry> validated, String companyId) => {
  for (final e in validated)
    if (e.companyId == companyId && e.origin == EntryOrigin.cloture)
      e.fiscalYear,
};

/// Dernier jour d'un exercice.
DateTime fiscalYearEnd(int year, int endMonth) =>
    DateTime(year, endMonth + 1, 0);

extension _Closing on _Builder {
  int get _endMonth => s.company.fiscalYearEndMonth;
  DateTime _yearEnd(int y) => fiscalYearEnd(y, _endMonth);
  DateTime _dayAfter(DateTime d) => DateTime(d.year, d.month, d.day + 1);
  DateTime _yearStart(int y) {
    final d = _dayAfter(_yearEnd(y - 1));
    return d.isBefore(start) ? start : d;
  }

  /// Premier exercice pas encore clos.
  int get _openYear {
    var y = fiscalYearOf(start, _endMonth);
    while (_closed.contains(y)) {
      y++;
    }
    return y;
  }

  // ---- Immobilisations -----------------------------------------------------

  void _assets() {
    final assets = s.assets.where((a) => a.companyId == s.company.id).toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    final used = <(String, int), int>{};
    for (final a in assets) {
      for (final x in a.sources) {
        final k = (x.expenseId, x.line);
        used[k] = (used[k] ?? 0) + x.amountCents;
      }
    }
    final lines = <(String, int), ({ExpenseLine line, String account})>{};
    final left = <String, int>{};
    for (final e in s.expenses) {
      if (e.companyId != s.company.id ||
          e.openingLineId.isNotEmpty ||
          e.effectiveDate.isBefore(start) ||
          (e.state != ExpenseState.validee && !e.isLocked)) {
        continue;
      }
      for (final (i, l) in e.lines.indexed) {
        final account = _capitalAccount(l);
        if (account == null) continue;
        lines[(e.id, i)] = (line: l, account: account);
        final rest = l.amountCents - (used[(e.id, i)] ?? 0);
        if (rest == 0) continue;
        capital.add((
          expense: e,
          index: i,
          line: l,
          account: account,
          leftCents: rest,
        ));
        final place = l.buildingId ?? '';
        left[place] = (left[place] ?? 0) + rest;
      }
    }
    final names = {for (final b in s.buildings) b.id: b.name};
    for (final e in left.entries) {
      _issue(
        'amortir:${e.key}:${e.value}',
        '${Money.format(e.value)} à mettre en service · '
            '${names[e.key] ?? 'sans bien'}',
        "Achats et travaux immobilisés : ils s'amortissent dès que le logement "
            'est prêt à être loué. Confirmez si le chantier continue.',
        kind: IssueKind.confirmer,
        route: '/comptabilite/${s.company.id}/immobilisations',
        blocking: false,
      );
    }
    _resumedAssets(assets);
    for (final a in assets) {
      try {
        _asset(a, lines, used);
      } on _Blocked catch (b) {
        _issue(
          'immobilisation:${a.id}',
          a.label,
          b.message,
          route: '/comptabilite/${s.company.id}/immobilisations/${a.id}',
        );
      }
    }
  }

  /// Compte où une ligne attend d'être immobilisée, null si c'est une charge.
  String? _capitalAccount(ExpenseLine l) {
    final c = l.category;
    if (c == null) return null;
    if (c.nature == ExpenseNature.immobilisation) return c.account;
    return c.acquisition &&
            book.acquisitionFees == AcquisitionFees.immobilisation
        ? Accounts.construction
        : null;
  }

  /// Le détail des biens repris doit redonner les soldes de départ.
  void _resumedAssets(List<FixedAsset> assets) {
    if (!book.openingDone || book.openingGap != 0) return;
    final route = '/comptabilite/${s.company.id}/immobilisations';
    final depreciation = <String, int>{};
    for (final l in book.opening) {
      if (l.account.startsWith('28')) {
        depreciation[l.account] =
            (depreciation[l.account] ?? 0) + l.creditCents - l.debitCents;
      }
      if (!l.account.startsWith('21')) continue;
      final taken = assets
          .where((a) => a.openingLineId == l.id)
          .fold(0, (t, a) => t + a.valueCents);
      if (taken == l.debitCents) continue;
      _issue(
        'immo-reprise:${l.id}',
        '${l.label.isEmpty ? Accounts.label(l.account) : l.label} : plan à '
            'reprendre',
        '${Money.format(l.debitCents)} dans les soldes de départ, '
            '${Money.format(taken)} dans les immobilisations. Indiquez la '
            "durée et la mise en service d'origine.",
        route: route,
      );
    }
    final prior = <String, int>{};
    for (final a in assets.where((a) => a.isResumed)) {
      final c = a.contraAccount;
      if (c != null) prior[c] = (prior[c] ?? 0) + a.priorCents;
    }
    for (final c in {...depreciation.keys, ...prior.keys}) {
      final gap = (depreciation[c] ?? 0) - (prior[c] ?? 0);
      if (gap == 0) continue;
      _issue(
        'immo-cumul:$c',
        '${Accounts.label(c)} : écart de ${Money.format(gap.abs())}',
        'Soldes de départ : ${Money.format(depreciation[c] ?? 0)} ; cumul des '
            'biens repris : ${Money.format(prior[c] ?? 0)}.',
        route: route,
      );
    }
  }

  void _asset(
    FixedAsset a,
    Map<(String, int), ({ExpenseLine line, String account})> lines,
    Map<(String, int), int> used,
  ) {
    final active = _activeByKey;
    if (a.valueCents <= 0) throw const _Blocked('Valeur manquante.');
    if (a.priorCents > a.valueCents) {
      throw const _Blocked('Amortissements repris supérieurs à la valeur.');
    }
    final since = a.inServiceOn;
    final moves = <(String, String?, String?), int>{};
    void move(String account, String? b, String? p, int cents) =>
        moves[(account, b, p)] = (moves[(account, b, p)] ?? 0) + cents;

    if (a.isResumed) {
      final l = book.opening.where((l) => l.id == a.openingLineId).firstOrNull;
      if (l == null) {
        throw const _Blocked("Le solde de départ d'origine n'existe plus.");
      }
      if (l.account != a.account) {
        move(l.account, l.buildingId, null, -a.valueCents);
        move(a.account, a.buildingId, a.propertyId, a.valueCents);
      }
    } else {
      if (since != null && since.isBefore(start)) {
        throw const _Blocked(
          'Mis en service avant la reprise : ajoutez-le aux soldes de départ.',
        );
      }
      if (a.sources.isEmpty) {
        throw const _Blocked("Aucune dépense n'explique cette valeur.");
      }
      var total = 0;
      for (final x in a.sources) {
        final k = (x.expenseId, x.line);
        final l = lines[k];
        if (l == null) {
          throw const _Blocked(
            "Une dépense d'origine a été annulée, modifiée ou n'est pas "
            'validée.',
          );
        }
        if (used[k]!.abs() > l.line.amountCents.abs()) {
          throw const _Blocked(
            'Une dépense est immobilisée pour plus que son montant.',
          );
        }
        total += x.amountCents;
        move(l.account, l.line.buildingId, l.line.propertyId, -x.amountCents);
      }
      if (total != a.valueCents) {
        throw _Blocked(
          'Valeur de ${Money.format(a.valueCents)}, mais dépenses de '
          '${Money.format(total)}.',
        );
      }
      move(a.account, a.buildingId, a.propertyId, a.valueCents);
    }
    if (since == null) return;
    if (_future(since)) return;
    if (!a.isLand && a.years <= 0 && a.annualCents == null) {
      throw const _Blocked("Durée d'amortissement manquante.");
    }
    // Une mise en service oubliée se rattrape sur l'exercice ouvert.
    var day = since.isBefore(start) ? start : since;
    final done = active['${EntryOrigin.miseEnService.name}:${a.id}'];
    final open = _yearStart(_openYear);
    if (done != null) {
      day = done.date;
    } else if (day.isBefore(open)) {
      day = open;
    }
    _add(
      _entry(
        origin: EntryOrigin.miseEnService,
        originId: a.id,
        journal: JournalCode.im,
        date: day,
        label: 'Mise en service · ${a.label}',
        lines: [
          for (final m in moves.entries)
            EntryLine.signed(
              m.key.$1,
              m.value,
              buildingId: m.key.$2,
              propertyId: m.key.$3,
            ),
        ],
      ),
    );
    _depreciate(a, active);
  }

  void _depreciate(FixedAsset a, Map<String, JournalEntry> active) {
    final plan = a.plan(start);
    final out = a.disposedOn;
    if (out != null && out.isBefore(a.inServiceOn!)) {
      throw const _Blocked('Sortie antérieure à la mise en service.');
    }
    final exitYear = out == null || _future(out)
        ? null
        : fiscalYearOf(out, _endMonth);
    final contra = a.contraAccount;
    if (contra != null) {
      final years = {
        for (final c in _closings) c.year,
        for (var y = _openYear; y <= (s.forecastUntil ?? 0); y++) y,
        ?exitYear,
      }.where((y) => !_closed.contains(y)).toList()..sort();
      for (final y in years) {
        var end = _yearEnd(y);
        if (out != null && out.isBefore(_yearStart(y))) continue;
        if (out != null && out.isBefore(end)) end = out;
        if (end.isBefore(a.inServiceOn!)) continue;
        // Une fois l'année précédente close, on part de ce qui a vraiment été
        // comptabilisé : un oubli est ainsi rattrapé.
        final booked = y == _openYear
            ? a.priorCents +
                  active.values
                      .where(
                        (e) =>
                            e.origin == EntryOrigin.dotation &&
                            e.fiscalYear < y &&
                            e.originId.startsWith('${a.id}:'),
                      )
                      .fold<int>(0, (t, e) => t + e.debitCents)
            : plan.accumulatedAt(
                DateTime(
                  _yearStart(y).year,
                  _yearStart(y).month,
                  _yearStart(y).day - 1,
                ),
              );
        final charge = plan.accumulatedAt(end) - booked;
        if (charge < 0) {
          throw const _Blocked(
            'Le nouveau plan donne moins que ce qui est déjà amorti.',
          );
        }
        _add(
          _entry(
            origin: EntryOrigin.dotation,
            originId: '${a.id}:$y',
            journal: JournalCode.im,
            date: end,
            label: 'Amortissement $y · ${a.label}',
            lines: [
              for (final (account, sign) in [
                (Accounts.depreciation, 1),
                (contra, -1),
              ])
                EntryLine.signed(
                  account,
                  sign * charge,
                  buildingId: a.buildingId,
                  propertyId: a.propertyId,
                ),
            ],
          ),
        );
      }
    }
    if (exitYear == null) return;
    if (a.disposal == null) throw const _Blocked('Motif de sortie manquant.');
    final sale = a.disposal == DisposalKind.vente;
    if (sale && a.salePriceCents <= 0) {
      throw const _Blocked('Prix de vente manquant.');
    }
    final accumulated = contra == null ? 0 : plan.accumulatedAt(out!);
    EntryLine line(String account, int cents) => EntryLine.signed(
      account,
      cents,
      buildingId: a.buildingId,
      propertyId: a.propertyId,
    );
    _add(
      _entry(
        origin: EntryOrigin.sortie,
        originId: a.id,
        journal: JournalCode.im,
        date: out!,
        label: '${a.disposal!.label} · ${a.label}',
        lines: [
          if (contra != null) line(contra, accumulated),
          line(Accounts.assetsSoldValue, a.valueCents - accumulated),
          line(a.account, -a.valueCents),
          if (sale) ...[
            line(_treasury.account, a.salePriceCents),
            line(Accounts.assetsSoldPrice, -a.salePriceCents),
          ],
        ],
      ),
    );
  }

  // ---- Régularisations -----------------------------------------------------

  void _closingEntries() {
    for (final c in _closings) {
      if (_closed.contains(c.year)) continue;
      final end = _yearEnd(c.year);
      _expenseAdjustments(c, end);
      if (!sci) _rentAdjustments(c, end);
      _interestAdjustments(c, end);
      for (final x in c.extra) {
        _adjust(c, 'manuel:${x.id}', x.kind, x.label, 'Ajoutée à la main', [
          EntryLine.signed(
            x.account,
            -x.kind.balanceSign * x.amountCents,
            buildingId: x.buildingId,
          ),
        ], manual: true);
      }
    }
    // Annulées au premier jour de l'exercice suivant.
    for (final e in _activeByKey.values) {
      if (e.origin != EntryOrigin.regularisation) continue;
      final day = _dayAfter(_yearEnd(e.fiscalYear));
      if (_future(day) || _closed.contains(e.fiscalYear + 1)) continue;
      _add(
        _entry(
          origin: EntryOrigin.extourne,
          originId: e.originId,
          journal: JournalCode.od,
          date: day,
          label: 'Reprise · ${e.label}',
          lines: [for (final l in e.lines) l.reversed],
        ),
      );
    }
    for (final y in _closed) {
      if (!_closed.contains(y + 1)) _carryForward(y);
    }
    final open = _openYear;
    if (_yearEnd(open).isBefore(s.today)) {
      _issue(
        'a-cloturer:$open',
        'Exercice $open à clôturer',
        "Les à-nouveaux de l'exercice suivant attendent sa clôture.",
        route: '/comptabilite/${s.company.id}/cloture',
        blocking: false,
      );
    }
  }

  /// [result] : lignes de charge ou de produit, au débit si positives.
  void _adjust(
    FiscalClosing c,
    String key,
    AdjustmentKind kind,
    String title,
    String detail,
    List<EntryLine> result, {
    bool manual = false,
    String auxId = '',
    String auxLabel = '',
  }) {
    final lines = result.where((l) => l.balanceCents != 0).toList();
    if (lines.isEmpty) return;
    final reason = c.excluded[key];
    final total = lines.fold(0, (t, l) => t + l.balanceCents);
    items.add(
      ClosingItem(
        year: c.year,
        key: key,
        kind: kind,
        title: title,
        detail: detail,
        amountCents: total.abs(),
        excludedReason: reason,
        isManual: manual,
      ),
    );
    if (reason != null) return;
    final places = <(String?, String?), int>{};
    for (final l in lines) {
      final p = (l.buildingId, l.propertyId);
      places[p] = (places[p] ?? 0) + l.balanceCents;
    }
    _add(
      _entry(
        origin: EntryOrigin.regularisation,
        originId: '${c.year}:$key',
        journal: JournalCode.od,
        date: _yearEnd(c.year),
        label: '${kind.label} · $title',
        lines: [
          ...lines,
          for (final p in places.entries)
            EntryLine.signed(
              kind.balanceAccount,
              -p.value,
              auxId: auxId,
              auxLabel: auxLabel,
              buildingId: p.key.$1,
              propertyId: p.key.$2,
            ),
        ],
      ),
    );
  }

  void _expenseAdjustments(FiscalClosing c, DateTime end) {
    for (final e in s.expenses) {
      if (e.companyId != s.company.id ||
          e.openingLineId.isNotEmpty ||
          e.effectiveDate.isBefore(start) ||
          (e.state != ExpenseState.validee && !e.isLocked)) {
        continue;
      }
      final List<EntryLine> all;
      try {
        all = _expenseLines(e);
      } on _Blocked catch (b) {
        // Payée, elle est déjà signalée avec les dépenses.
        if (!sci && e.paymentDate == null && !e.invoiceDate.isAfter(end)) {
          _issue(
            'depense:${e.id}',
            '${e.title} · ${Money.format(e.totalCents)}',
            b.message,
            route: '/depenses/${e.id}',
            sourceId: e.id,
            date: e.invoiceDate,
          );
        }
        continue;
      }
      final paid = e.paymentDate != null && !e.paymentDate!.isAfter(end);
      final invoiced = !e.invoiceDate.isAfter(end);
      final booked = sci ? invoiced : paid;
      final title = '${e.title} · ${Dates.day(e.invoiceDate)}';
      bool counts(EntryLine l) => l.account.startsWith(RegExp('[26]'));

      /// Part de chaque ligne sur [from] – [to], au prorata des jours.
      List<EntryLine> part(DateTime? from, DateTime? to) => [
        for (final (i, l) in all.indexed)
          if (l.account.startsWith('6'))
            if (e.lines[i] case ExpenseLine(periodEnd: final last?)
                when last.isAfter(end))
              () {
                final first = e.lines[i].periodStart ?? e.invoiceDate;
                if (last.isBefore(first)) {
                  return const EntryLine(account: '');
                }
                final a = from == null || from.isBefore(first) ? first : from;
                final b = to == null || to.isAfter(last) ? last : to;
                final days = b.isBefore(a) ? 0 : Dates.daysInclusive(a, b);
                return EntryLine.signed(
                  l.account,
                  (l.balanceCents * days / Dates.daysInclusive(first, last))
                      .round(),
                  buildingId: l.buildingId,
                  propertyId: l.propertyId,
                );
              }(),
      ];

      if (!sci && invoiced && !paid) {
        if (e.invoiceDate.isBefore(start) &&
            !s.accepted.contains('anterieure:${e.id}')) {
          continue;
        }
        _adjust(
          c,
          'facture:${e.id}',
          AdjustmentKind.factureARecevoir,
          title,
          e.paymentDate == null
              ? "Facture de l'année, pas encore payée"
              : "Facture de l'année, payée le ${Dates.day(e.paymentDate!)}",
          all.where(counts).toList(),
          auxId: e.id,
          auxLabel: e.supplier,
        );
      } else if (!booked && !invoiced) {
        _adjust(
          c,
          'facture:${e.id}',
          AdjustmentKind.factureARecevoir,
          title,
          "Part de l'année, d'après la période couverte",
          part(null, end),
          auxId: e.id,
          auxLabel: e.supplier,
        );
      }
      if (booked || (!sci && invoiced)) {
        _adjust(
          c,
          'avance:${e.id}',
          AdjustmentKind.chargeAvance,
          title,
          'Part qui concerne la suite, au prorata des jours',
          [for (final l in part(_dayAfter(end), null)) l.reversed],
        );
      }
    }
  }

  void _rentAdjustments(FiscalClosing c, DateTime end) {
    List<EntryLine> income(Property lot, int cents, int rent, int charges) {
      final split = rent + charges == 0
          ? [cents, 0]
          : allocate(cents, [rent, charges]);
      return [
        for (final (i, a) in [Accounts.rent, Accounts.rentCharges].indexed)
          EntryLine.signed(
            a,
            split[i],
            buildingId: lot.buildingId,
            propertyId: lot.id,
          ),
      ];
    }

    for (final p in s.payments) {
      final lease = _leases[p.leaseId];
      if (lease == null ||
          p.paymentDate.isBefore(start) ||
          p.paymentDate.isAfter(end) ||
          !DateTime(p.year, p.month).isAfter(end)) {
        continue;
      }
      final lot = _lots[lease.propertyId]!;
      if (!lot.furnished) continue;
      final cents = p.paidCents > p.dueCents ? p.dueCents : p.paidCents;
      _adjust(
        c,
        'loyer-avance:${p.id}',
        AdjustmentKind.loyerAvance,
        '${lot.name} · ${p.periodLabel}',
        'Reçu le ${Dates.day(p.paymentDate)}',
        income(lot, cents, p.rentCents, p.chargesCents),
        auxId: lease.id,
        auxLabel: lot.name,
      );
    }
    for (final l in _leases.values) {
      final lot = _lots[l.propertyId]!;
      if (!lot.furnished) continue;
      var month = DateTime(start.year, start.month);
      if (l.startDate.isAfter(month)) {
        month = DateTime(l.startDate.year, l.startDate.month);
      }
      for (
        ;
        !month.isAfter(end) && l.coversMonth(month.year, month.month);
        month = DateTime(month.year, month.month + 1)
      ) {
        final found = s.payments.where(
          (p) =>
              p.leaseId == l.id &&
              p.year == month.year &&
              p.month == month.month,
        );
        final rent =
            found.firstOrNull?.rentCents ??
            l.rentForMonth(month.year, month.month);
        final charges =
            found.firstOrNull?.chargesCents ??
            l.chargesForMonth(month.year, month.month);
        final received = found
            .where((p) => !p.paymentDate.isAfter(end))
            .fold(0, (t, p) => t + p.paidCents);
        final missing = rent + charges - received;
        if (missing <= 0) continue;
        _adjust(
          c,
          'loyer-du:${l.id}:${month.year}-${month.month}',
          AdjustmentKind.loyerDu,
          '${lot.name} · ${Dates.monthYear(month.year, month.month)}',
          'Dû ${Money.format(rent + charges)}, reçu ${Money.format(received)} '
              'avant la clôture',
          [for (final x in income(lot, missing, rent, charges)) x.reversed],
          auxId: l.id,
          auxLabel: lot.name,
        );
      }
    }
  }

  void _interestAdjustments(FiscalClosing c, DateTime end) {
    for (final loan in s.loans.where((l) => belongs(l, s))) {
      final ops =
          s.operations
              .where(
                (o) =>
                    o.loanId == loan.id &&
                    !o.date.isBefore(start) &&
                    !o.date.isAfter(end),
              )
              .toList()
            ..sort((a, b) => a.date.compareTo(b.date));
      final paid = ops.where((o) => !o.isDrawdown);
      final from = (paid.isEmpty ? ops : paid).lastOrNull?.date;
      if (from == null) continue;
      final opened = book.opening
          .where((l) => l.account == Accounts.loan && l.loanId == loan.id)
          .fold(0, (t, l) => t + l.creditCents - l.debitCents);
      final remaining = realRemaining(opened, ops, from: start, at: end);
      final days = days360(_dayAfter(from), end);
      if (remaining <= 0 || days <= 0) continue;
      final byRate = loan.annualRatePct > 0;
      final interest = byRate
          ? (remaining * loan.annualRatePct / 100 * days / 360).round()
          : ((paid.lastOrNull?.interestCents ?? 0) * days / 30).round();
      _adjust(
        c,
        'interets:${loan.id}',
        AdjustmentKind.interetsCourus,
        loan.label,
        byRate
            ? '${Money.format(remaining)} × ${Pct.ratio(loan.annualRatePct / 100, digits: 2)} '
                  '× $days / 360 jours'
            : 'Dernière échéance × $days / 30 jours',
        [
          EntryLine.signed(
            Accounts.interest,
            interest,
            auxId: loan.id,
            auxLabel: loan.label,
            buildingId: loan.buildingId,
          ),
        ],
        auxId: loan.id,
        auxLabel: loan.label,
      );
    }
  }

  // ---- À-nouveaux ----------------------------------------------------------

  /// Bilan de l'exercice clos [y], repris au premier jour du suivant. En LMNP,
  /// le résultat et le compte de l'exploitant rejoignent le capital.
  void _carryForward(int y) {
    final day = _dayAfter(_yearEnd(y));
    if (_future(day)) return;
    final sums = <(String, String, String?, String?, String), int>{};
    final labels = <String, String>{};
    var result = 0;
    for (final e in s.validated) {
      if (e.companyId != s.company.id || e.fiscalYear != y) continue;
      for (final l in e.lines) {
        if (Accounts.isResult(l.account)) {
          result += l.balanceCents;
          continue;
        }
        if (l.auxLabel.isNotEmpty) labels[l.auxId] = l.auxLabel;
        final merged =
            !sci &&
            const [Accounts.owner, '120000', '129000'].contains(l.account);
        final k = merged || l.account == Accounts.capital
            ? (Accounts.capital, '', null, null, '')
            : (l.account, l.auxId, l.buildingId, l.propertyId, l.letter);
        sums[k] = (sums[k] ?? 0) + l.balanceCents;
      }
    }
    final k = (
      sci ? (result > 0 ? '129000' : '120000') : Accounts.capital,
      '',
      null,
      null,
      '',
    );
    sums[k] = (sums[k] ?? 0) + result;
    _add(
      _entry(
        origin: EntryOrigin.aNouveau,
        originId: '${s.company.id}:${y + 1}',
        journal: JournalCode.an,
        date: day,
        label: 'À-nouveaux ${y + 1}',
        lines: [
          for (final e in sums.entries)
            EntryLine.signed(
              e.key.$1,
              e.value,
              auxId: e.key.$2,
              auxLabel: labels[e.key.$2] ?? '',
              buildingId: e.key.$3,
              propertyId: e.key.$4,
              letter: e.key.$5,
            ),
        ],
      ),
    );
  }
}
