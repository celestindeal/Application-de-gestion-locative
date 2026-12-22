import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../../../core/format.dart';
import '../../../domain/compta/accounts.dart';
import '../../depenses/expense_export.dart';
import '../../depenses/models/expense.dart';
import '../../depenses/models/receipt.dart';
import '../../dossiers/report_model.dart';
import '../models/journal_entry.dart';
import 'closing_checks.dart';
import 'fec.dart';
import 'fiscal_build.dart';
import 'ledger_build.dart';
import 'ledger_reports.dart';
import 'tax_return.dart';

/// Tout ce qui compose les états d'un exercice.
class AnnualData {
  AnnualData({
    required this.sources,
    required this.build,
    required this.year,
    required this.entries,
    required this.placeNames,
    this.fiscal,
    this.reasons = const {},
  });
  final LedgerSources sources;
  final LedgerBuild build;
  final int year;
  final List<JournalEntry> entries;
  final Map<String, String> placeNames;

  /// Null pour une SCI à l'IS : voir [sci].
  final FiscalYear? fiscal;

  /// Motifs donnés par l'utilisateur, par point de contrôle.
  final Map<String, String> reasons;

  /// Anomalies acceptées, avec leur motif.
  late final Map<String, String> accepted = acceptedIssues(
    sources,
    year,
    reasons,
  );

  bool get isClosed => build.closedYears.contains(year);
  DateTime get end => fiscalYearEnd(year, sources.company.fiscalYearEndMonth);
  DateTime get start {
    final last = fiscalYearEnd(year - 1, sources.company.fiscalYearEndMonth);
    return DateTime(last.year, last.month, last.day + 1);
  }

  String place(String? id) =>
      id == null ? 'Frais généraux' : placeNames[id] ?? 'Immeuble supprimé';
  SciYear? get sci => build.sciYears[year];
  late final TaxReturn? taxReturn = fiscal == null && sci == null
      ? null
      : buildTaxReturn(sources, entries, year, lmnp: fiscal, sci: sci);
}

/// Points de contrôle acceptés pour l'exercice, avec leur motif : on refait les
/// contrôles comme si rien n'avait été accepté.
Map<String, String> acceptedIssues(
  LedgerSources s,
  int year,
  Map<String, String> reasons,
) {
  if (reasons.isEmpty) return const {};
  final bare = s.copyWith(accepted: const {});
  return {
    for (final i in closingChecks(bare, buildLedger(bare), year))
      i.title: ?reasons[i.id],
  };
}

String _csv(List<List<String>> rows) =>
    '\uFEFF${[for (final r in rows) r.map((c) => '"${c.replaceAll('"', '""')}"').join(';')].join('\r\n')}\r\n';

String _amount(int c) =>
    '${c < 0 ? '-' : ''}${c.abs() ~/ 100},'
    '${(c.abs() % 100).toString().padLeft(2, '0')}';

String balanceCsv(AnnualData d) => _csv([
  ['Compte', 'Intitulé', 'Débit', 'Crédit', 'Solde'],
  for (final b in trialBalance(d.entries))
    [
      b.account,
      b.label,
      _amount(b.debitCents),
      _amount(b.creditCents),
      _amount(b.balanceCents),
    ],
]);

String generalLedgerCsv(AnnualData d) => _csv([
  [
    'Compte',
    'Intitulé',
    'Date',
    'Numéro',
    'Libellé',
    'Auxiliaire',
    'Bien',
    'Débit',
    'Crédit',
    'Solde',
  ],
  for (final b in trialBalance(d.entries))
    for (final m in accountLedger(d.entries, b.account))
      [
        b.account,
        b.label,
        Dates.day(m.entry.date),
        '${m.entry.number ?? ''}',
        m.entry.label,
        m.line.auxLabel,
        d.place(m.line.buildingId),
        _amount(m.line.debitCents),
        _amount(m.line.creditCents),
        _amount(m.balanceCents),
      ],
]);

/// Immobilisations de l'exercice : valeur, cumul, dotation, sort fiscal.
List<
  ({
    String label,
    String place,
    String account,
    int valueCents,
    int chargeCents,
    int accumulatedCents,
  })
