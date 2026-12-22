import 'package:go_router/go_router.dart';

import '../../app/modules.dart';
import '../../core/ui/app_icons.dart';
import 'ui/settings_page.dart';

final parametresModule = AppModule(
  id: 'parametres',
  label: 'Paramètres',
  icon: AppIcons.settings,
  path: '/parametres',
  section: NavSection.systeme,
  routes: [
    GoRoute(path: '/parametres', builder: (_, _) => const SettingsPage()),
  ],
);
