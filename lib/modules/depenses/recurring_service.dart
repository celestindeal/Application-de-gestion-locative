import '../../data/repository.dart';
import 'logic/recurring_due.dart';
import 'models/expense.dart';
import 'models/recurring_expense.dart';

/// Enregistre les échéances automatiques arrivées à leur date. À lancer après
/// une synchronisation réussie : sinon une dépense déjà corrigée sur un autre
/// appareil serait écrasée.
class RecurringService {
  RecurringService({
    required this.models,
    required this.expenses,
    required this.isClosed,
  });
  final Repository<RecurringExpense> models;
  final Repository<Expense> expenses;
  final Future<bool Function(String companyId, DateTime date)> Function()
  isClosed;

  bool _running = false;

  /// Nombre de dépenses enregistrées.
  Future<int> run(DateTime today) async {
    if (_running) return 0;
    _running = true;
    try {
      final automatic = (await models.getAll()).where((m) => m.automatic);
      if (automatic.isEmpty) return 0;
      final due = dueOccurrences(
        automatic,
        await expenses.getAll(),
        today: today,
        isClosed: await isClosed(),
      ).where((d) => d.hold.isEmpty).toList();
      for (final d in due) {
        await expenses.save(d.model.validatedExpenseFor(d.date));
      }
      return due.length;
    } finally {
      _running = false;
    }
  }
}
