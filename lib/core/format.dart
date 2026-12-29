import 'package:intl/intl.dart';

/// Les montants sont stockés en centimes (int) pour éviter les erreurs
/// d'arrondi des nombres flottants — indispensable pour la future comptabilité.
abstract final class Money {
  static final _fmt = NumberFormat.currency(locale: 'fr_FR', symbol: '€');
  static final _plain = NumberFormat('#,##0.00', 'fr_FR');

  /// 65050 -> "650,50 €"
  static String format(int cents) => _fmt.format(cents / 100);

  /// 65050 -> "650,50" (pour pré-remplir un champ de saisie)
  static String toInput(int cents) =>
      _plain.format(cents / 100).replaceAll(' ', '').replaceAll(' ', '');

  /// "650,50" / "650.5" / "1 200" -> centimes. Renvoie null si invalide.
  static int? parse(String? input) {
    if (input == null) return null;
    final cleaned = input
        .replaceAll(RegExp(r'[\s  €]'), '')
        .replaceAll(',', '.');
    if (cleaned.isEmpty) return null;
    final value = double.tryParse(cleaned);
    if (value == null || value < 0) return null;
    return (value * 100).round();
  }
}

abstract final class Dates {
  static final _day = DateFormat('dd/MM/yyyy', 'fr_FR');
  static final _monthYear = DateFormat('MMMM yyyy', 'fr_FR');
  static final _long = DateFormat('d MMMM yyyy', 'fr_FR');

  static final _weekday = DateFormat('EEEE d MMMM yyyy', 'fr_FR');
  static final _short = DateFormat('dd/MM', 'fr_FR');

  static String day(DateTime d) => _day.format(d);

  /// "22/12"
  static String dayMonth(DateTime d) => _short.format(d);

  /// "Mardi 22 décembre 2026"
  static String weekday(DateTime d) {
    final s = _weekday.format(d);
    return s[0].toUpperCase() + s.substring(1);
  }

  static String long(DateTime d) => _long.format(d);

  /// "novembre 2026"
  static String monthYear(int year, int month) =>
      _monthYear.format(DateTime(year, month));

  /// "Novembre 2026"
  static String monthYearCapitalized(int year, int month) {
    final s = monthYear(year, month);
    return s[0].toUpperCase() + s.substring(1);
  }

  static DateTime firstDayOfMonth(int year, int month) => DateTime(year, month);
  static DateTime lastDayOfMonth(int year, int month) =>
      DateTime(year, month + 1, 0);

  /// Nombre de jours du [from] au [to], les deux inclus. Calculé en UTC : une
  /// journée locale peut durer 23 h au changement d'heure (fin mars).
  static int daysInclusive(DateTime from, DateTime to) =>
      DateTime.utc(
        to.year,
        to.month,
        to.day,
      ).difference(DateTime.utc(from.year, from.month, from.day)).inDays +
      1;

  static DateTime? tryParseIso(Object? value) =>
      value is String ? DateTime.tryParse(value) : null;

  /// Date sans heure, au format ISO "2026-11-17".
  static String isoDate(DateTime d) => DateFormat('yyyy-MM-dd').format(d);
}

abstract final class Pct {
  /// 0.0789 -> "7,9 %" (ratio).
  static String ratio(double? r, {int digits = 1}) => r == null || r.isNaN
      ? '—'
      : '${(r * 100).toStringAsFixed(digits).replaceAll('.', ',')} %';

  /// 3.5 -> "3,5" (pour pré-remplir un champ de saisie d'un taux en %).
  static String toInput(double v) {
    final s = v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();
    return s.replaceAll('.', ',');
  }

  /// "3,5" -> 3.5 ; null si invalide.
  static double? parse(String? input) {
    if (input == null) return null;
    final c = input.replaceAll(RegExp(r'[\s %]'), '').replaceAll(',', '.');
    return c.isEmpty ? null : double.tryParse(c);
  }
}

/// Durée en années et mois : 198 -> "16 ans et 6 mois".
String durationText(int months) {
  final (years, rest) = (months ~/ 12, months % 12);
  return [
    if (years > 0) '$years an${years > 1 ? 's' : ''}',
    if (rest > 0 || years == 0) '$rest mois',
  ].join(' et ');
}

/// Montant sans centimes : 1234567 -> "12 346 €".
String moneyShort(int cents) => NumberFormat.currency(
  locale: 'fr_FR',
  symbol: '€',
  decimalDigits: 0,
).format(cents / 100);
