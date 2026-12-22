import 'package:go_router/go_router.dart';

import '../../app/modules.dart';
import '../../core/ui/app_icons.dart';
import 'home_page.dart';

final accueilModule = AppModule(
  id: 'accueil',
  label: 'Accueil',
  icon: AppIcons.home,
  path: '/',
  mobilePrimary: true,
  routes: [GoRoute(path: '/', builder: (_, _) => const HomePage())],
);
