import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/ui/ui.dart';
import 'modules.dart';
import 'shell.dart';

/// Toutes les routes de l'application : une branche de navigation par
/// module déclaré dans [appModules].
/// Navigateur racine (boîtes de dialogue hors d'un écran, ex. envoi de
/// mail en version de test).
final rootNavigatorKey = GlobalKey<NavigatorState>();

final appRouter = GoRouter(
  navigatorKey: rootNavigatorKey,
  initialLocation: '/',
  redirect: (context, state) {
    // Anciennes adresses (avant la refonte) : marque-pages, liens.
    final path = state.uri.path;
    if (path == '/biens') return '/patrimoine';
    if (path.startsWith('/biens/')) return '/lots/${path.substring(7)}';
    if (path == '/locataires' || path == '/quittances') {
      return '/location?onglet=${path.substring(1)}';
    }
    if (path.startsWith('/locataires/')) return '/location$path';
    // Le module Charges est devenu Dépenses (mêmes identifiants).
    if (path == '/charges' || path.startsWith('/charges/')) {
      return state.uri
          .replace(path: '/depenses${path.substring(8)}')
          .toString();
    }
    // Le carnet de la prospection a rejoint les notes de toute l'application.
    if (path == '/prospection' &&
        state.uri.queryParameters['onglet'] == 'carnet') {
      return '/taches?onglet=notes';
    }
    // Le menu Acquisitions est fondu dans les projets de Prospection.
    if (path == '/acquisitions') return '/prospection';
    if (path.startsWith('/acquisitions/')) {
      return '/prospection/achats/${path.substring(14)}';
    }
    return null;
  },
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) => AppShell(shell: shell),
      branches: [
        for (final m in appModules) StatefulShellBranch(routes: m.routes),
      ],
    ),
  ],
  errorBuilder: (context, state) => PageScaffold(
    title: 'Page introuvable',
    breadcrumbs: const [('Accueil', '/')],
    body: EmptyState(
      icon: AppIcons.notFound,
      title: 'Cette adresse n’existe pas',
      message: '${state.uri}',
    ),
  ),
);
