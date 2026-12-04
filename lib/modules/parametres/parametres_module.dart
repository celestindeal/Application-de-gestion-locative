import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/modules.dart';
import 'ui/settings_page.dart';

final parametresModule = AppModule(
  id: 'parametres',
  label: 'Paramètres',
  icon: Icons.settings_outlined,
  selectedIcon: Icons.settings,
  path: '/parametres',
  section: NavSection.systeme,
  routes: [
    GoRoute(path: '/parametres', builder: (_, _) => const SettingsPage()),
  ],
);