>
assetRows(AnnualData d) {
  final book = d.sources.book;
  final before = d.end.month == 12
      ? DateTime(d.year)
      : DateTime(d.end.year - 1, d.end.month + 1);
  return [
    for (final a in d.sources.assets)
      if (a.companyId == d.sources.company.id &&
          !a.acquiredOn.isAfter(d.end) &&
          (a.disposedOn == null || !a.disposedOn!.isBefore(before)))
        () {
          final plan = a.plan(book.startDate);
          final last = a.disposedOn != null && !a.disposedOn!.isAfter(d.end)
              ? a.disposedOn!
              : d.end;
          final from = before.isBefore(book.startDate)
              ? book.startDate
              : before;
          return (
            label: a.label,
            place: d.place(a.buildingId),
            account: a.account,
            valueCents: a.valueCents,
            chargeCents: plan.between(from, last),
            accumulatedCents: plan.accumulatedAt(last),
          );
        }(),
  ];
}

String assetsCsv(AnnualData d) => _csv([
  [
    'Bien',
    'Immobilisation',
    'Compte',
    'Valeur',
    "Amortissement de l'année",
    'Amortissements cumulés',
    'Valeur restante',
  ],
  for (final a in assetRows(d))
    [
      a.place,
      a.label,
      a.account,
      _amount(a.valueCents),
      _amount(a.chargeCents),
      _amount(a.accumulatedCents),
      _amount(a.valueCents - a.accumulatedCents),
    ],
]);

String taxReturnCsv(TaxReturn r) => _csv([
  ['Formulaire', 'Case', 'Libellé', 'Montant', 'Comptes'],
  for (final b in r.boxes)
    if (b.cents != 0)
      [
        b.box.form,
        b.box.code,
        b.box.label,
        _amount(b.cents),
        b.accounts.map((a) => a.account).join(', '),
      ],
]);

/// Étapes du résultat fiscal, en clair.
List<(String, int)> fiscalSteps(FiscalYear f) {
  final r = f.result;
  return [
    ('Loyers et charges facturées', f.input.incomeCents),
    ('Dépenses, impôts et intérêts', -f.input.chargesCents),
    ('Résultat avant amortissements', r.beforeCents),
    ('Amortissements comptés', r.bookedCents),
    ("Limite d'amortissement", r.limitCents),
    ('Amortissements déduits', -r.deductedCents),
    ('Mis de côté pour plus tard', r.newDeferredCents),
    if (r.lostCents != 0) ('Perdus (règles 2027)', r.lostCents),
    if (r.usedDeferredCents != 0)
      ('Anciens amortissements utilisés', -r.usedDeferredCents),
    if (r.usedDeficitCents != 0)
      ('Anciens déficits utilisés', -r.usedDeficitCents),
    ('Bénéfice imposable', r.taxableCents),
    ("Déficit de l'année, à reporter", r.newDeficitCents),
  ];
}

/// Du résultat comptable à l'impôt sur les sociétés.
List<(String, int)> sciSteps(SciYear f) {
  final i = f.input;
  final r = f.result;
  return [
    ('Résultat avant impôt', i.resultCents),
    if (f.excessInterestCents != 0)
      ("Intérêts d'associés non déductibles", f.excessInterestCents),
    for (final a in f.adjustments) (a.label, a.cents),
    ('Résultat fiscal', r.beforeDeficitsCents),
    if (r.usedDeficitCents != 0)
      ('Anciens déficits utilisés', -r.usedDeficitCents),
    ('Base imposable', r.baseCents),
    if (r.reduced) ('Dont au taux réduit', r.reducedBaseCents),
    ('Impôt sur les sociétés', r.taxCents),
    ("Déficit de l'année, à reporter", r.newDeficitCents),
  ];
}

