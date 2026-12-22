import '../../../core/format.dart';
import '../../depenses/logic/text_match.dart';
import '../../depenses/models/expense.dart';
import '../../financement/loan_tracking.dart';
import '../../financement/models/loan_operation.dart';
import '../models/bank_line.dart';
import '../models/journal_entry.dart';
import 'ledger_build.dart';

/// Opération de l'application qui passe par la banque.
class BankCandidate {
  const BankCandidate({
    required this.link,
    required this.title,
    required this.date,
    required this.cents,
    required this.route,
    this.unpaid = false,
    this.installment,
  });
  final BankLink link;
  final String title;
  final DateTime date;

  /// Positif : argent reçu.
  final int cents;
  final String route;

  /// Dépense saisie mais pas encore notée payée.
  final bool unpaid;

  /// Échéance prévue, pas encore notée : elle sera créée si on l'accepte.
  final LoanOperation? installment;
}

/// Écart de jours accepté entre la saisie et le relevé, pour proposer seul.
const bankMatchDays = 7;

/// Tout ce qui devrait figurer sur le relevé de l'entité.
List<BankCandidate> bankCandidates(LedgerSources s) {
  final company = s.company.id;
  final buildings = {
    for (final b in s.buildings)
      if (b.companyId == company) b.id,
  };
  final lots = {
    for (final p in s.lots)
      if (buildings.contains(p.buildingId)) p.id: p,
  };
  bool since(DateTime d) => !d.isBefore(s.book.startDate);
  final out = <BankCandidate>[];
  for (final e in s.expenses) {
    if (e.companyId != company || e.isCancelled || e.totalCents == 0) continue;
    final unpaid = e.paymentDate == null;
    if (!since(e.effectiveDate)) continue;
    if (unpaid ? e.isLocked : e.payer != PayerKind.entite) continue;
    out.add(
      BankCandidate(
        link: (kind: BankLinkKind.depense, id: e.id),
        title: e.title,
        date: e.effectiveDate,
        cents: -e.totalCents,
        route: '/depenses/${e.id}',
        unpaid: unpaid,
      ),
    );
  }
  for (final p in s.payments) {
    final lot = lots[p.propertyId];
    if (lot == null || p.paidCents <= 0 || !since(p.paymentDate)) continue;
    out.add(
      BankCandidate(
        link: (kind: BankLinkKind.loyer, id: p.id),
        title: 'Loyer ${lot.name} · ${Dates.monthYear(p.year, p.month)}',
        date: p.paymentDate,
        cents: p.paidCents,
        route: '/location?onglet=loyers',
      ),
    );
  }
  for (final l in s.leases) {
    final lot = lots[l.propertyId];
    final on = l.depositReceivedOn;
    if (lot == null || on == null || l.depositCents <= 0 || !since(on)) {
      continue;
    }
    out.add(
      BankCandidate(
        link: (kind: BankLinkKind.depot, id: l.id),
        title: 'Dépôt de garantie ${lot.name}',
        date: on,
        cents: l.depositCents,
        route: '/lots/${lot.id}',
      ),
    );
  }
  for (final loan in s.loans) {
    if (!belongs(loan, s)) continue;
    final operations = [
      for (final o in s.operations)
        if (o.loanId == loan.id) o,
    ];
    for (final o in operations) {
      if (!since(o.date)) continue;
      out.add(
        BankCandidate(
          link: (kind: BankLinkKind.echeance, id: o.id),
          title: '${o.kind.label} ${loan.label}',
          date: o.date,
          cents: o.isDrawdown ? o.principalCents : -o.paidCents,
          route: '/emprunts/${loan.id}',
        ),
      );
    }
    for (final o in pendingInstallments(
      loan,
      operations,
      from: s.book.startDate,
      until: s.today,
    )) {
      out.add(
        BankCandidate(
          link: (kind: BankLinkKind.echeance, id: o.id),
          title: 'Échéance prévue ${loan.label}',
          date: o.date,
          cents: -o.paidCents,
          route: '/emprunts/${loan.id}',
          installment: o,
        ),
      );
    }
  }
  // Écritures manuelles : ce qu'elles font bouger sur le compte.
  final treasury = treasuryAccount(s);
  for (final e in [...s.manual, ...activeEntries(s.validated)]) {
    if (e.companyId != company || e.origin != EntryOrigin.manuelle) continue;
    final cents = e.lines
        .where((l) => l.account == treasury)
        .fold<int>(0, (t, l) => t + l.balanceCents);
    if (cents == 0) continue;
    out.add(
      BankCandidate(
        // L'identifiant change à la validation, pas l'origine.
        link: (kind: BankLinkKind.ecriture, id: e.originId),
        title: e.label,
        date: e.date,
        cents: cents,
        route: '/comptabilite/$company?onglet=ecritures',
      ),
    );
  }
  return out;
}

int _gap(DateTime a, DateTime b) => (Dates.daysInclusive(a, b) - 1).abs();

/// État d'un relevé face à l'application.
class BankReview {
  const BankReview({
    required this.todo,
    required this.proposals,
    required this.linked,
    required this.broken,
    required this.missing,
  });

  /// Lignes sans correspondance.
  final List<BankLine> todo;

  /// Correspondances sûres à confirmer.
  final Map<BankLine, BankCandidate> proposals;

