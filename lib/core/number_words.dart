/// Nombres et montants en toutes lettres, en français (orthographe
/// traditionnelle : « deux cent mille », « quatre-vingts », « vingt et un »).
abstract final class NumberWords {
  static const _units = [
    'zéro',
    'un',
    'deux',
    'trois',
    'quatre',
    'cinq',
    'six',
    'sept',
    'huit',
    'neuf',
    'dix',
    'onze',
    'douze',
    'treize',
    'quatorze',
    'quinze',
    'seize',
  ];
  static const _tens = ['', '', 'vingt', 'trente', 'quarante', 'cinquante'];

  /// 0 à 99. [plural] : « quatre-vingts » s'il termine le nombre.
  static String _below100(int n, {bool plural = true}) {
    if (n <= 16) return _units[n];
    if (n < 20) return 'dix-${_units[n - 10]}';
    if (n < 70) {
      final t = n ~/ 10, u = n % 10;
      final ten = t == 6 ? 'soixante' : _tens[t];
      if (u == 0) return ten;
      if (u == 1) return '$ten et un';
      return '$ten-${_units[u]}';
    }
    if (n < 80) {
      return n == 71 ? 'soixante et onze' : 'soixante-${_below100(n - 60)}';
    }
    if (n == 80) return plural ? 'quatre-vingts' : 'quatre-vingt';
    return 'quatre-vingt-${_below100(n - 80)}';
  }

  /// 1 à 999. [plural] : « cents », « quatre-vingts » permis (le groupe
  /// termine le nombre ou précède « millions », « milliards »).
  static String _below1000(int n, {required bool plural}) {
    final h = n ~/ 100, r = n % 100;
    return [
      if (h == 1) 'cent',
      if (h > 1) '${_units[h]} ${r == 0 && plural ? 'cents' : 'cent'}',
      if (r > 0) _below100(r, plural: plural),
    ].join(' ');
  }

  /// Entier positif en lettres : 250000 → « deux cent cinquante mille ».
  static String integer(int n) {
    if (n < 0) return 'moins ${integer(-n)}';
    if (n == 0) return 'zéro';
    final billions = n ~/ 1000000000;
    final millions = (n ~/ 1000000) % 1000;
    final thousands = (n ~/ 1000) % 1000;
    final rest = n % 1000;
    return [
      if (billions > 0)
        '${integer(billions)} milliard${billions > 1 ? 's' : ''}',
      if (millions > 0)
        '${_below1000(millions, plural: true)} million${millions > 1 ? 's' : ''}',
      if (thousands == 1) 'mille',
      if (thousands > 1) '${_below1000(thousands, plural: false)} mille',
      if (rest > 0) _below1000(rest, plural: true),
    ].join(' ');
  }

  /// Montant en centimes : « deux cent cinquante mille euros »,
  /// « un million d’euros », « dix euros et cinquante centimes ».
  static String euros(int cents) {
    final e = cents ~/ 100, c = cents % 100;
    final words = integer(e);
    final unit = e % 1000000 == 0 && e > 0
        ? ' d’euros'
        : (e > 1 ? ' euros' : ' euro');
    final main = '$words$unit';
    if (c == 0) return main;
    return '$main et ${integer(c)} centime${c > 1 ? 's' : ''}';
  }
}
