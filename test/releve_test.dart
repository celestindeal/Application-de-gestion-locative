import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/modules/comptabilite/logic/bank_import.dart';
import 'package:gestion_locative/modules/comptabilite/logic/bank_match.dart';
import 'package:gestion_locative/modules/comptabilite/logic/closing_checks.dart';
import 'package:gestion_locative/modules/comptabilite/logic/ledger_build.dart';
import 'package:gestion_locative/modules/comptabilite/models/bank_line.dart';
import 'package:gestion_locative/modules/depenses/logic/receipt_text.dart';
import 'package:gestion_locative/modules/depenses/models/expense.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'sci_test.dart' show sciSources;

// Relevés et tickets fictifs.
const _ofx = '''
OFXHEADER:100
DATA:OFXSGML
<OFX><BANKMSGSRSV1><STMTTRNRS><STMTRS><CURDEF>EUR
<BANKACCTFROM><BANKID>10000<ACCTID>00001234567<ACCTTYPE>CHECKING</BANKACCTFROM>
<BANKTRANLIST><DTSTART>20250101<DTEND>20250131
<STMTTRN><TRNTYPE>DEBIT<DTPOSTED>20250110120000<TRNAMT>-300.00<FITID>A1<NAME>PRLV ASSUREUR &amp; CIE<MEMO>CONTRAT 12
</STMTTRN>
<STMTTRN><TRNTYPE>CREDIT<DTPOSTED>20250105<TRNAMT>+1000.00<FITID>A2<NAME>VIR LOCATAIRE
</STMTTRN>
</BANKTRANLIST>
<LEDGERBAL><BALAMT>1500.50<DTASOF>20250131</LEDGERBAL>
</STMTRS></STMTTRNRS></BANKMSGSRSV1></OFX>
''';

StatementRow _row(DateTime d, int cents, String label) =>
    (date: d, cents: cents, label: label, balanceCents: null);

BankLine _line(
  String id,
  DateTime d,
  int cents, {
  String label = 'CB',
  List<BankLink> links = const [],
  int? balance,
}) => BankLine(
  id: id,
  companyId: 'sci',
  account: 'Compte',
  date: d,
  amountCents: cents,
  label: label,
  links: links,
  balanceCents: balance,
);

BankCandidate _candidate(
  String id,
  DateTime d,
  int cents, {
  String title = 'Dépense',
  bool unpaid = false,
}) => BankCandidate(
  link: (kind: BankLinkKind.depense, id: id),
  title: title,
  date: d,
  cents: cents,
  route: '',
  unpaid: unpaid,
);

