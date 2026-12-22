import '../../../domain/compta/allocation.dart';
import '../../../domain/compta/depreciation.dart';
import '../models/fixed_asset.dart';
import 'ledger_build.dart';

/// Un composant proposé à la mise en service.
typedef ComponentDraft = ({
  String label,
  String account,
  int amountCents,
  int years,
});

int _rank(CapitalLine l) => switch (l.account) {
  '211500' => 0,
  '213100' => 1,
  '231000' => _isFee(l) ? 1 : 2,
  '213500' => 2,
  _ => 3,
};

/// Lignes rangées comme les composants : terrain, bâti, travaux, meubles.
List<CapitalLine> sortedForSplit(Iterable<CapitalLine> lines) =>
    lines.toList()..sort((a, b) => _rank(a) - _rank(b));

/// Répartition proposée : terrain au prix de l'acte et sa part des frais
/// d'achat, bâti par composants, travaux et meubles à leur montant réel.
List<ComponentDraft> proposeComponents(Iterable<CapitalLine> lines) {
  int sum(bool Function(CapitalLine) test) =>
      lines.where(test).fold(0, (t, l) => t + l.leftCents);
  final land = sum((l) => l.account == '211500');
  final fees = sum((l) => l.account == '231000' && _isFee(l));
  final price = sum((l) => l.account == '213100');
  final landFees = land > 0 && price > 0 && fees > 0
      ? allocate(fees, [land, price]).first
      : 0;
  final building = price + fees - landFees;
  final parts = building <= 0
      ? const <int>[]
      : allocate(building, [for (final c in componentDefaults) c.percent]);
  return [
    if (land + landFees != 0)
      (
        label: 'Terrain',
        account: '211500',
        amountCents: land + landFees,
        years: 0,
      ),
    for (final (i, p) in parts.indexed)
      (
        label: componentDefaults[i].label,
        account: componentDefaults[i].account,
        amountCents: p,
        years: componentDefaults[i].years,
      ),
    for (final l in sortedForSplit(lines))
      if (_rank(l) >= 2)
        (
          label: l.expense.label.isEmpty ? l.expense.title : l.expense.label,
          account: l.account == '231000' ? '213500' : l.account,
          amountCents: l.leftCents,
          years: defaultYears(l.account == '231000' ? '213500' : l.account),
        ),
  ];
}

bool _isFee(CapitalLine l) => l.line.category?.acquisition ?? false;

/// Relie chaque composant aux dépenses qui le financent, au centime. Null si
/// les totaux diffèrent ou si un composant ne peut pas être financé.
List<List<AssetSource>>? splitSources(
  List<CapitalLine> lines,
  List<int> amounts,
) {
  if (amounts.isEmpty ||
      amounts.any((a) => a <= 0) ||
      lines.fold(0, (t, l) => t + l.leftCents) !=
          amounts.fold(0, (t, a) => t + a)) {
    return null;
  }
  AssetSource source(CapitalLine l, int cents) =>
      AssetSource(expenseId: l.expense.id, line: l.index, amountCents: cents);
  final need = [...amounts];
  final out = [for (final _ in amounts) <AssetSource>[]];
  // Un avoir diminue le plus gros composant.
  for (final l in lines.where((l) => l.leftCents < 0)) {
    var big = 0;
    for (var i = 1; i < amounts.length; i++) {
      if (amounts[i] > amounts[big]) big = i;
    }
    out[big].add(source(l, l.leftCents));
    need[big] -= l.leftCents;
  }
  var i = 0;
  for (final l in lines.where((l) => l.leftCents > 0)) {
    var left = l.leftCents;
    while (left > 0) {
      while (need[i] == 0) {
        i++;
      }
      final take = left < need[i] ? left : need[i];
      out[i].add(source(l, take));
      need[i] -= take;
      left -= take;
    }
  }
  return out;
}
