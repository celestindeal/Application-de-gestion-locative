import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/env.dart';
import '../core/ui/tokens.dart';
import '../modules/societes/ui/scope_selector.dart';
import 'modules.dart';

/// Navigation adaptative : barre latérale à rubriques sur ordinateur,
/// barre du bas (+ « Plus ») sur iPhone.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  void _go(int index) =>
      shell.goBranch(index, initialLocation: index == shell.currentIndex);

  @override
  Widget build(BuildContext context) {
    if (context.isWide) {
      return Scaffold(
        body: Row(
          children: [
            _Sidebar(current: shell.currentIndex, onSelect: _go),
            const VerticalDivider(width: 1),
            Expanded(child: shell),
          ],
        ),
      );
    }
    return _MobileShell(shell: shell, onSelect: _go);
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.current, required this.onSelect});
  final int current;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    Widget entry(int index) {
      final m = appModules[index];
      final selected = index == current;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
        child: Material(
          color: selected ? scheme.secondaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => onSelect(index),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              child: Row(
                children: [
                  Icon(
                    selected ? m.selectedIcon : m.icon,
                    size: 20,
                    color: selected
                        ? scheme.onSecondaryContainer
                        : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    m.label,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: selected ? FontWeight.w600 : null,
                      color: selected
                          ? scheme.onSecondaryContainer
                          : scheme.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final children = <Widget>[];
    NavSection? section;
    final indexes = [
      for (var i = 0; i < appModules.length; i++)
        if (appModules[i].section != NavSection.systeme) i,
    ];
    for (final i in indexes) {
      final s = appModules[i].section;
      if (s != section) {
        section = s;
        if (s.label != null) {
          children.add(
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 18, 16, 6),
              child: Text(
                s.label!.toUpperCase(),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  letterSpacing: 1.1,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          );
        }
      }
      children.add(entry(i));
    }

    return SizedBox(
      width: 248,
      child: Material(
        color: scheme.surfaceContainerLow,
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 16, 12),
                child: Row(
                  children: [
                    Icon(Icons.apartment, size: 28, color: scheme.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Patrimoine',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (AppEnv.isTest)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.orange.shade700,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text(
                          'TEST',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: ScopeSelector(),
              ),
              const SizedBox(height: 8),
              Expanded(child: ListView(children: children)),
              const Divider(height: 1),
              const SizedBox(height: 6),
              for (var i = 0; i < appModules.length; i++)
                if (appModules[i].section == NavSection.systeme) entry(i),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }
}

class _MobileShell extends StatelessWidget {
  const _MobileShell({required this.shell, required this.onSelect});
  final StatefulNavigationShell shell;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final primary = [
      for (var i = 0; i < appModules.length; i++)
        if (appModules[i].mobilePrimary) i,
    ];
    final others = [
      for (var i = 0; i < appModules.length; i++)
        if (!appModules[i].mobilePrimary) i,
    ];
    final currentPos = primary.indexOf(shell.currentIndex);
    final selected = currentPos >= 0 ? currentPos : primary.length;

    Future<void> openMore() => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      // Feuille haute et défilante : sur iPhone, la liste dépasse la
      // hauteur par défaut et les dernières rubriques (Paramètres)
      // étaient coupées.
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .85,
      ),
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: ScopeSelector(),
            ),
            for (final i in others) ...[
              if (appModules[i].section == NavSection.systeme)
                const Divider(height: 8),
              ListTile(
                leading: Icon(appModules[i].icon),
                title: Text(appModules[i].label),
                selected: i == shell.currentIndex,
                onTap: () {
                  Navigator.pop(sheet);
                  onSelect(i);
                },
              ),
            ],
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

    return Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: selected,
        onDestinationSelected: (pos) =>
            pos < primary.length ? onSelect(primary[pos]) : openMore(),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: [
          for (final i in primary)
            NavigationDestination(
              icon: Icon(appModules[i].icon),
              selectedIcon: Icon(appModules[i].selectedIcon),
              label: appModules[i].shortLabel ?? appModules[i].label,
            ),
          if (others.isNotEmpty)
            const NavigationDestination(icon: Icon(Icons.menu), label: 'Plus'),
        ],
      ),
    );
  }
}