  /// Lignes rapprochées, avec leurs éléments.
  final Map<BankLine, List<BankCandidate>> linked;

  /// Lignes dont un élément a été modifié ou supprimé depuis.
  final List<BankLine> broken;

  /// Saisi dans l'application mais absent du relevé, sur la période couverte.
  final List<BankCandidate> missing;

  int get openCount => todo.length + proposals.length + broken.length;
}

/// Compare les lignes aux opérations. Une proposition n'est faite que si un
/// seul élément convient ; dans le doute, c'est à l'utilisateur de choisir.
BankReview reviewBank(List<BankLine> lines, List<BankCandidate> candidates) {
  final byLink = {for (final c in candidates) c.link: c};
  final used = {
    for (final l in lines)
      if (!l.isIgnored) ...l.links,
  };
  final linked = <BankLine, List<BankCandidate>>{};
  final broken = <BankLine>[];
  final open = <BankLine>[];
  for (final l in lines) {
    if (l.isIgnored) continue;
    if (l.links.isEmpty) {
      open.add(l);
      continue;
    }
    final found = [for (final x in l.links) ?byLink[x]];
    final ok =
        found.length == l.links.length &&
        found.every((c) => !c.unpaid && c.installment == null) &&
        found.fold(0, (t, c) => t + c.cents) == l.amountCents;
    ok ? linked[l] = found : broken.add(l);
  }
  final free = [
    for (final c in candidates)
      if (!used.contains(c.link)) c,
  ];
  bool fits(BankLine l, BankCandidate c) =>
      c.cents == l.amountCents &&
      _gap(l.date, c.date) <= (c.unpaid ? 60 : bankMatchDays);
  final proposals = <BankLine, BankCandidate>{};
  final todo = <BankLine>[];
  for (final l in open) {
    var fit = free.where((c) => fits(l, c)).toList();
    if (fit.length > 1) {
      final named = fit.where((c) => _mentions(l.label, c.title)).toList();
      if (named.length == 1) fit = named;
    }
    // Deux lignes pour le même élément : le choix revient à l'utilisateur.
    final c = fit.length == 1 ? fit.single : null;
    final alone = c != null && open.where((o) => fits(o, c)).length == 1;
    if (c == null ||
        !(alone || _mentions(l.label, c.title)) ||
        proposals.values.any((x) => x.link == c.link)) {
      todo.add(l);
    } else {
      proposals[l] = c;
    }
  }
  final proposed = {for (final c in proposals.values) c.link};
  final missing = <BankCandidate>[];
  if (lines.isNotEmpty) {
    final dates = [for (final l in lines) l.date]..sort();
    // Les derniers jours peuvent arriver sur le relevé suivant.
    final last = dates.last;
    final until = DateTime(last.year, last.month, last.day - bankMatchDays);
    for (final c in free) {
      if (c.unpaid || c.installment != null || proposed.contains(c.link)) {
        continue;
      }
      if (c.date.isBefore(dates.first) || c.date.isAfter(until)) continue;
      missing.add(c);
    }
    missing.sort((a, b) => a.date.compareTo(b.date));
  }
  return BankReview(
    todo: todo,
    proposals: proposals,
    linked: linked,
    broken: broken,
    missing: missing,
  );
}

/// Un mot significatif du titre se retrouve dans le libellé de la banque.
bool _mentions(String label, String title) {
  final text = ' ${normalizeText(label)} ';
  return normalizeText(title)
      .split(' ')
      .any((w) => w.length >= 4 && text.contains(' $w'));
}

/// Fournisseur probable d'un libellé bancaire : sans le type d'opération, les
/// dates ni les références.
String supplierFromLabel(String label, Iterable<String> known) {
  final text = ' ${normalizeText(label)} ';
  for (final k in known) {
    final n = normalizeText(k);
    if (n.length >= 4 && text.contains(' $n ')) return k;
  }
  return label
      .replaceAll(
        RegExp(
          r'\b(prlv|prelevement|prélèvement|sepa|vir(ement)?|inst(antane)?|'
          r'paiement|achat|carte|cb|facture|fact|ref|recu|reçu|emis|émis|par|'
          r'du|de|en faveur|x\d{3,4})\b\*?',
          caseSensitive: false,
        ),
        ' ',
      )
      .replaceAll(RegExp(r'\b\d{1,2}[/.]\d{1,2}([/.]\d{2,4})?\b'), ' ')
      .replaceAll(RegExp(r'\b\w*\d{4,}\w*\b'), ' ')
      .replaceAll(RegExp(r'[*:;/]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// Solde du compte au soir du [day], si le relevé va jusque-là. Plusieurs
/// comptes : leurs soldes s'ajoutent.
int? statementBalance(Iterable<BankLine> lines, DateTime day) {
  final byAccount = <String, List<BankLine>>{};
  for (final l in lines) {
    (byAccount[l.account] ??= []).add(l);
  }
  if (byAccount.isEmpty) return null;
  var total = 0;
  for (final l in byAccount.values) {
    // Sans opération plus tardive, le relevé s'arrête peut-être avant.
    if (!l.any((x) => x.date.isAfter(day))) return null;
    final before = l.where((x) => !x.date.isAfter(day)).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    final balance = before.lastOrNull?.balanceCents;
    if (balance == null) return null;
    total += balance;
  }
  return total;
}
