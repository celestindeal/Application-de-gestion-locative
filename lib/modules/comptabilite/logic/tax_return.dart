import '../../../domain/compta/accounts.dart';
import '../../../domain/compta/lmnp_tax.dart' show stockTotal;
import '../../../domain/compta/tax_forms.dart';
import '../models/journal_entry.dart';
import 'fiscal_build.dart';
import 'ledger_build.dart';
import 'ledger_reports.dart';

/// Une case remplie, avec les comptes qui la composent.
class FilledBox {
  const FilledBox(this.box, this.cents, this.accounts);
  final TaxBox box;
  final int cents;
  final List<AccountBalance> accounts;
}

class TaxReturn {
  const TaxReturn({
    required this.forms,
    required this.boxes,
    required this.unplaced,
    required this.values,
  });
  final TaxForms forms;
  final List<FilledBox> boxes;

  /// Comptes soldés dans aucune case : à placer à la main.
  final List<AccountBalance> unplaced;
  final Map<String, int> values;

  int operator [](String key) => values[key] ?? 0;
}

/// Liasse préparatoire (LMNP ou SCI à l'IS) : chaque case vient des comptes ou du calcul
/// fiscal, jamais d'une saisie.
TaxReturn buildTaxReturn(
  LedgerSources s,
  List<JournalEntry> entries,
  int year, {
  FiscalYear? lmnp,
  SciYear? sci,
}) {
  final balances = trialBalance(entries).where((b) => b.balanceCents != 0);
  final values = <String, int>{};
  final from = <String, List<AccountBalance>>{};
  final placed = <String>{};
  void put(
    String key,
    bool Function(String account) match, {
    int sign = 1,
    bool Function(int cents)? when,
  }) {
    for (final b in balances) {
      if (!match(b.account) || !(when?.call(b.balanceCents) ?? true)) continue;
      values[key] = (values[key] ?? 0) + sign * b.balanceCents;
      (from[key] ??= []).add(b);
      placed.add(b.account);
    }
  }

  bool Function(String) starts(List<String> p) =>
      (a) => p.any(a.startsWith);
  bool debit(int c) => c > 0;
  bool credit(int c) => c < 0;
  int v(String k) => values[k] ?? 0;
  void set(String k, int cents) => values[k] = cents;
  int positive(int c) => c < 0 ? 0 : c;

  // Bilan.
  put('brut', starts(['21', '23']));
  put('amortissements', starts(['28']), sign: -1);
  put('clients', starts(['411', '418']), when: debit);
  put('creances', starts(['401', '404', '44', '467']), when: debit);
  put('banque', starts(['512']), when: debit);
  put('chargesAvance', starts(['486']));
  set('immoTotal', v('brut'));
  set('immoAmort', v('amortissements'));
  set(
    'circulant',
    v('clients') + v('creances') + v('banque') + v('chargesAvance'),
  );
  set('actifBrut', v('immoTotal') + v('circulant'));
  set('actifAmort', v('immoAmort'));
  if (sci == null) {
    put('capital', starts(['101', '108', '11', '12']), sign: -1);
  } else {
    // Un résultat pas encore affecté n'a pas de case : il est signalé.
    put('capital', starts(['101']), sign: -1);
    put('reserves', starts(['106']), sign: -1);
    put('report', starts(['11']), sign: -1);
    put('associes', starts(['455']), sign: -1, when: credit);
    put('autresDettes', starts(['457']), sign: -1, when: credit);
  }
  put('emprunts', starts(['16']), sign: -1);
  put('emprunts', starts(['512']), sign: -1, when: credit);
  put('fournisseurs', starts(['401', '404', '408']), sign: -1, when: credit);
  put('dettesFiscales', starts(['44']), sign: -1, when: credit);
  put('autresDettes', starts(['411', '418', '467']), sign: -1, when: credit);
  put('produitsAvance', starts(['487']), sign: -1);

  // Résultat.
  put('loyers', starts(['706']), sign: -1);
  put('externes', starts(['60', '61', '62']));
  put('impots', starts(['63']));
  put('cfe', starts(['635110']));
  put('dotations', starts(['68']));
  put('interets', starts(['66']));
  put('impotSocietes', starts([Accounts.incomeTax]));
  put('exceptionnels', starts([Accounts.assetsSoldPrice]), sign: -1);
  put('chargesExcept', starts([Accounts.assetsSoldValue]));
  set('produits', v('loyers'));
  set('chargesTotal', v('externes') + v('impots') + v('dotations'));
  set('exploitation', v('produits') - v('chargesTotal'));
  set(
    'comptable',
    v('exploitation') +
        v('exceptionnels') -
        v('interets') -
        v('chargesExcept') -
        v('impotSocietes'),
  );
  set('resultat', v('comptable'));
  set('capitaux', v('capital') + v('reserves') + v('report') + v('resultat'));
  set(
    'dettes',
    v('emprunts') +
        v('fournisseurs') +
        v('dettesFiscales') +
        v('associes') +
        v('autresDettes') +
        v('produitsAvance'),
  );
  set('passif', v('capitaux') + v('dettes'));
  set(
    'dettesLongues',
    [for (final l in loanSplit(s, entries, year)) l.longCents]
        .fold(0, (t, c) => t + c),
  );

  // Résultat fiscal.
  set('benefice', positive(v('comptable')));
  set('perte', positive(-v('comptable')));
  if (lmnp?.result case final r?) {
    set('nonDeduits', r.newDeferredCents + r.lostCents);
    set('deductions', r.usedDeferredCents);
    set('beneficeAvant', positive(r.beforeDeficitsCents));
    set('deficitAvant', positive(-r.beforeDeficitsCents));
    set('deficitsUtilises', r.usedDeficitCents);
    set('beneficeFiscal', r.taxableCents);
    set('deficitFiscal', r.newDeficitCents);
    set('resultatFoyer.benefice', r.taxableCents);
    set('resultatFoyer.deficit', r.newDeficitCents);
  }
  if (sci != null) {
    final r = sci.result;
    set('impotsNonDeduits', v('impotSocietes'));
    set('reintegrations', sci.input.addedCents);
    set('deductions', sci.input.removedCents);
    set('beneficeAvant', positive(r.beforeDeficitsCents));
    set('deficitAvant', positive(-r.beforeDeficitsCents));
    set('deficitsUtilises', r.usedDeficitCents);
    set('beneficeFiscal', r.baseCents);
    set('deficitFiscal', r.newDeficitCents);
    final before = stockTotal(sci.input.deficits);
    set('deficits.debut', before);
    set('deficits.utilises', r.usedDeficitCents);
    set('deficits.reste', before - r.usedDeficitCents);
    set('deficits.annee', r.newDeficitCents);
    set('deficits.fin', stockTotal(r.deficits));
    set('is.reduit', r.reducedBaseCents);
    set('is.normal', (r.baseCents / 100).round() * 100 - r.reducedBaseCents);
    set('is.deficit', r.newDeficitCents);
    set('is.impot', r.taxCents);
    set('is.solde', sci.dueCents);
    set('is.crl', sci.rentTax.fold(0, (t, l) => t + l.taxCents));
  }

  // Mouvements des immobilisations.
  for (final (key, gross, contra) in const [
    ('terrains', ['211'], <String>[]),
    ('constructions', ['2131', '231'], ['28131']),
    ('agencements', ['2135'], ['28135']),
    ('autres', ['218'], ['2818']),
  ]) {
    for (final (name, prefixes, sign) in [
      (key, gross, 1),
      ('$key.amort', contra, -1),
    ]) {
      final m = _movements(entries, starts(prefixes), sign);
      final total = sign == 1 ? 'immo' : 'immo.amort';
      for (final (part, cents) in [
        ('debut', m.start),
        ('plus', m.plus),
        ('moins', m.minus),
        ('fin', m.start + m.plus - m.minus),
      ]) {
        set('$name.$part', cents);
        set('$total.$part', v('$total.$part') + cents);
      }
    }
  }
  set('acquisitions', v('immo.plus'));

  final forms = TaxForms.forFiscalYear(year);
  return TaxReturn(
    forms: forms,
    values: values,
    boxes: [
      for (final b in forms.boxes)
        if (!(sci == null ? _sciForms : _lmnpForms).contains(b.form))
          FilledBox(b, v(b.key), from[b.key] ?? const []),
    ],
    unplaced: [
      for (final b in balances)
        if (!placed.contains(b.account)) b,
    ],
  );
}

