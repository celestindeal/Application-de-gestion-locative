import '../../../core/format.dart';
import '../../../domain/compta/fiscal_rules.dart';
import '../models/expense.dart';

/// Questions de l'assistant « charge ou immobilisation », dans l'ordre.
enum CapitalAnswer {
  heavy(
    'Achat du logement, construction, agrandissement ou rénovation lourde',
    true,
  ),
  improvement(
    'La dépense prolonge la vie du bien ou ajoute un équipement qui '
    "n'existait pas",
    true,
  ),
  repair("Remplacement à l'identique ou réparation", false),
  initialEquipment("Équipement initial complet d'un logement", true),
  equipment('Meuble ou équipement isolé', null);

  const CapitalAnswer(this.label, this.capitalized);
  final String label;

  /// Null : dépend du prix de l'objet.
  final bool? capitalized;
}

/// Proposition de l'assistant : l'utilisateur garde toujours le choix.
class CapitalAdvice {
  const CapitalAdvice({
    required this.capitalized,
    required this.reason,
    this.warning,
  });
  final bool capitalized;
  final String reason;
  final String? warning;
}

/// [unitCents] : prix hors taxes d'un objet (pas du ticket), si connu.
/// Null si la réponse ne suffit pas à trancher.
CapitalAdvice? adviseCapital(
  CapitalAnswer answer, {
  int? unitCents,
  required DateTime date,
}) {
  final limit = FiscalRules.at(FiscalRules.smallEquipment, date).value;
  final over = unitCents != null && unitCents > limit;
  switch (answer) {
    case CapitalAnswer.equipment:
      if (unitCents == null) return null;
      return CapitalAdvice(
        capitalized: over,
        reason:
            '${answer.label}, ${Money.format(unitCents)} HT : '
            '${over ? 'au-dessus de' : 'dans la limite de'} '
            '${Money.format(limit)} HT',
      );
    case CapitalAnswer.repair:
      return CapitalAdvice(
        capitalized: false,
        reason: answer.label,
        warning: over
            ? "L'objet dépasse ${Money.format(limit)} HT : vous pouvez "
                  "choisir l'immobilisation."
            : null,
      );
    case CapitalAnswer.heavy ||
        CapitalAnswer.improvement ||
        CapitalAnswer.initialEquipment:
      return CapitalAdvice(capitalized: true, reason: answer.label);
  }
}

/// Décisions déjà prises pour la même catégorie, les plus récentes d'abord.
List<(Expense, CapitalDecision)> similarDecisions(
  Iterable<Expense> expenses, {
  required String exceptId,
  int max = 3,
}) {
  final all = [
    for (final e in expenses)
      if (e.id != exceptId && !e.isCancelled)
        for (final l in e.lines)
          if (l.decision != null) (e, l.decision!),
  ]..sort((a, b) => b.$2.date.compareTo(a.$2.date));
  return all.take(max).toList();
}
