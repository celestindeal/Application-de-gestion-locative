/// Texte comparable : minuscules, sans accents ni ponctuation, espaces
/// simples (y compris insécables).
String normalizeText(String s) {
  const from = 'àâäáãçéèêëíìîïñóòôöõúùûüýÿœæ';
  const to = 'aaaaaceeeeiiiinooooouuuuyyoa';
  final out = StringBuffer();
  for (final c in s.toLowerCase().split('')) {
    final i = from.indexOf(c);
    out.write(i < 0 ? c : to[i]);
  }
  return out.toString().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
}

/// Deux noms de fournisseur désignent probablement le même.
bool similarSupplier(String a, String b) {
  final x = normalizeText(a), y = normalizeText(b);
  if (x.isEmpty || y.isEmpty) return false;
  if (x == y) return true;
  final short = x.length < y.length ? x : y;
  final long = x.length < y.length ? y : x;
  if (short.length >= 4 && ' $long '.contains(' $short ')) return true;
  // Même nom écrit avec ou sans espace, ou une faute de frappe.
  final s = x.replaceAll(' ', ''), t = y.replaceAll(' ', '');
  if (s == t) return true;
  return s.length >= 6 && t.length >= 6 && _distance(s, t) <= 2;
}

int _distance(String a, String b) {
  var prev = List.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final row = [i, ...List.filled(b.length, 0)];
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      row[j] = [
        row[j - 1] + 1,
        prev[j] + 1,
        prev[j - 1] + cost,
      ].reduce((m, v) => v < m ? v : m);
    }
    prev = row;
  }
  return prev.last;
}
