import 'package:go_router/go_router.dart';

import '../../app/modules.dart';
import '../../core/ui/app_icons.dart';
import 'ui/tasks_page.dart';

/// Tâches et notes de toute l'application.
final tachesModule = AppModule(
  id: 'taches',
  label: 'Tâches et notes',
  shortLabel: 'Tâches',
  icon: AppIcons.tasks,
  path: '/taches',
  mobilePrimary: true,
  routes: [
    GoRoute(
      path: '/taches',
      builder: (_, s) => TasksPage(initialTab: s.uri.queryParameters['onglet']),
    ),
  ],
);
