import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/modules.dart';
import 'home_page.dart';

final accueilModule = AppModule(
  id: 'accueil',
  label: 'Accueil',
  icon: Icons.space_dashboard_outlined,
  selectedIcon: Icons.space_dashboard,
  path: '/',
  mobilePrimary: true,
  routes: [GoRoute(path: '/', builder: (_, _) => const HomePage())],
);