const _sciForms = {'2033-D', '2065-SD', '2572-SD'};
const _lmnpForms = {'2042-C-PRO'};

({int start, int plus, int minus}) _movements(
  List<JournalEntry> entries,
  bool Function(String) match,
  int sign,
) {
  var start = 0;
  var plus = 0;
  var minus = 0;
  for (final e in entries) {
    // Un passage de chantier à construction, dans la même case, s'annule.
    final net =
        sign *
        e.lines
            .where((l) => match(l.account))
            .fold<int>(0, (t, l) => t + l.balanceCents);
    if (e.origin == EntryOrigin.ouverture || e.origin == EntryOrigin.aNouveau) {
      start += net;
    } else if (e.origin == EntryOrigin.contrepassation) {
      // Une annulation retire le mouvement d'origine.
      net < 0 ? plus += net : minus -= net;
    } else {
      net > 0 ? plus += net : minus -= net;
    }
  }
  return (start: start, plus: plus, minus: minus);
}

/// Capital restant dû de chaque prêt, à moins et à plus d'un an.
List<({String label, int totalCents, int longCents})> loanSplit(
  LedgerSources s,
  List<JournalEntry> entries,
  int year,
) {
  final end = fiscalYearEnd(year, s.company.fiscalYearEndMonth);
  final next = fiscalYearEnd(year + 1, s.company.fiscalYearEndMonth);
  final loans = {for (final l in s.loans) l.id: l};
  return [
    for (final e in auxiliaryBalances(entries, Accounts.loan).entries)
      if (e.value.cents != 0)
        () {
          final total = -e.value.cents;
          final loan = loans[e.key];
          // Capital que le tableau de la banque prévoit de rendre en un an.
          final short = loan == null
              ? 0
              : loan.remainingAt(end) - loan.remainingAt(next);
          final long = total - short;
          return (
            label: e.value.label.isEmpty
                ? loan?.label ?? 'Emprunt'
                : e.value.label,
            totalCents: total,
            longCents: long < 0 ? 0 : long,
          );
        }(),
  ];
}

/// Argent réellement entré et sorti, par bien.
Map<String?, int> treasuryByPlace(List<JournalEntry> entries) {
  bool money(EntryLine l) =>
      l.account == Accounts.bank || l.account == Accounts.owner;
  final out = <String?, int>{};
  for (final e in entries) {
    if (e.origin == EntryOrigin.ouverture ||
        e.origin == EntryOrigin.aNouveau ||
        !e.lines.any(money)) {
      continue;
    }
    for (final l in e.lines) {
      if (money(l)) continue;
      out[l.buildingId] = (out[l.buildingId] ?? 0) - l.balanceCents;
    }
  }
  return out;
}