/// États de l'exercice en PDF.
Report annualReport(AnnualData d) {
  final c = d.sources.company;
  final result = summarize(d.entries);
  final balances = trialBalance(d.entries);
  String m(int cents) => Money.format(cents);

  /// Un tableau trop long ne passe pas à la page suivante : on le découpe.
  List<ReportBlock> table(
    List<String> headers,
    List<List<String>> rows, {
    required Set<int> numeric,
    List<int>? flex,
    List<String>? total,
  }) => [
    for (var i = 0; i < rows.length; i += 28)
      RTable(
        headers: headers,
        rows: rows.skip(i).take(28).toList(),
        numeric: numeric,
        flex: flex,
        total: i + 28 >= rows.length ? total : null,
      ),
  ];

  int sum(bool Function(AccountBalance) test) =>
      balances.where(test).fold(0, (t, b) => t + b.balanceCents);
  final assets = <List<String>>[];
  final debts = <List<String>>[];
  var assetTotal = 0;
  var debtTotal = 0;
  for (final b in balances) {
    if (Accounts.isResult(b.account) || b.balanceCents == 0) continue;
    final equity = b.account.startsWith('1') && !b.account.startsWith('16');
    // Les amortissements viennent en moins de l'actif.
    final active =
        !equity && (b.balanceCents > 0 || b.account.startsWith('28'));
    if (active) {
      assets.add([b.account, b.label, m(b.balanceCents)]);
      assetTotal += b.balanceCents;
    } else {
      debts.add([b.account, b.label, m(-b.balanceCents)]);
      debtTotal -= b.balanceCents;
    }
  }
  final net = result.total.resultCents;
  debts.add(['', "Résultat de l'exercice", m(net)]);
  debtTotal += net;
  final f = d.fiscal;
  final tax = d.sci;
  final partners = auxiliaryBalances(d.entries, Accounts.partners);
  final ret = d.taxReturn;
  final loans = loanSplit(d.sources, d.entries, d.year);
  final treasury = treasuryByPlace(d.entries);
  return Report(
    kind: 'États annuels',
    title: c.name,
    subtitle: 'Exercice ${d.year}, clos le ${Dates.long(d.end)}',
    coverLines: [
      d.sources.book.regime.label,
      if (c.siren.isNotEmpty) 'SIREN ${c.siren}',
      d.isClosed
          ? 'Exercice clos et verrouillé'
          : 'Provisoire : exercice pas encore clos',
    ],
    coverKpis: [
      RKpi('Loyers et charges', m(result.total.incomeCents)),
      RKpi('Résultat comptable', m(net)),
      if (tax != null) RKpi('Impôt', m(tax.result.taxCents)),
      if (f != null) RKpi('Bénéfice imposable', m(f.result.taxableCents)),
      if (f != null && f.result.newDeficitCents > 0)
        RKpi('Déficit à reporter', m(f.result.newDeficitCents)),
    ],
    editedOn: d.sources.today,
    author: c.landlordName,
    fileStem: 'etats-${d.year}',
    blocks: [
      const RSection('Bilan'),
      const RSub('Actif'),
      ...table(
        const ['Compte', 'Intitulé', 'Montant'],
        assets,
        numeric: const {2},
        flex: const [2, 6, 3],
        total: ['', 'Total', m(assetTotal)],
      ),
      const RSub('Passif'),
      ...table(
        const ['Compte', 'Intitulé', 'Montant'],
        debts,
        numeric: const {2},
        flex: const [2, 6, 3],
        total: ['', 'Total', m(debtTotal)],
      ),
      const RSection('Compte de résultat'),
      ...table(
        const ['Compte', 'Intitulé', 'Montant'],
        [
          for (final b in balances)
            if (Accounts.isResult(b.account) && b.balanceCents != 0)
              [b.account, b.label, m(-b.balanceCents)],
        ],
        numeric: const {2},
        flex: const [2, 6, 3],
        total: ['', 'Résultat', m(-sum((b) => Accounts.isResult(b.account)))],
      ),
      const RSection('Résultat et trésorerie par bien'),
      ...table(
        const [
          'Bien',
          'Loyers',
          'Dépenses',
          'Intérêts',
          'Amortissements',
          'Résultat',
          'Trésorerie',
        ],
        [
          for (final k in {...result.places.keys, ...treasury.keys})
            [
              d.place(k),
              m(result.places[k]?.incomeCents ?? 0),
              m(result.places[k]?.expenseCents ?? 0),
              m(result.places[k]?.interestCents ?? 0),
              m(result.places[k]?.depreciationCents ?? 0),
              m(result.places[k]?.resultCents ?? 0),
              m(treasury[k] ?? 0),
            ],
        ],
        numeric: const {1, 2, 3, 4, 5, 6},
        flex: const [4, 3, 3, 3, 3, 3, 3],
      ),
      if (d.sources.assets.any((a) => a.companyId == c.id)) ...[
        const RSection('Immobilisations et amortissements'),
        ...table(
          const ['Immobilisation', 'Bien', 'Valeur', 'Année', 'Cumul', 'Reste'],
          [
            for (final a in assetRows(d))
              [
                a.label,
                a.place,
                m(a.valueCents),
                m(a.chargeCents),
                m(a.accumulatedCents),
                m(a.valueCents - a.accumulatedCents),
              ],
          ],
          numeric: const {2, 3, 4, 5},
          flex: const [4, 3, 3, 3, 3, 3],
        ),
      ],
      if (loans.isNotEmpty) ...[
        const RSection('Emprunts'),
        ...table(
          const ['Prêt', 'Reste dû', "À moins d'un an", "À plus d'un an"],
          [
            for (final l in loans)
              [
                l.label,
                m(l.totalCents),
                m(l.totalCents - l.longCents),
                m(l.longCents),
              ],
          ],
          numeric: const {1, 2, 3},
          flex: const [5, 3, 3, 3],
        ),
      ],
      if (f != null) ...[
        const RSection('Résultat fiscal'),
        RFacts([
          for (final (label, cents) in fiscalSteps(f)) (label, m(cents)),
        ]),
        if (f.result.deferred.isNotEmpty || f.result.deficits.isNotEmpty)
          ...table(
            const ['À reporter', 'Année', 'Montant'],
            [
              for (final x in f.result.deferred)
                ['Amortissements', '${x.year}', m(x.cents)],
              for (final x in f.result.deficits)
                ['Déficit', '${x.year}', m(x.cents)],
            ],
            numeric: const {2},
          ),
        for (final b in f.blockers)
          RCallout('${b.title}. ${b.message}', tone: RTone.negative),
      ],
      if (tax != null) ...[
        const RSection('Impôt sur les sociétés'),
        RFacts([
          for (final (label, cents) in sciSteps(tax)) (label, m(cents)),
          ('Reste à payer', m(tax.dueCents)),
        ]),
        for (final b in tax.blockers)
          RCallout('${b.title}. ${b.message}', tone: RTone.negative),
        if (tax.rentTax.isNotEmpty) ...[
          const RSub('Contribution sur les revenus locatifs'),
          ...table(
            const ['Immeuble', 'Loyers encaissés', 'Contribution', ''],
            [
              for (final l in tax.rentTax)
                [d.place(l.buildingId), m(l.rentCents), m(l.taxCents), l.note],
            ],
            numeric: const {1, 2},
          ),
        ],
        if (partners.isNotEmpty) ...[
          const RSection('Comptes courants des associés'),
          ...table(
            const ['Associé', 'La société lui doit'],
            [
              for (final p in partners.values) [p.label, m(-p.cents)],
            ],
            numeric: const {1},
          ),
        ],
      ],
      if (ret != null) ...[
        const RSection('Liasse préparatoire'),
        RPara(
          '${ret.forms.source}. Document préparatoire : ce ne sont pas les '
          'formulaires officiels.',
          muted: true,
        ),
        ...table(
          const ['Formulaire', 'Case', 'Libellé', 'Montant'],
          [
            for (final b in ret.boxes)
              if (b.cents != 0)
                [b.box.form, b.box.code, b.box.label, m(b.cents)],
          ],
          numeric: const {3},
          flex: const [3, 2, 7, 3],
        ),
      ],
      if (d.accepted.isNotEmpty) ...[
        const RSection('Anomalies acceptées'),
        ...table(
          const ['Point', 'Motif'],
          [
            for (final e in d.accepted.entries) [e.key, e.value],
          ],
          numeric: const {},
        ),
      ],
    ],
  );
}

