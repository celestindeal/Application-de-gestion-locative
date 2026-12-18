/// Trimestre de l'indice de référence des loyers (IRL) publié par l'INSEE.
class IrlQuarter implements Comparable<IrlQuarter> {
  const IrlQuarter(this.year, this.quarter)
    : assert(quarter >= 1 && quarter <= 4);

  final int year;

  /// 1 à 4.
  final int quarter;

  /// Jours du mois de publication entre lesquels l'INSEE publie l'indice
  /// d'un trimestre (vers le milieu du mois qui suit la fin du trimestre).
  static const earliestPublicationDay = 10;
  static const latestPublicationDay = 20;

  /// « 1er trimestre 2026 », « 3e trimestre 2026 ».
  String get label => '${quarter == 1 ? '1er' : '${quarter}e'} trimestre $year';

  @override
  String toString() => label;

  int get _index => year * 4 + quarter - 1;

  IrlQuarter get previous =>
      quarter == 1 ? IrlQuarter(year - 1, 4) : IrlQuarter(year, quarter - 1);

  /// Date de publication, en supposant le jour [day] du mois qui suit le
  /// trimestre (janvier de l'année suivante pour le 4e).
  DateTime publishedOn({int day = latestPublicationDay}) =>
      DateTime(year, quarter * 3 + 1, day);

  /// Dernier trimestre publié au jour [at], la publication ayant lieu le
  /// jour [day] du mois.
  static IrlQuarter latestPublished(
    DateTime at, {
    int day = latestPublicationDay,
  }) {
    final d = DateTime(at.year, at.month, at.day);
    // Trimestre en cours, puis on remonte jusqu'au premier publié.
    var q = IrlQuarter(d.year, (d.month - 1) ~/ 3 + 1);
    while (q.publishedOn(day: day).isAfter(d)) {
      q = q.previous;
    }
    return q;
  }

  /// Lit « 2e trimestre 2026 », « T2 2026 », « 2ème trim. 2026 »,
  /// « 1er trimestre 2026 »… (null si illisible).
  static IrlQuarter? parse(String raw) {
    final t = raw.toLowerCase();
    final year = RegExp(r'(19|20)\d{2}').firstMatch(t);
    if (year == null) return null;
    final rest = t.replaceFirst(year.group(0)!, ' ');
    final m =
        RegExp(r'\bt\s*([1-4])\b').firstMatch(rest) ??
        RegExp(r'\b([1-4])\s*(?:er|re|e|è|ème|eme)?\s*trim').firstMatch(rest) ??
        RegExp(
          r'\b(premier|deuxième|deuxieme|second|troisième|troisieme|quatrième|quatrieme)\b',
        ).firstMatch(rest);
    if (m == null) return null;
    final g = m.group(1)!;
    final q =
        int.tryParse(g) ??
        switch (g) {
          'premier' => 1,
          'deuxième' || 'deuxieme' || 'second' => 2,
          'troisième' || 'troisieme' => 3,
          _ => 4,
        };
    return IrlQuarter(int.parse(year.group(0)!), q);
  }

  @override
  int compareTo(IrlQuarter other) => _index.compareTo(other._index);

  bool operator <(IrlQuarter o) => _index < o._index;
  bool operator >(IrlQuarter o) => _index > o._index;

  @override
  bool operator ==(Object other) =>
      other is IrlQuarter && other._index == _index;

  @override
  int get hashCode => _index;
}
