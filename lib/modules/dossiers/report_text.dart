import '../../core/format.dart';
import '../../domain/finance/rentability.dart';
import '../charges/annual_analysis.dart';
import '../charges/models/charge.dart';
import '../financement/models/loan.dart';
import '../patrimoine/models/property.dart';
import '../prospection/models/simulation.dart';
import '../societes/models/company.dart';
import '../travaux/models/work_project.dart';
import 'report_data.dart';
import 'report_model.dart';

// Rédaction des dossiers de présentation (société, immeuble, projet) :
// des chiffres vérifiables, présentés pour un comptable, un banquier ou un
// futur associé. Les notes personnelles (fiches, visites, emprunts) et les
// noms des locataires n'y figurent pas.

// ---- Mise en forme ---------------------------------------------------------

String _m(int cents) => Money.format(cents);
String _k(int cents) => moneyShort(cents);
String _d(DateTime? d) => d == null ? '—' : Dates.day(d);
String _pct(double? r) => Pct.ratio(r);
String _rate(double v) => '${Pct.toInput(v)} %';

String _surface(double? s) {
  if (s == null) return '—';
  final t = s == s.roundToDouble()
      ? s.toStringAsFixed(0)
      : s.toStringAsFixed(1).replaceAll('.', ',');
  return '$t m²';
}

String _plural(int n, String one, [String? many]) =>
    '$n ${n > 1 ? (many ?? '${one}s') : one}';

String _years(int n) => _plural(n, 'an');

RTone _tone(int cents) => cents >= 0 ? RTone.positive : RTone.negative;