/// Dossier annuel : FEC, états, liasse préparatoire et justificatifs.
Future<({Uint8List zip, List<String> missing})> buildAnnualZip(
  AnnualData d, {
  required Uint8List pdf,
  required String Function(ExpenseLine) place,
  required Map<String, Receipt> receipts,
  required Future<Uint8List> Function(String id) readFile,
}) async {
  final archive = Archive();
  void add(String name, String text) =>
      archive.addFile(ArchiveFile.bytes(name, utf8.encode(text)));
  final company = d.sources.company;
  add(
    d.isClosed && company.siren.isNotEmpty
        ? fecName(company.siren, d.end)
        : 'provisoire-${fecName(company.siren, d.end)}',
    buildFec(d.entries, cash: !d.sources.book.isSci),
  );
  add('journal.csv', journalCsv(d.entries, (l) => d.place(l.buildingId)));
  add('grand-livre.csv', generalLedgerCsv(d));
  add('balance.csv', balanceCsv(d));
  add('immobilisations.csv', assetsCsv(d));
  if (d.taxReturn case final r?) {
    add('liasse-preparatoire.csv', taxReturnCsv(r));
  }
  add(
    'anomalies-acceptees.csv',
    _csv([
      ['Point', 'Motif'],
      for (final e in d.accepted.entries) [e.key, e.value],
    ]),
  );
  archive.addFile(ArchiveFile.bytes('etats-${d.year}.pdf', pdf));
  final first = fiscalYearEnd(d.year - 1, company.fiscalYearEndMonth);
  final missing = await addExpenses(
    archive,
    [
      for (final e in d.sources.expenses)
        if (e.companyId == company.id &&
            !e.isCancelled &&
            e.effectiveDate.isAfter(first) &&
            !e.effectiveDate.isAfter(d.end))
          e,
    ],
    company: (_) => company.name,
    place: place,
    receipts: receipts,
    readFile: readFile,
  );
  return (zip: ZipEncoder().encodeBytes(archive), missing: missing);
}
