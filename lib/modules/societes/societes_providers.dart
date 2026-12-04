import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import 'models/company.dart';

final companyRepositoryProvider = typedRepository(companyType);

/// Sociétés, le nom propre en premier puis par ordre alphabétique.
final companiesProvider = StreamProvider<List<Company>>(
  (ref) => ref
      .watch(companyRepositoryProvider)
      .watchAll()
      .map(
        (l) => l
          ..sort((a, b) {
            if (a.isPersonal != b.isPersonal) return a.isPersonal ? -1 : 1;
            return a.name.toLowerCase().compareTo(b.name.toLowerCase());
          }),
      ),
);

/// Périmètre affiché : une société, ou toutes (null). Choisi dans la barre
/// de navigation, il filtre le patrimoine, les loyers et les quittances.
class ScopeNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String? companyId) => state = companyId;
}

final scopeProvider = NotifierProvider<ScopeNotifier, String?>(
  ScopeNotifier.new,
);

/// La société sélectionnée (null = toutes).
final scopedCompanyProvider = Provider<Company?>((ref) {
  final id = ref.watch(scopeProvider);
  if (id == null) return null;
  final companies = ref.watch(companiesProvider).value ?? const <Company>[];
  return companies.where((c) => c.id == id).firstOrNull;
});