String _stem(String s) {
  final t = s
      .replaceAll(RegExp(r'[^A-Za-z0-9À-ÿ]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return t.isEmpty ? 'dossier' : t;
}

String _companyLabel(Company? c) => c == null
    ? 'Société à définir'
    : c.isPersonal
    ? 'En nom propre${c.managerName.isEmpty ? '' : ' (${c.managerName})'}'
    : '${c.name} (${c.kind.label})';

const _method =
    'Méthode. Coût de revient : prix d’achat, frais d’acquisition, travaux '
    'facturés et frais bancaires. Rendement brut : loyers annuels hors '
    'charges des baux en cours / coût de revient. Rendement net : loyers '
    'charges comprises − charges d’exploitation (dernière année complète) / '
    'coût de revient. Cash-flow : loyers − charges d’exploitation − '
    'échéances d’emprunt des douze prochains mois, avant impôt sur le '
    'revenu. Montants TTC.';

// ---- Dossier immeuble ------------------------------------------------------

/// Dossier de présentation d'un immeuble au patrimoine.
Report buildingReport(BuildingReportData d) {
  final b = d.building;
  final f = BuildingFigures(d);
  return Report(
    kind: 'Dossier immeuble',
    title: b.name,
    subtitle: 'Présentation et rentabilité',
    coverLines: [
      if (b.fullAddress.isNotEmpty) b.fullAddress,
      _companyLabel(d.company),
      [
        _plural(f.lotCount, 'lot'),
        if (f.surface != null) _surface(f.surface),
        if (b.purchaseDate != null) 'acquis le ${_d(b.purchaseDate)}',
      ].join(' · '),
    ],
    coverKpis: _buildingKpis(f),
    blocks: [
      const RSection('Synthèse'),
      RKpis(_buildingKpis(f, detailed: true)),
      _buildingCallout(b.name, f),
      ..._buildingIdentity(d, f),
      ..._lotsSection(d, f),
      ..._costSection(d, f),
      ..._loansSection(d.loans, d.today, f: f),
      ..._worksDoneSection(d),
      ..._chargesSection(d, f),
      ..._rentabilitySection(d, f),
      const RPara(_method, muted: true),
    ],
    editedOn: d.today,
    author: d.company?.landlordName ?? '',
    fileStem: 'Dossier_${_stem(b.name)}',
  );
}

List<RKpi> _buildingKpis(BuildingFigures f, {bool detailed = false}) => [
  RKpi(
    'Loyers hors charges',
    '${_k(f.monthlyRentCents)} / mois',
    caption: '${_k(f.annualRentCents)} par an',
  ),
  RKpi(
    'Occupation',
    f.lotCount == 0 ? '—' : '${(f.occupancy * 100).round()} %',
    caption:
        '${f.occupied} / ${_plural(f.lotCount, 'lot')} loué'
        '${f.occupied > 1 ? 's' : ''}',
  ),
  RKpi(
    'Coût de revient',
    f.cost.totalCents == 0 ? '—' : _k(f.cost.totalCents),
    caption: 'achat, frais, travaux',
  ),
  RKpi(
    'Rendement brut',
    _pct(f.grossYield),
    caption: 'net estimé ${_pct(f.netYield)}',
    tone: RTone.positive,
  ),
  RKpi(
    'Cash-flow estimé',
    '${_k((f.annualCashflowCents / 12).round())} / mois',
    caption: 'après emprunts, avant impôt',
    tone: _tone(f.annualCashflowCents),
  ),
  if (detailed || f.remainingCents > 0)
    RKpi(
      'Capital restant dû',
      _k(f.remainingCents),
      caption: f.debtRatio == null
          ? 'emprunts'
          : '${_pct(f.debtRatio)} du coût de revient',
    ),
];

RCallout _buildingCallout(String name, BuildingFigures f) {
  final s = StringBuffer(
    '« $name » compte ${_plural(f.lotCount, 'lot')}, dont ${f.occupied} '
    'loué${f.occupied > 1 ? 's' : ''} à ce jour.',
  );
  if (f.monthlyRentCents > 0 && f.cost.totalCents > 0) {
    s.write(
      ' Les baux en cours rapportent ${_k(f.annualRentCents)} hors charges '
      'par an pour un coût de revient de ${_k(f.cost.totalCents)}, soit un '
      'rendement brut de ${_pct(f.grossYield)}.',
    );
  }
  if (f.netYield != null && f.operatingChargesCents > 0) {
    s.write(
      ' Après ${_k(f.operatingChargesCents)} de charges d’exploitation par '
      'an, le rendement net ressort à ${_pct(f.netYield)}.',
    );
  }
  if (f.debtService12mCents > 0) {
    s.write(
      ' Après les échéances d’emprunt (${_k(f.debtService12mCents)} sur '
      'douze mois), le cash-flow estimé est de '
      '${_k((f.annualCashflowCents / 12).round())} par mois avant impôt.',
    );
  } else if (f.monthlyTotalCents > 0) {
    s.write(
      ' Sans emprunt en cours, le cash-flow estimé est de '
      '${_k((f.annualCashflowCents / 12).round())} par mois avant impôt.',
    );
  }
  return RCallout(
    s.toString(),
    tone: f.monthlyTotalCents == 0
        ? RTone.neutral
        : _tone(f.annualCashflowCents),
  );
}

List<ReportBlock> _buildingIdentity(BuildingReportData d, BuildingFigures f) {
  final b = d.building;
  return [
    const RSection('L’immeuble'),
    RFacts([
      ('Adresse', b.fullAddress.isEmpty ? '—' : b.fullAddress),
      ('Propriétaire', _companyLabel(d.company)),
      if (b.constructionYear != null)
        ('Année de construction', '${b.constructionYear}'),
      ('Régime', b.coOwnership ? 'Copropriété' : 'Monopropriété'),
      ('Étape', b.status.label),
      if (b.purchaseDate != null) ('Date d’acquisition', _d(b.purchaseDate)),
      ('Lots', '${f.lotCount}'),
      if (f.surface != null) ('Surface totale des lots', _surface(f.surface)),
    ]),
  ];
}

String _lotSituation(BuildingReportData d, BuildingFigures f, Property lot) {
  final active = f.activeLeases[lot.id];
  if (active != null) return 'Loué depuis le ${_d(active.startDate)}';
  final upcoming =
      d.leases
          .where((l) => l.propertyId == lot.id && l.startDate.isAfter(f.today))
          .toList()
        ..sort((a, b) => a.startDate.compareTo(b.startDate));
  if (upcoming.isNotEmpty) {
    return 'Bail signé, entrée le ${_d(upcoming.first.startDate)}';
  }
  return 'Vacant';
}

List<ReportBlock> _lotsSection(BuildingReportData d, BuildingFigures f) {
  if (d.lots.isEmpty) {
    return const [
      RSection('Lots et état locatif'),
      RPara('Aucun lot enregistré.'),
    ];
  }
  final charges = f.monthlyTotalCents - f.monthlyRentCents;
  return [
    const RSection('Lots et état locatif'),
    RTable(
      headers: const [
        'Lot',
        'Type',
        'Surface',
        'Pièces',
        'Situation',
        'Loyer HC',
        'Charges',
      ],
      flex: const [5, 4, 3, 2, 6, 3, 3],
      numeric: const {2, 3, 5, 6},
      rows: [
        for (final l in d.lots)
          [
            l.name,
            '${l.type.label}${l.furnished ? ' meublé' : ''}',
            _surface(l.surface),
            l.rooms?.toString() ?? '—',
            _lotSituation(d, f, l),
            f.activeLeases[l.id] == null
                ? '—'
                : _m(f.activeLeases[l.id]!.rentCents),
            f.activeLeases[l.id] == null
                ? '—'
                : _m(f.activeLeases[l.id]!.chargesCents),
          ],
      ],
      total: [
        'Total',
        '',
        f.surface == null ? '' : _surface(f.surface),
        '',
        '${f.occupied} / ${f.lotCount} loué${f.occupied > 1 ? 's' : ''}',
        _m(f.monthlyRentCents),
        _m(charges),
      ],
    ),
    RPara(
      'Loyers mensuels des baux en cours au ${_d(f.today)} : '
      '${_m(f.monthlyRentCents)} hors charges, ${_m(f.monthlyTotalCents)} '
      'provisions pour charges comprises, soit ${_m(f.annualRentCents)} '
      'hors charges par an.',
    ),
  ];
}

List<ReportBlock> _costSection(BuildingReportData d, BuildingFigures f) {
  final c = f.cost;
  final b = d.building;
  return [
    const RSection('Acquisition et coût de revient'),
    RTable(
      headers: const ['Poste', 'Montant'],
      flex: const [6, 3],
      numeric: const {1},
      rows: [
        ['Prix d’achat (net vendeur)', _m(c.purchaseCents)],
        ['Frais d’acquisition (notaire, agence)', _m(c.feesCents)],
        ['Travaux facturés', _m(c.worksCents)],
        ['Frais de dossier et de garantie des emprunts', _m(c.loanFeesCents)],
      ],
      total: ['Coût de revient', _m(c.totalCents)],
    ),
    if (c.worksCommittedCents > 0)
      RPara(
        'Devis acceptés restant à facturer : ${_m(c.worksCommittedCents)}, '
        'soit un coût de revient projeté de ${_m(c.projectedCents)}.',
      ),
    RFacts([
      if (b.purchaseDate != null) ('Date d’acquisition', _d(b.purchaseDate)),
      if (f.surface != null && f.surface! > 0 && c.totalCents > 0)
        ('Coût de revient au m²', _m((c.totalCents / f.surface!).round())),
      if (d.acquisition != null && d.acquisition!.notary.isNotEmpty)
        ('Notaire', d.acquisition!.notary),
    ]),
  ];
}

List<ReportBlock> _loansSection(
  List<Loan> loans,
  DateTime today, {
  BuildingFigures? f,
  Map<String, String> buildingOf = const {},
  String title = 'Financement',
}) {
  if (loans.isEmpty) {
    return [RSection(title), const RPara('Aucun emprunt enregistré.')];
  }
  final withBuilding = buildingOf.isNotEmpty;
  final remaining = loans.fold(0, (s, l) => s + l.remainingAt(today));
  final principal = loans.fold(0, (s, l) => s + l.principalCents);
  final monthly = loans
      .where((l) => !l.isRepaidAt(today))
      .fold(0, (s, l) => s + l.math.monthlyTotalCents);
  return [
    RSection(title),
    RTable(
      headers: [
        'Emprunt',
        if (withBuilding) 'Immeuble',
        'Montant',
        'Taux',
        'Durée',
        'Du … au',
        'Mensualité',
        'Restant dû',
      ],
      flex: [5, if (withBuilding) 4, 3, 2, 2, 4, 3, 3],
      numeric: withBuilding ? const {2, 3, 4, 6, 7} : const {1, 2, 3, 5, 6},
      rows: [
        for (final l in loans)
          [
            [l.label, if (l.bank.isNotEmpty) l.bank].join(' — '),
            if (withBuilding) buildingOf[l.buildingId] ?? '—',
            _m(l.principalCents),
            _rate(l.annualRatePct),
            _years(l.years),
            '${_d(l.startDate)} – ${_d(l.endDate)}',
            l.isRepaidAt(today) ? 'Remboursé' : _m(l.math.monthlyTotalCents),
            _m(l.remainingAt(today)),
          ],
      ],
      total: [
        'Total',
        if (withBuilding) '',
        _m(principal),
        '',
        '',
        '',
        _m(monthly),
        _m(remaining),
      ],
    ),
    RPara(
      'Mensualités assurance emprunteur comprise. Capital restant dû au '
      '${_d(today)} : ${_m(remaining)}, soit '
      '${principal == 0 ? '—' : _pct(remaining / principal)} du capital '
      'emprunté.'
      '${f?.debtRatio == null ? '' : ' Il représente ${_pct(f!.debtRatio)} '
                'du coût de revient.'}',
    ),
  ];
}

String _period(WorkProject p) {
  if (p.startDate == null && p.endDate == null) return '—';
  if (p.endDate == null) return 'depuis le ${_d(p.startDate)}';
  if (p.startDate == null) return 'jusqu’au ${_d(p.endDate)}';
  return '${_d(p.startDate)} – ${_d(p.endDate)}';
}

String _contractor(BuildingReportData d, String? contactId) =>
    contactId == null ? '—' : d.contactNames[contactId] ?? '—';

/// Chantiers d'un immeuble au patrimoine : ce qui a été fait, quand, pour
/// combien.
List<ReportBlock> _worksDoneSection(BuildingReportData d) {
  if (d.works.isEmpty) {
    return const [
      RSection('Travaux'),
      RPara('Aucun chantier enregistré pour cet immeuble.'),
    ];
  }
  var planned = 0, invoiced = 0, committed = 0;
  final blocks = <ReportBlock>[const RSection('Travaux réalisés et en cours')];
  final rows = <List<String>>[];
  for (final p in d.works) {
    final w = d.budgetOf(p);
    planned += w.plannedCents;
    invoiced += w.invoicedCents;
    committed += w.uninvoicedCommittedCents;
    rows.add([
      p.name,
      d.lotName(p.propertyId),
      _period(p),
      p.status.label,
      w.plannedCents == 0 ? '—' : _m(w.plannedCents),
      _m(w.invoicedCents),
    ]);
  }
  blocks.add(
    RTable(
      headers: const [
        'Chantier',
        'Lot',
        'Période',
        'État',
        'Budget',
        'Facturé',
      ],
      flex: const [5, 4, 5, 3, 3, 3],
      numeric: const {4, 5},
      rows: rows,
      total: ['Total', '', '', '', _m(planned), _m(invoiced)],
    ),
  );
  blocks.add(
    RPara(
      '${_plural(d.works.length, 'chantier')}, ${_m(invoiced)} de travaux '
      'facturés'
      '${committed > 0 ? ' et ${_m(committed)} de devis acceptés à venir' : ''}.',
    ),
  );
  for (final p in d.works) {
    blocks.addAll(_workDetail(d, p, quotes: false));
  }
  return blocks;
}

/// Détail d'un chantier : description, tâches, factures (ou devis pour un
/// projet).
List<ReportBlock> _workDetail(
  BuildingReportData d,
  WorkProject p, {
  required bool quotes,
}) {
  final w = d.budgetOf(p);
  final tasks = d.tasksOf(p);
  final expenses = d
      .expensesOf(p)
      .where((e) => quotes ? e.isQuote : !e.isQuote)
      .toList();
  final head = [
    p.status.label,
    if (_period(p) != '—') _period(p),
    if (p.propertyId != null) 'lot ${d.lotName(p.propertyId)}',
    if (w.plannedCents > 0) 'budget ${_m(w.plannedCents)}',
    if (!quotes) 'facturé ${_m(w.invoicedCents)}',
  ].join(' · ');
  return [
    RSub(p.name),
    RPara(head, muted: true),
    if (p.description.trim().isNotEmpty) RPara(p.description.trim()),
    if (tasks.isNotEmpty)
      RBullets([
        for (final t in tasks)
          [
            [if (t.trade.isNotEmpty) t.trade, t.name].join(' : '),
            if (t.contactId != null && d.contactNames[t.contactId] != null)
              d.contactNames[t.contactId]!,
            if (t.startDate != null || t.endDate != null)
              [
                _d(t.startDate),
                _d(t.endDate),
              ].where((s) => s != '—').join(' – '),
            quotes
                ? (t.budgetCents == null ? '' : _m(t.budgetCents!))
                : (t.done ? 'terminé' : 'avancement ${t.progress} %'),
          ].where((s) => s.isNotEmpty).join(' — '),
      ]),
    if (expenses.isNotEmpty)
      RTable(
        headers: [
          'Date',
          quotes ? 'Devis' : 'Facture',
          'Entreprise',
          'Montant TTC',
          'État',
        ],
        flex: const [3, 6, 5, 3, 3],
        numeric: const {3},
        rows: [
          for (final e in expenses)
            [
              _d(e.date),
              [
                e.label,
                if (e.reference.isNotEmpty) '(${e.reference})',
              ].join(' '),
              _contractor(d, e.contactId),
              _m(e.amountCents),
              e.status.label,
            ],
        ],
      ),
  ];
}

List<ReportBlock> _chargesSection(BuildingReportData d, BuildingFigures f) {
  final y1 = f.lastYear, y0 = f.currentYear;
  if (y1.chargesCents == 0 && y0.chargesCents == 0) {
    return const [
      RSection('Charges d’exploitation'),
      RPara('Aucune charge enregistrée sur les deux dernières années.'),
    ];
  }
  final cats = [
    for (final c in ChargeCategory.values)
      if (c != ChargeCategory.impot &&
          ((y1.charges[c] ?? 0) != 0 || (y0.charges[c] ?? 0) != 0))
        c,
  ];
  return [
    const RSection('Charges d’exploitation'),
    RTable(
      headers: ['Nature', '${y1.year}', '${y0.year} (en cours)'],
      flex: const [6, 3, 3],
      numeric: const {1, 2},
      rows: [
        for (final c in cats)
          [c.label, _m(y1.charges[c] ?? 0), _m(y0.charges[c] ?? 0)],
      ],
      total: [
        'Total',
        _m(y1.operatingChargesCents),
        _m(y0.operatingChargesCents),
      ],
    ),
    const RPara(
      'Charges payées par le propriétaire (dont la part récupérable sur les '
      'locataires), hors travaux et hors impôt sur le revenu.',
      muted: true,
    ),
  ];
}

/// Tableau du bilan réel d'une ou deux années.
RTable _analysisTable(List<AnnualAnalysis> years, DateTime today) {
  String col(AnnualAnalysis a) =>
      a.year == today.year ? '${a.year} (au ${_d(today)})' : '${a.year}';
  List<String> row(String label, String Function(AnnualAnalysis) v) => [
    label,
    for (final a in years) v(a),
  ];
  return RTable(
    headers: ['', for (final a in years) col(a)],
    flex: [6, for (final _ in years) 3],
    numeric: {for (var i = 1; i <= years.length; i++) i},
    rows: [
      row('Loyers et provisions encaissés', (a) => _m(a.rentsCents)),
      row('Loyers dus selon les baux', (a) => _m(a.expectedRentsCents)),
      row('Charges d’exploitation', (a) => _m(-a.operatingChargesCents)),
      row('Résultat d’exploitation', (a) => _m(a.netOperatingCents)),
      row('Échéances d’emprunt', (a) => _m(-a.loanCents)),
      row('dont intérêts', (a) => _m(a.loanInterestCents)),
      row('Cash-flow avant impôt', (a) => _m(a.cashflowBeforeTaxCents)),
      row('Impôts sur les revenus', (a) => _m(-a.taxCents)),
      row('Rendement brut (encaissé)', (a) => _pct(a.grossYield)),
      row('Rendement net', (a) => _pct(a.netYield)),
    ],
    total: row('Cash-flow net', (a) => _m(a.cashflowCents)),
  );
}

List<ReportBlock> _rentabilitySection(BuildingReportData d, BuildingFigures f) {
  final years = [
    if (!f.lastYear.isEmpty) f.lastYear,
    if (!f.currentYear.isEmpty) f.currentYear,
  ];
  final plan = d.mainSimulation;
  return [
    const RSection('Rentabilité'),
    const RSub('Sur les baux en cours'),
    RFacts([
      ('Loyers annuels hors charges', _m(f.annualRentCents)),
      ('Coût de revient', _m(f.cost.totalCents)),
      ('Rendement brut', _pct(f.grossYield)),
      ('Charges d’exploitation annuelles', _m(f.operatingChargesCents)),
      ('Rendement net estimé', _pct(f.netYield)),
      ('Échéances d’emprunt (12 mois)', _m(f.debtService12mCents)),
      ('Cash-flow annuel estimé', _m(f.annualCashflowCents)),
      ('Cash-flow mensuel estimé', _m((f.annualCashflowCents / 12).round())),
    ]),
    const RSub('Exploitation réelle'),
    if (years.isEmpty)
      const RPara('Pas encore d’exploitation enregistrée (loyers, charges).')
    else ...[
      _analysisTable(years, d.today),
      if (years.any((a) => a.unpaidCents > 0))
        RPara(
          'Loyers dus non encaissés : ${years.map((a) => '${_m(a.unpaidCents)} en ${a.year}').join(', ')}.',
          muted: true,
        ),
    ],
    if (plan != null) ...[
      const RSub('Réel et prévisionnel'),
      _planVsReal(plan, f),
    ],
  ];
}

RTable _planVsReal(Simulation plan, BuildingFigures f) {
  final r = plan.result;
  return RTable(
    headers: ['', 'Prévu (« ${plan.name} »)', 'Réel'],
    flex: const [5, 4, 3],
    numeric: const {1, 2},
    rows: [
      [
        'Coût de revient',
        _m(plan.inputs.totalCostCents),
        _m(f.cost.totalCents),
      ],
      [
        'Loyers mensuels hors charges',
        _m(plan.inputs.monthlyRentCents),
        _m(f.monthlyRentCents),
      ],
      ['Rendement brut', _pct(r.grossYield), _pct(f.grossYield)],
      ['Rendement net', _pct(r.netYield), _pct(f.netYield)],
      [
        'Cash-flow mensuel avant impôt',
        _m(r.monthlyCashflowBeforeTax),
        _m((f.annualCashflowCents / 12).round()),
      ],
    ],
  );
}

// ---- Dossier société -------------------------------------------------------

/// Dossier de présentation d'une société (ou du patrimoine en nom propre) :
/// identité, chiffres consolidés, puis un résumé par immeuble.
Report companyReport(CompanyReportData d) {
  final c = d.company;
  final figs = [for (final b in d.buildings) (b, BuildingFigures(b))];
  final lots = figs.fold(0, (s, e) => s + e.$2.lotCount);
  final occupied = figs.fold(0, (s, e) => s + e.$2.occupied);
  final rent = figs.fold(0, (s, e) => s + e.$2.monthlyRentCents);
  final rentTotal = figs.fold(0, (s, e) => s + e.$2.monthlyTotalCents);
  final purchase = figs.fold(0, (s, e) => s + e.$2.purchase.purchaseCents);
  final cost = figs.fold(0, (s, e) => s + e.$2.cost.totalCents);
  final opex = figs.fold(0, (s, e) => s + e.$2.operatingChargesCents);
  final loans = [for (final b in d.buildings) ...b.loans, ...d.otherLoans];
  final remaining = loans.fold(0, (s, l) => s + l.remainingAt(d.today));
  final principal = loans.fold(0, (s, l) => s + l.principalCents);
  var service = 0;
  for (final l in loans) {
    for (final r
        in l.math.schedule().skip(l.paymentsMadeAt(d.today)).take(12)) {
      service += r.totalCents;
    }
  }
  final cashflow = rentTotal * 12 - opex - service;
  final gross = cost <= 0 || rent <= 0 ? null : rent * 12 / cost;
  final net = cost <= 0 || rentTotal <= 0
      ? null
      : (rentTotal * 12 - opex) / cost;
  final name = c.isPersonal
      ? (c.managerName.isEmpty ? c.name : c.managerName)
      : c.name;

  final kpis = [
    RKpi(
      'Patrimoine',
      _plural(d.buildings.length, 'immeuble'),
      caption:
          '${_plural(lots, 'lot')}, $occupied loué${occupied > 1 ? 's' : ''}',
    ),
    RKpi(
      'Loyers hors charges',
      '${_k(rent * 12)} / an',
      caption: '${_k(rent)} par mois',
    ),
    RKpi(
      'Coût de revient',
      _k(cost),
      caption: 'dont ${_k(purchase)} de prix d’achat',
    ),
    RKpi(
      'Rendement brut',
      _pct(gross),
      caption: 'net estimé ${_pct(net)}',
      tone: RTone.positive,
    ),
    RKpi(
      'Capital restant dû',
      _k(remaining),
      caption: cost <= 0 ? 'emprunts' : '${_pct(remaining / cost)} du coût',
    ),
    RKpi(
      'Cash-flow estimé',
      '${_k((cashflow / 12).round())} / mois',
      caption: 'après emprunts, avant impôt',
      tone: _tone(cashflow),
    ),
  ];

  final summary = StringBuffer(
    '${c.isPersonal ? 'Le patrimoine en nom propre' : c.name} détient '
    '${_plural(d.buildings.length, 'immeuble')} et ${_plural(lots, 'lot')}, '
    'dont $occupied loué${occupied > 1 ? 's' : ''} à ce jour '
    '(${lots == 0 ? '—' : '${(occupied * 100 / lots).round()} %'}).',
  );
  if (rent > 0 && cost > 0) {
    summary.write(
      ' Les baux en cours rapportent ${_k(rent * 12)} hors charges par an '
      'pour un coût de revient total de ${_k(cost)}, soit un rendement brut '
      'de ${_pct(gross)}.',
    );
  }
  if (loans.isNotEmpty) {
    summary.write(
      ' L’encours des emprunts est de ${_k(remaining)} '
      '(${_k(principal)} empruntés).',
    );
  }
  if (rentTotal > 0) {
    summary.write(
      ' Après charges et échéances d’emprunt, le cash-flow estimé est de '
      '${_k((cashflow / 12).round())} par mois avant impôt.',
    );
  }

  final lastYear = sumAnalyses(
    d.today.year - 1,
    figs.map((e) => e.$2.lastYear),
  );
  final currentYear = sumAnalyses(
    d.today.year,
    figs.map((e) => e.$2.currentYear),
  );
  final years = [
    if (!lastYear.isEmpty) lastYear,
    if (!currentYear.isEmpty) currentYear,
  ];

  return Report(
    kind: c.isPersonal
        ? 'Présentation du patrimoine'
        : 'Présentation de société',
    title: name,
    subtitle: c.isPersonal
        ? 'Patrimoine immobilier en nom propre'
        : 'Patrimoine immobilier et rentabilité',
    coverLines: [
      if (!c.isPersonal) c.kind.label,
      if (c.fullAddress.isNotEmpty) c.fullAddress,
      if (!c.isPersonal && c.siren.isNotEmpty) 'SIREN ${c.siren}',
    ],
    coverKpis: kpis,
    blocks: [
      const RSection('Synthèse'),
      RKpis(kpis),
      RCallout(
        summary.toString(),
        tone: rentTotal == 0 ? RTone.neutral : _tone(cashflow),
      ),
      ..._companyIdentity(c),
      const RSection('Patrimoine'),
      if (figs.isEmpty)
        const RPara('Aucun immeuble au patrimoine.')
      else
        RTable(
          headers: const [
            'Immeuble',
            'Acquis le',
            'Lots loués',
            'Loyers HC / an',
            'Coût de revient',
            'Rdt brut',
            'Restant dû',
          ],
          flex: const [6, 3, 2, 3, 3, 2, 3],
          numeric: const {2, 3, 4, 5, 6},
          rows: [
            for (final (b, f) in figs)
              [
                [
                  b.building.name,
                  if (b.building.city.isNotEmpty) b.building.city,
                ].join(', '),
                _d(b.building.purchaseDate),
                '${f.occupied} / ${f.lotCount}',
                _m(f.annualRentCents),
                _m(f.cost.totalCents),
                _pct(f.grossYield),
                _m(f.remainingCents),
              ],
          ],
          total: [
            'Total',
            '',
            '$occupied / $lots',
            _m(rent * 12),
            _m(cost),
            _pct(gross),
            _m(figs.fold(0, (s, e) => s + e.$2.remainingCents)),
          ],
        ),
      ..._loansSection(
        loans,
        d.today,
        buildingOf: {
          for (final b in d.buildings) b.building.id: b.building.name,
        },
      ),
      if (loans.isNotEmpty)
        RFacts([
          ('Capital emprunté', _m(principal)),
          ('Capital restant dû', _m(remaining)),
          ('Échéances des douze prochains mois', _m(service)),
          if (cost > 0)
            ('Restant dû / coût de revient', _pct(remaining / cost)),
          if (rentTotal > 0)
            (
              'Échéances / loyers charges comprises',
              _pct(service / (rentTotal * 12)),
            ),
        ]),
      const RSection('Rentabilité consolidée'),
      RFacts([
        ('Loyers annuels hors charges (baux en cours)', _m(rent * 12)),
        ('Charges d’exploitation annuelles', _m(opex)),
        ('Échéances d’emprunt (12 mois)', _m(service)),
        ('Rendement brut', _pct(gross)),
        ('Rendement net estimé', _pct(net)),
        ('Cash-flow annuel estimé', _m(cashflow)),
      ]),
      if (years.isNotEmpty) ...[
        const RSub('Exploitation réelle, tous immeubles'),
        _analysisTable(years, d.today),
      ],
      if (d.projects.isNotEmpty) ..._projectsOfCompany(d.projects),
      for (final (b, f) in figs) ..._buildingSummary(b, f),
      const RPara(_method, muted: true),
    ],
    editedOn: d.today,
    author: c.landlordName,
    fileStem: 'Presentation_${_stem(c.name)}',
  );
}

List<ReportBlock> _companyIdentity(Company c) {
  const months = [
    'janvier', 'février', 'mars', 'avril', 'mai', 'juin', 'juillet', //
    'août', 'septembre', 'octobre', 'novembre', 'décembre',
  ];
  if (c.isPersonal) {
    return [
      const RSection('Le propriétaire'),
      RFacts([
        ('Propriétaire', c.managerName.isEmpty ? '—' : c.managerName),
        ('Détention', 'En nom propre'),
        if (c.fullAddress.isNotEmpty) ('Domicile', c.fullAddress),
        if (c.email.isNotEmpty) ('E-mail', c.email),
        if (c.phone.isNotEmpty) ('Téléphone', c.phone),
      ]),
    ];
  }
  return [
    const RSection('La société'),
    RFacts([
      ('Raison sociale', c.name),
      ('Forme', c.kind.label),
      if (c.siren.isNotEmpty) ('SIREN', c.siren),
      if (c.rcsCity.isNotEmpty) ('RCS', c.rcsCity),
      if (c.capitalCents != null) ('Capital social', _m(c.capitalCents!)),
      if (c.fullAddress.isNotEmpty) ('Siège social', c.fullAddress),
      if (c.managerName.isNotEmpty)
        (
          'Représentant',
          '${c.managerName}${c.managerTitle.isEmpty ? '' : ', ${c.managerTitle}'}',
        ),
      if (c.managerAuthority.isNotEmpty)
        ('Pouvoirs tenus de', c.managerAuthority),
      (
        'Clôture de l’exercice',
        'Fin ${months[(c.fiscalYearEndMonth - 1).clamp(0, 11)]}',
      ),
      if (c.isSci && c.familyCompany != null)
        ('SCI familiale', c.familyCompany! ? 'Oui' : 'Non'),
      if (c.email.isNotEmpty) ('E-mail', c.email),
      if (c.phone.isNotEmpty) ('Téléphone', c.phone),
    ]),
  ];
}

List<ReportBlock> _projectsOfCompany(List<BuildingReportData> projects) => [
  const RSection('Projets d’acquisition en cours'),
  RTable(
    headers: const [
      'Projet',
      'Étape',
      'Prix',
      'Coût total prévu',
      'Rdt brut',
      'Cash-flow / mois',
    ],
    flex: const [6, 3, 3, 3, 2, 3],
    numeric: const {2, 3, 4, 5},
    rows: [
      for (final p in projects)
        () {
          final sim = p.mainSimulation;
          final r = sim?.result;
          return [
            [
              p.building.name,
              if (p.building.city.isNotEmpty) p.building.city,
            ].join(', '),
            p.opportunity?.status.label ?? p.building.status.label,
            _priceOf(p) == null ? '—' : _m(_priceOf(p)!),
            sim == null ? '—' : _m(sim.inputs.totalCostCents),
            r == null ? '—' : _pct(r.grossYield),
            r == null ? '—' : _m(r.monthlyCashflowAfterTax),
          ];
        }(),
    ],
  ),
  const RPara(
    'Chiffres du scénario principal de chaque projet (après impôt pour le '
    'cash-flow). Chaque projet fait l’objet d’un dossier de financement.',
    muted: true,
  ),
];

/// Résumé d'un immeuble dans le dossier d'une société.
List<ReportBlock> _buildingSummary(BuildingReportData d, BuildingFigures f) {
  final b = d.building;
  return [
    RSection('Immeuble : ${b.name}', newPage: true),
    RPara(
      [
        if (b.fullAddress.isNotEmpty) b.fullAddress,
        if (b.constructionYear != null) 'construit en ${b.constructionYear}',
        b.coOwnership ? 'copropriété' : 'monopropriété',
        if (b.purchaseDate != null) 'acquis le ${_d(b.purchaseDate)}',
      ].join(' · '),
      muted: true,
    ),
    RKpis(_buildingKpis(f)),
    _buildingCallout(b.name, f),
    // Sans le titre de partie : on reste dans la partie de l'immeuble.
    ..._lotsSection(d, f).skip(1),
    const RSub('Coût de revient'),
    RFacts([
      ('Prix d’achat', _m(f.cost.purchaseCents)),
      ('Frais d’acquisition', _m(f.cost.feesCents)),
      ('Travaux facturés', _m(f.cost.worksCents)),
      ('Frais bancaires', _m(f.cost.loanFeesCents)),
      ('Coût de revient', _m(f.cost.totalCents)),
      if (d.loans.isNotEmpty) ('Capital restant dû', _m(f.remainingCents)),
    ]),
    if (d.works.isNotEmpty) ...[
      const RSub('Travaux'),
      RBullets([
        for (final p in d.works)
          () {
            final w = d.budgetOf(p);
            return [
              p.name,
              p.status.label.toLowerCase(),
              if (_period(p) != '—') _period(p),
              'facturé ${_m(w.invoicedCents)}',
            ].join(' — ');
          }(),
      ]),
    ],
  ];
}

// ---- Dossier projet --------------------------------------------------------

/// Prix retenu : celui du suivi d'achat, sinon du scénario principal,
/// sinon l'offre ou le prix affiché.
int? _priceOf(BuildingReportData d) {
  final simulated = d.mainSimulation?.inputs.priceCents ?? 0;
  return d.acquisition?.priceCents ??
      (simulated > 0 ? simulated : null) ??
      d.opportunity?.offerPriceCents ??
      d.opportunity?.askingPriceCents ??
      d.building.purchasePriceCents;
}

/// Dossier de financement d'un projet d'achat (piste en prospection ou en
/// cours d'acquisition), « pour le banquier ».
Report projectReport(BuildingReportData d) {
  final b = d.building;
  final o = d.opportunity;
  final sim = d.mainSimulation;
  final r = sim?.result;
  final price = _priceOf(d);

  final kpis = [
    RKpi(
      'Prix',
      price == null ? '—' : _k(price),
      caption: o?.askingPriceCents != null && o!.askingPriceCents != price
          ? 'affiché ${_k(o.askingPriceCents!)}'
          : 'net vendeur',
    ),
    RKpi(
      'Coût total du projet',
      sim == null ? '—' : _k(sim.inputs.totalCostCents),
      caption: sim == null
          ? 'aucune simulation'
          : 'dont ${_k(sim.inputs.worksCents)} de travaux',
    ),
    RKpi(
      'Loyers prévus',
      sim == null ? '—' : '${_k(sim.inputs.monthlyRentCents)} / mois',
      caption: sim == null ? '' : '${_k(r!.annualRentCents)} par an',
    ),
    RKpi(
      'Rendement brut',
      r == null ? '—' : _pct(r.grossYield),
      caption: r == null ? '' : 'net ${_pct(r.netYield)}',
      tone: RTone.positive,
    ),
    RKpi(
      'Cash-flow',
      r == null ? '—' : '${_k(r.monthlyCashflowAfterTax)} / mois',
      caption: 'après impôt, première année',
      tone: r == null ? null : _tone(r.monthlyCashflowAfterTax),
    ),
    RKpi(
      'TRI',
      r == null ? '—' : _pct(r.irr),
      caption: r == null ? '' : 'sur ${durationText(r.monthsToSale)}',
    ),
  ];

  return Report(
    kind: 'Dossier de financement',
    title: b.name,
    subtitle: 'Projet d’acquisition',
    coverLines: [
      if (b.fullAddress.isNotEmpty) b.fullAddress,
      'Acquéreur : ${_companyLabel(d.company)}',
      if (o != null) 'Étape : ${o.status.label}',
    ],
    coverKpis: kpis,
    blocks: [
      const RSection('Synthèse du projet'),
      RKpis(kpis),
      _projectCallout(d),
      ..._propertySection(d),
      ..._plannedLots(d),
      ..._priceSection(d),
      ..._plannedWorks(d),
      ..._financingPlan(d),
      ..._simulationsSection(d),
      ..._acquisitionSection(d),
      const RPara(
        'Les chiffres prévisionnels sont issus des simulations ; ils reposent '
        'sur les hypothèses indiquées (loyers, vacance, charges, fiscalité, '
        'revalorisations) et ne constituent pas une garantie de résultat.',
        muted: true,
      ),
    ],
    editedOn: d.today,
    author: d.company?.landlordName ?? '',
    fileStem: 'Dossier_financement_${_stem(b.name)}',
  );
}

RCallout _projectCallout(BuildingReportData d) {
  final sim = d.mainSimulation;
  final lots = d.lots.length;
  final s = StringBuffer(
    'Acquisition de « ${d.building.name} »'
    '${d.building.city.isEmpty ? '' : ' à ${d.building.city}'}'
    '${lots == 0 ? '' : ', ${_plural(lots, 'lot')}'}.',
  );
  if (sim == null) {
    s.write(' Aucune simulation de rentabilité n’est encore enregistrée.');
    return RCallout(s.toString());
  }
  final i = sim.inputs;
  final r = sim.result;
  s.write(
    ' Coût total de ${_k(i.totalCostCents)} (prix, frais'
    '${i.worksCents > 0 ? ', ${_k(i.worksCents)} de travaux' : ''}), '
    'financé par ${_k(i.downPaymentCents)} d’apport et un emprunt de '
    '${_k(i.loanCents)} sur ${_years(i.loanYears)} à ${_rate(i.loanRatePct)}'
    '${i.hasConstruction ? ', à rembourser à partir de la fin du chantier (${i.constructionMonths} mois)' : ''}.'
    ' Les loyers attendus de ${_k(i.monthlyRentCents)} par mois donnent un '
    'rendement brut de ${_pct(r.grossYield)} et un cash-flow de '
    '${_k(r.monthlyCashflowAfterTax)} par mois après impôt'
    '${r.irr == null ? '' : ', pour un TRI de ${_pct(r.irr)} sur ${durationText(r.monthsToSale)}'}.',
  );
  return RCallout(s.toString(), tone: _tone(r.monthlyCashflowAfterTax));
}

List<ReportBlock> _propertySection(BuildingReportData d) {
  final b = d.building;
  final o = d.opportunity;
  return [
    const RSection('Le bien'),
    RFacts([
      if (o != null && o.title != b.name) ('Annonce', o.title),
      ('Adresse', b.fullAddress.isEmpty ? '—' : b.fullAddress),
      if (o?.askingPriceCents != null)
        ('Prix affiché', _m(o!.askingPriceCents!)),
      if (o?.offerPriceCents != null) ('Offre faite', _m(o!.offerPriceCents!)),
      if (o?.surface != null) ('Surface', _surface(o!.surface)),
      if (o?.pricePerSqmCents != null)
        ('Prix au m² (affiché)', _m(o!.pricePerSqmCents!)),
      if (o?.lotCount != null) ('Nombre de lots', '${o!.lotCount}'),
      if (o?.currentRentCents != null)
        ('Loyers actuels (hors charges)', '${_m(o!.currentRentCents!)} / mois'),
      // Comme dans l'onglet Projet : sur l'offre, sinon le prix affiché.
      if (o?.currentRentCents != null &&
          (o!.offerPriceCents ?? o.askingPriceCents ?? 0) > 0)
        (
          'Rendement brut actuel '
              '(${o.offerPriceCents == null ? 'prix affiché' : 'offre'})',
          _pct(
            o.currentRentCents! *
                12 /
                (o.offerPriceCents ?? o.askingPriceCents)!,
          ),
        ),
      if (o != null && o.dpe.isNotEmpty) ('DPE', o.dpe),
      if (b.constructionYear != null)
        ('Année de construction', '${b.constructionYear}'),
      ('Régime', b.coOwnership ? 'Copropriété' : 'Monopropriété'),
      if (o != null && o.contactName.isNotEmpty) ('Contact', o.contactName),
      if (o != null && o.visits.isNotEmpty)
        ('Visites', o.visits.map((v) => _d(v.date)).join(', ')),
      if (o != null && o.url.isNotEmpty) ('Lien de l’annonce', o.url),
    ]),
  ];
}

List<ReportBlock> _plannedLots(BuildingReportData d) {
  if (d.lots.isEmpty) return const [];
  final surface = d.lots
      .map((l) => l.surface)
      .whereType<double>()
      .fold<double>(0, (a, s) => a + s);
  return [
    const RSection('Lots prévus'),
    RTable(
      headers: const ['Lot', 'Type', 'Surface', 'Pièces', 'Étage', 'DPE'],
      flex: const [6, 5, 3, 2, 2, 2],
      numeric: const {2, 3},
      rows: [
        for (final l in d.lots)
          [
            l.name,
            '${l.type.label}${l.furnished ? ' meublé' : ''}',
            _surface(l.surface),
            l.rooms?.toString() ?? '—',
            l.floor.isEmpty ? '—' : l.floor,
            l.energyClass.isEmpty ? '—' : l.energyClass,
          ],
      ],
      total: [
        _plural(d.lots.length, 'lot'),
        '',
        surface == 0 ? '' : _surface(surface),
        '',
        '',
        '',
      ],
    ),
  ];
}

List<ReportBlock> _priceSection(BuildingReportData d) {
  final a = d.acquisition;
  final i = d.mainSimulation?.inputs;
  final price = _priceOf(d) ?? 0;
  final agency = a?.agencyFeesCents ?? i?.agencyFeesCents ?? 0;
  final notary = a?.notaryFeesCents ?? i?.effectiveNotaryFeesCents ?? 0;
  final estimated = a?.notaryFeesCents == null && i?.notaryFeesCents == null;
  return [
    const RSection('Prix et frais d’acquisition'),
    RTable(
      headers: const ['Poste', 'Montant'],
      flex: const [6, 3],
      numeric: const {1},
      rows: [
        ['Prix net vendeur', _m(price)],
        ['Frais d’agence', _m(agency)],
        [
          'Frais de notaire${estimated && notary > 0 ? ' (estimés à 8 %)' : ''}',
          _m(notary),
        ],
      ],
      total: ['Coût d’acquisition', _m(price + agency + notary)],
    ),
    if (a != null)
      RFacts([
        if (a.depositCents != null)
          ('Dépôt de garantie (séquestre)', _m(a.depositCents!)),
        if (a.loanAmountCents != null)
          ('Prêt demandé (condition suspensive)', _m(a.loanAmountCents!)),
      ]),
  ];
}

List<ReportBlock> _plannedWorks(BuildingReportData d) {
  if (d.works.isEmpty) {
    return const [
      RSection('Travaux envisagés'),
      RPara('Aucun chantier envisagé n’est enregistré.'),
    ];
  }
  var planned = 0, accepted = 0, pending = 0;
  for (final p in d.works) {
    final w = d.budgetOf(p);
    planned += w.plannedCents;
    accepted += w.committedCents;
    pending += w.pendingQuotesCents;
  }
  return [
    const RSection('Travaux envisagés'),
    RTable(
      headers: const [
        'Chantier',
        'Lot',
        'Budget',
        'Devis acceptés',
        'En attente',
      ],
      flex: const [6, 4, 3, 3, 3],
      numeric: const {2, 3, 4},
      rows: [
        for (final p in d.works)
          () {
            final w = d.budgetOf(p);
            return [
              p.name,
              d.lotName(p.propertyId),
              _m(w.plannedCents),
              _m(w.committedCents),
              _m(w.pendingQuotesCents),
            ];
          }(),
      ],
      total: ['Total', '', _m(planned), _m(accepted), _m(pending)],
    ),
    for (final p in d.works) ..._workDetail(d, p, quotes: true),
  ];
}

List<ReportBlock> _financingPlan(BuildingReportData d) {
  final sim = d.mainSimulation;
  final blocks = <ReportBlock>[const RSection('Plan de financement')];
  if (sim == null) {
    blocks.add(
      const RPara(
        'Pas encore de simulation : le plan de financement sera établi '
        'avec le premier scénario.',
      ),
    );
  } else {
    final i = sim.inputs;
    final total = i.totalCostCents;
    String share(int c) => total == 0 ? '' : _pct(c / total);
    blocks.addAll([
      RPara('Scénario « ${sim.name} ».', muted: true),
      RTable(
        headers: const ['Emplois', 'Montant', 'Part'],
        flex: const [6, 3, 2],
        numeric: const {1, 2},
        rows: [
          ['Prix d’achat', _m(i.priceCents), share(i.priceCents)],
          [
            'Frais de notaire${i.notaryFeesCents == null ? ' (estimés)' : ''}',
            _m(i.effectiveNotaryFeesCents),
            share(i.effectiveNotaryFeesCents),
          ],
          if (i.agencyFeesCents > 0)
            ['Frais d’agence', _m(i.agencyFeesCents), share(i.agencyFeesCents)],
          if (i.worksCents > 0)
            ['Travaux', _m(i.worksCents), share(i.worksCents)],
          if (i.furnitureCents > 0)
            ['Mobilier', _m(i.furnitureCents), share(i.furnitureCents)],
          if (i.bankFeesCents > 0)
            [
              'Frais bancaires et de garantie',
              _m(i.bankFeesCents),
              share(i.bankFeesCents),
            ],
          if (i.constructionFeesCents > 0)
            [
              'Frais fixes pendant le chantier (${i.constructionMonths} mois)',
              _m(i.constructionFeesCents),
              share(i.constructionFeesCents),
            ],
        ],
        total: ['Total des emplois', _m(total), total == 0 ? '' : '100 %'],
      ),
      RTable(
        headers: const ['Ressources', 'Montant', 'Part'],
        flex: const [6, 3, 2],
        numeric: const {1, 2},
        rows: [
          [
            'Apport personnel',
            _m(i.downPaymentCents),
            share(i.downPaymentCents),
          ],
          [
            'Emprunt bancaire (${_years(i.loanYears)} à ${_rate(i.loanRatePct)})',
            _m(i.loanCents),
            share(i.loanCents),
          ],
        ],
        total: [
          'Total des ressources',
          _m(i.downPaymentCents + i.loanCents),
          '',
        ],
      ),
      RFacts([
        if (i.hasConstruction) ...[
          (
            'Chantier sans loyer',
            '${i.constructionMonths} mois, différé '
                '${i.loanDeferral.label.toLowerCase()} du prêt',
          ),
          (
            'Intérêts pendant le chantier (estimation)',
            '${_m(i.constructionInterestCents)}, '
                '${i.loanDeferral == LoanDeferral.total ? 'ajoutés au capital' : 'payés chaque mois'}',
          ),
          (
            'À payer pendant le chantier',
            '${_m(i.constructionPaymentsCents)} (dont assurance '
                '${_m(i.constructionInsuranceCents)})',
          ),
          ('Capital à rembourser', _m(i.repaidCapitalCents)),
        ],
        (
          i.hasConstruction
              ? 'Mensualité après le chantier'
              : 'Mensualité de l’emprunt',
          '${_m(i.loan.monthlyTotalCents)} (dont assurance '
              '${_m(i.loan.monthlyInsuranceCents)})',
        ),
        ('Coût total du crédit', _m(i.creditCostCents)),
        (
          'Mensualité / loyers prévus',
          i.monthlyRentCents == 0
              ? '—'
              : _pct(i.loan.monthlyTotalCents / i.monthlyRentCents),
        ),
      ]),
    ]);
  }
  if (d.loans.isNotEmpty) {
    blocks
      ..add(const RSub('Emprunts envisagés'))
      ..addAll(_loansSection(d.loans, d.today).skip(1));
  }
  return blocks;
}

List<ReportBlock> _simulationsSection(BuildingReportData d) {
  final sims = d.simulations;
  if (sims.isEmpty) return const [];
  final main = sims.first;
  final shown = sims.take(4).toList();
  List<String> row(String label, String Function(Simulation) v) => [
    label,
    for (final s in shown) v(s),
  ];
  return [
    const RSection('Rentabilité prévisionnelle', newPage: true),
    if (shown.length > 1) ...[
      const RSub('Comparatif des scénarios'),
      RTable(
        headers: ['', for (final s in shown) s.name],
        flex: [5, for (final _ in shown) 3],
        numeric: {for (var k = 1; k <= shown.length; k++) k},
        rows: [
          row('Coût total', (s) => _m(s.inputs.totalCostCents)),
          row('Apport', (s) => _m(s.inputs.downPaymentCents)),
          row('Emprunt', (s) => _m(s.inputs.loanCents)),
          if (shown.any((s) => s.inputs.hasConstruction)) ...[
            row(
              'Chantier',
              (s) => s.inputs.hasConstruction
                  ? '${s.inputs.constructionMonths} mois'
                  : '—',
            ),
            row('Capital à rembourser', (s) => _m(s.inputs.repaidCapitalCents)),
          ],
          row('Loyers mensuels', (s) => _m(s.inputs.monthlyRentCents)),
          row('Rendement brut', (s) => _pct(s.result.grossYield)),
          row('Rendement net', (s) => _pct(s.result.netYield)),
          row('Rendement net d’impôt', (s) => _pct(s.result.netNetYield)),
          row('Mensualité', (s) => _m(s.inputs.loan.monthlyTotalCents)),
          row(
            'Cash-flow mensuel avant impôt',
            (s) => _m(s.result.monthlyCashflowBeforeTax),
          ),
          row(
            'Cash-flow mensuel après impôt',
            (s) => _m(s.result.monthlyCashflowAfterTax),
          ),
          row('TRI', (s) => _pct(s.result.irr)),
          row('Régime fiscal', (s) => s.inputs.regime.label),
        ],
      ),
      if (sims.length > shown.length)
        RPara(
          '${sims.length - shown.length} autre(s) scénario(s) non repris.',
          muted: true,
        ),
    ],
    RSub('Scénario principal : « ${main.name} »'),
    ..._simulationDetail(main),
  ];
}

List<ReportBlock> _simulationDetail(Simulation s) {
  final i = s.inputs;
  final r = s.result;
  final years = r.years;
  final shown = years.length <= 25 ? years : [...years.take(20), years.last];
  return [
    RKpis([
      RKpi('Rendement brut', _pct(r.grossYield), tone: RTone.positive),
      RKpi('Rendement net', _pct(r.netYield)),
      RKpi('Net d’impôt', _pct(r.netNetYield)),
      RKpi(
        'Cash-flow / mois',
        _k(r.monthlyCashflowAfterTax),
        caption: 'après impôt',
        tone: _tone(r.monthlyCashflowAfterTax),
      ),
      RKpi('TRI', _pct(r.irr), caption: 'sur ${durationText(r.monthsToSale)}'),
      RKpi(
        'Enrichissement net',
        _k(r.netGainCents),
        caption: 'en fin de détention',
        tone: _tone(r.netGainCents),
      ),
    ]),
    const RSub('Hypothèses'),
    RFacts([
      ('Loyers mensuels', _m(i.monthlyRentCents)),
      ('Vacance et impayés', _rate(i.vacancyPct)),
      ('Taxe foncière', '${_m(i.propertyTaxCents)} / an'),
      ('Assurance propriétaire', '${_m(i.insuranceCents)} / an'),
      if (i.coproChargesCents > 0)
        (
          'Charges de copropriété non récupérables',
          '${_m(i.coproChargesCents)} / an',
        ),
      if (i.managementPct > 0)
        ('Frais de gestion', '${_rate(i.managementPct)} des loyers'),
      if (i.maintenanceCents > 0)
        ('Entretien', '${_m(i.maintenanceCents)} / an'),
      if (i.otherChargesCents > 0)
        ('Autres charges', '${_m(i.otherChargesCents)} / an'),
      ('Régime fiscal', i.regime.label),
      if (i.regime != TaxRegime.sciIs)
        ('Tranche marginale d’imposition', _rate(i.marginalTaxPct)),
      ('Revalorisation des loyers', '${_rate(i.rentIndexPct)} / an'),
      ('Revalorisation des charges', '${_rate(i.chargesIndexPct)} / an'),
      if (i.resalePriceCents == null)
        ('Revalorisation du bien', '${_rate(i.appreciationPct)} / an')
      else
        ('Prix de revente', _m(i.resalePriceCents!)),
      if (i.resaleFeesPct > 0)
        ('Frais de vente', '${_rate(i.resaleFeesPct)} du prix'),
      if (i.prepaymentPenaltyPct > 0)
        (
          'Indemnités de remboursement anticipé',
          '${_rate(i.prepaymentPenaltyPct)} du capital restant dû',
        ),
      if (i.hasConstruction)
        ('Chantier, sans loyer', '${i.constructionMonths} mois'),
      (
        'Durée de détention',
        '${durationText(r.monthsToSale)}'
            '${i.hasConstruction ? ', chantier compris' : ''}',
      ),
      (
        'Emprunt',
        '${_m(i.loanCents)} sur ${_years(i.loanYears)} à ${_rate(i.loanRatePct)}, assurance ${_rate(i.loanInsurancePct)}',
      ),
      if (r.breakEvenPriceCents != null)
        (
          'Prix d’équilibre (cash-flow nul avant impôt)',
          _m(r.breakEvenPriceCents!),
        ),
    ]),
    const RSub('Projection annuelle'),
    RTable(
      headers: const [
        'Année',
        'Loyers',
        'Charges',
        'Échéances',
        'Impôt',
        'Cash-flow',
        'Restant dû',
      ],
      flex: const [2, 3, 3, 3, 3, 3, 3],
      numeric: const {0, 1, 2, 3, 4, 5, 6},
      rows: [
        if (i.hasConstruction)
          [
            'Chantier',
            '—',
            '—',
            _m(i.constructionPaymentsCents),
            '—',
            _m(0 - i.constructionPaymentsCents),
            _m(i.repaidCapitalCents),
          ],
        for (final y in shown)
          [
            '${y.year}',
            _m(y.rents),
            _m(y.charges),
            _m(y.loanPayments),
            _m(y.tax),
            _m(y.cashflowAfterTax),
            _m(y.remainingLoan),
          ],
      ],
      total: [
        'Total',
        _m(years.fold(0, (a, y) => a + y.rents)),
        _m(years.fold(0, (a, y) => a + y.charges)),
        _m(
          years.fold(i.constructionPaymentsCents, (a, y) => a + y.loanPayments),
        ),
        _m(years.fold(0, (a, y) => a + y.tax)),
        _m(r.cumulatedCashflowCents),
        '',
      ],
    ),
    RPara(
      'Revente estimée au bout de ${durationText(r.monthsToSale)}'
      '${i.hasConstruction ? ' (chantier compris)' : ''} : '
      '${_m(r.resaleCents)}. Enrichissement net (revente'
      '${i.resaleFeesPct > 0 ? ' − frais de vente de '
                '${_m(r.resaleFeesCents)}' : ''} − capital restant dû'
      '${i.prepaymentPenaltyPct > 0 ? ' − indemnités de remboursement '
                'anticipé de ${_m(r.prepaymentPenaltyCents)}' : ''}'
      '${i.regime == TaxRegime.sciIs ? ' − impôt sur la plus-value de '
                '${_m(r.resaleTaxCents)}' : ''} + cash-flows cumulés − '
      'apport) : ${_m(r.netGainCents)}.',
      muted: true,
    ),
  ];
}

List<ReportBlock> _acquisitionSection(BuildingReportData d) {
  final a = d.acquisition;
  if (a == null) return const [];
  return [
    const RSection('Suivi de l’achat'),
    RTable(
      headers: const ['Jalon', 'Date prévue', 'Réalisé le'],
      flex: const [6, 3, 3],
      rows: [
        for (final s in a.steps)
          [
            s.kind.label,
            _d(a.expectedDate(s.kind)),
            s.done ? _d(s.doneDate) : '—',
          ],
      ],
    ),
    RPara(
      '${a.doneCount} / ${a.steps.length} jalons franchis'
      '${a.nextStep == null ? '.' : ' ; prochain : ${a.nextStep!.kind.label.toLowerCase()}.'}',
      muted: true,
    ),
    RFacts([
      if (a.notary.isNotEmpty) ('Notaire', a.notary),
      if (a.agent.isNotEmpty) ('Agence', a.agent),
      if (a.bank.isNotEmpty) ('Banque', a.bank),
    ]),
  ];
}