void main() {
  setUpAll(() => initializeDateFormatting('fr_FR'));

  group('Lecture des relevés', () {
    test('montants', () {
      expect(parseBankAmount('-1 234,56'), -123456);
      expect(parseBankAmount('1\u202F234,5 €'), 123450);
      expect(parseBankAmount('1.234,56'), 123456);
      expect(parseBankAmount('1,234.56'), 123456);
      expect(parseBankAmount('1.234'), 123400);
      expect(parseBankAmount('(12,00)'), -1200);
      expect(parseBankAmount('+5.20'), 520);
      expect(parseBankAmount('abc'), isNull);
      expect(parseBankAmount(''), isNull);
    });

    test('dates', () {
      expect(parseBankDate('05/02/25'), DateTime(2025, 2, 5));
      expect(parseBankDate('2025-02-05'), DateTime(2025, 2, 5));
      expect(parseBankDate('20250205120000[+1:CET]'), DateTime(2025, 2, 5));
      expect(parseBankDate('31/02/2025'), isNull);
    });

    test('OFX : opérations, compte et solde de chaque jour', () {
      expect(isOfx(_ofx), isTrue);
      final s = parseOfx(_ofx).single;
      expect(s.account, 'Compte …4567');
      expect(s.rows.map((r) => r.cents), [-30000, 100000]);
      expect(s.rows.first.label, 'PRLV ASSUREUR & CIE CONTRAT 12');
      expect(s.rows.first.balanceCents, 150050);
      expect(s.rows.last.balanceCents, 180050);
    });

    test('CSV débit/crédit, avec un en-tête de compte et des accents', () {
      final bytes = latin1.encode(
        'Compte n° 123;;;\r\n'
        '\r\n'
        'Date opération;Libellé;Débit;Crédit\r\n'
        '10/01/2025;PRLV ASSURANCE;-300,00;\r\n'
        '05/01/2025;"VIR LOYER; JANVIER";;1 000,00\r\n'
        'Total;;;\r\n',
      );
      final table = bankTable(decodeBankFile(bytes));
      final c = detectColumns(table)!;
      final r = readBankCsv(table, c);
      expect(r.rows.map((x) => x.cents), [-30000, 100000]);
      expect(r.rows.last.label, 'VIR LOYER; JANVIER');
      expect(r.skipped, 1);
    });

    test('CSV à une colonne montant et solde vérifié', () {
      List<StatementRow> read(String body) {
        final t = bankTable('Date;Libellé;Montant;Solde\n$body');
        return readBankCsv(t, detectColumns(t)!).rows;
      }

      final up = read('01/01/2025;A;10,00;110,00\n02/01/2025;B;-5,00;105,00\n');
      expect(up.map((r) => r.balanceCents), [11000, 10500]);
      final down = read(
        '02/01/2025;B;-5,00;105,00\n02/01/2025;C;10,00;110,00\n'
        '01/01/2025;A;10,00;100,00\n',
      );
      expect(down.map((r) => r.balanceCents), [10500, 10500, 10000]);
      // Un solde incohérent est ignoré, pas recopié.
      final wrong = read('01/01/2025;A;10,00;1,00\n02/01/2025;B;5,00;2,00\n');
      expect(wrong.map((r) => r.balanceCents), [null, null]);
    });

    test('colonnes inconnues : rien n’est deviné', () {
      expect(detectColumns(bankTable('a;b;c\n1;2;3')), isNull);
    });

    test('réimporter ne double rien, même avec d’autres libellés', () {
      final d = DateTime(2025, 1, 10);
      List<BankLine> add(List<StatementRow> rows, List<BankLine> known) =>
          newBankLines(rows, companyId: 'sci', account: 'C', known: known);
      final first = add([_row(d, -500, 'A')], const []);
      expect(first, hasLength(1));
      expect(add([_row(d, -500, 'A')], first), isEmpty);
      expect(add([_row(d, -500, 'AUTRE FORMAT')], first), isEmpty);
      // Deuxième achat identique le même jour, arrivé plus tard.
      final second = add([_row(d, -500, 'B'), _row(d, -500, 'A')], first);
      expect(second.single.label, 'B');
      expect(second.single.id, isNot(first.single.id));
      expect(
        newBankLines(
          [_row(d, -500, 'A')],
          companyId: 'sci',
          account: 'Autre',
          known: first,
        ),
        hasLength(1),
      );
      expect(
        newBankLines(
          [_row(d, -500, 'A')],
          companyId: 'sci',
          account: 'C',
          known: const [],
          from: DateTime(2025, 2),
        ),
        isEmpty,
      );
    });
  });

  group('Rapprochement', () {
    final d = DateTime(2025, 3, 10);

    test('une seule correspondance : proposée', () {
      final r = reviewBank(
        [_line('1', d, -1000)],
        [_candidate('a', DateTime(2025, 3, 8), -1000)],
      );
      expect(r.proposals.values.single.link.id, 'a');
      expect(r.todo, isEmpty);
    });

    test('dans le doute, rien n’est proposé', () {
      final two = [_candidate('a', d, -1000), _candidate('b', d, -1000)];
      expect(reviewBank([_line('1', d, -1000)], two).proposals, isEmpty);
      final same = reviewBank(
        [_line('1', d, -1000), _line('2', d, -1000)],
        [_candidate('a', d, -1000)],
      );
      expect(same.proposals, isEmpty);
      expect(same.todo, hasLength(2));
      // Le nom du fournisseur lève le doute.
      final named = reviewBank(
        [_line('1', d, -1000, label: 'PRLV GARNIER SARL')],
        [
          _candidate('a', d, -1000, title: 'Garnier'),
          _candidate('b', d, -1000, title: 'Lambert'),
        ],
      );
      expect(named.proposals.values.single.link.id, 'a');
    });

    test('trop loin, ou autre montant : à voir', () {
      final r = reviewBank(
        [_line('1', d, -1000)],
        [
          _candidate('a', DateTime(2025, 3, 20), -1000),
          _candidate('b', d, -1001),
        ],
      );
      expect(r.proposals, isEmpty);
    });

    test('ligne reliée : suivie, puis signalée si la saisie change', () {
      const link = (kind: BankLinkKind.depense, id: 'a');
      final line = _line('1', d, -1000, links: const [link]);
      expect(
        reviewBank([line], [_candidate('a', d, -1000)]).linked,
        hasLength(1),
      );
      expect(
        reviewBank([line], [_candidate('a', d, -900)]).broken,
        hasLength(1),
      );
      expect(reviewBank([line], const []).broken, hasLength(1));
    });

    test('saisi mais absent du relevé', () {
      final r = reviewBank(
        [
          _line('1', DateTime(2025, 3), -100),
          _line('2', DateTime(2025, 3, 31), -200),
        ],
        [
          _candidate('oubli', d, -777),
          // Trop récent : sur le prochain relevé, peut-être.
          _candidate('fin', DateTime(2025, 3, 29), -888),
          _candidate('avant', DateTime(2025, 2), -999),
        ],
      );
      expect(r.missing.map((c) => c.link.id), ['oubli']);
    });

    test('opérations de la société : dépenses, loyers, prêt, apports', () {
      final s = sciSources();
      final all = bankCandidates(s);
      int count(BankLinkKind k) => all.where((c) => c.link.kind == k).length;
      expect(count(BankLinkKind.loyer), 24);
      expect(count(BankLinkKind.ecriture), 3);
      expect(count(BankLinkKind.depense), 9);
      final draw = all.firstWhere((c) => c.link.id == 'deblocage');
      expect(draw.cents, 9000000);
      expect(all.firstWhere((c) => c.link.id == 'o1').cents, -570000);
    });

    test('la clôture avertit, sans bloquer', () {
      final base = sciSources();
      final s = LedgerSources(
        company: base.company,
        book: base.book,
        today: base.today,
        buildings: base.buildings,
        lots: base.lots,
        expenses: base.expenses,
        leases: base.leases,
        payments: base.payments,
        loans: base.loans,
        operations: base.operations,
        manual: base.manual,
        assets: base.assets,
        closings: base.closings,
        bankLines: [_line('x', DateTime(2025, 6, 1), -4321)],
      );
      final i = closingChecks(
        s,
        buildLedger(s),
        2025,
      ).singleWhere((i) => i.id.startsWith('releve-lignes:'));
      expect(i.blocking, isFalse);
    });

    test('solde de fin d’année : seulement si le relevé va au-delà', () {
      final end = DateTime(2025, 12, 31);
      final a = _line('1', DateTime(2025, 12, 20), -100, balance: 5000);
      expect(statementBalance([a], end), isNull);
      final b = _line('2', DateTime(2026, 1, 3), -100, balance: 4900);
      expect(statementBalance([a, b], end), 5000);
    });

    test('fournisseur déduit du libellé', () {
      expect(
        supplierFromLabel('PRLV SEPA GARNIER ET FILS 00123456', const []),
        'GARNIER ET FILS',
      );
      expect(
        supplierFromLabel('CARTE 12/03 LAMBERT LYON', const ['Lambert']),
        'Lambert',
      );
    });
  });

  group('Lecture des tickets', () {
    final today = DateTime(2026, 6, 30);

    test('ticket de caisse', () {
      final r = readReceipt('''
BRICO DU FOREZ
12 rue des Lilas 42000
Tel 04 00 00 00 01
Peinture blanche   2 x 15,00   30,00
Rouleau                         4,50
SOUS TOTAL                     34,50
TOTAL TTC                      34,50 EUR
dont TVA 20,00 %                5,75
CB                             34,50
14/03/2026 10:42
''', today: today);
      expect(r.supplier, 'BRICO DU FOREZ');
      expect(r.totalCents, 3450);
      expect(r.date, DateTime(2026, 3, 14));
    });

    test('facture : TTC, date de facture et numéro', () {
      final r = readReceipt('''
FACTURE N° F-2026-081
Garnier Plomberie
Date d'échéance : 30/04/2026
Date de facture : 2 avril 2026
Total HT 1 000,00 TVA 100,00
Net à payer
1 100,00 €
''', today: today);
      expect(r.supplier, 'Garnier Plomberie');
      expect(r.totalCents, 110000);
      expect(r.date, DateTime(2026, 4, 2));
      expect(r.number, 'F-2026-081');
    });

    test('fournisseur connu reconnu, date future écartée', () {
      final r = readReceipt(
        'xx\nMerci de votre visite chez GARNIER\n01/01/2031\nTOTAL 12, 50',
        known: const ['Garnier'],
        today: today,
      );
      expect(r.supplier, 'Garnier');
      expect(r.date, isNull);
      expect(r.totalCents, 1250);
    });

    test('texte illisible : rien n’est inventé', () {
      expect(readReceipt('~~ 12 |', today: today).isEmpty, isTrue);
    });
  });

  test('une dépense payée par une personne n’est pas attendue au relevé', () {
    final s = sciSources();
    final e = s.expenses.first.copyWith(
      payer: PayerKind.personne,
      payerName: 'Alex Martin',
    );
    final other = s.copyWith(expenses: [e]);
    expect(
      bankCandidates(other).where((c) => c.link.kind == BankLinkKind.depense),
      isEmpty,
    );
  });
}
