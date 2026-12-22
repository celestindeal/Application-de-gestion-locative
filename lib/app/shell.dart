import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/env.dart';
import '../core/ui/ui.dart';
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
            Expanded(child: shell),
          ],
        ),
      );
    }
    return _MobileShell(
      currentIndex: shell.currentIndex,
      onSelect: _go,
      body: AppEnv.isTest
          ? Column(
              children: [
                const _TestStrip(),
                Expanded(
                  child: MediaQuery.removePadding(
                    context: context,
                    removeTop: true,
                    child: shell,
                  ),
                ),
              ],
            )
          : shell,
    );
  }
}

/// Rappel permanent de l'environnement de test, sur iPhone (la barre
/// latérale le porte sur ordinateur).
class _TestStrip extends StatelessWidget {
  const _TestStrip();

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    color: context.colors.sidebar,
    child: SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.xs / 2),
        child: Text(
          'Version de TEST',
          textAlign: TextAlign.center,
          style: context.text.labelSmall?.copyWith(
            color: context.colors.warn,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ),
  );
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.current, required this.onSelect});
  final int current;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    final children = <Widget>[];
    NavSection? section;
    for (var i = 0; i < appModules.length; i++) {
      final s = appModules[i].section;
      if (s == NavSection.systeme) continue;
      if (s != section) {
        section = s;
        if (s.label != null) {
          children.add(
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.s,
                AppSpace.l,
                AppSpace.s,
                AppSpace.xs,
              ),
              child: Text(s.label!, style: context.text.bodySmall),
            ),
          );
        }
      }
      children.add(_entry(i));
    }

    return Container(
      width: AppSize.sidebar,
      decoration: BoxDecoration(
        color: colors.sidebar,
        border: Border(right: BorderSide(color: colors.line)),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.s,
            vertical: AppSpace.l,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.s,
                  AppSpace.xs,
                  AppSpace.s,
                  AppSpace.m,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Patrimoine',
                        style: context.text.titleMedium,
                      ),
                    ),
                    if (AppEnv.isTest)
                      Text(
                        'TEST',
                        style: context.text.labelSmall?.copyWith(
                          color: colors.warn,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
              const ScopeSelector(),
              const SizedBox(height: AppSpace.m),
              Expanded(
                child: ListView(padding: EdgeInsets.zero, children: children),
              ),
              for (var i = 0; i < appModules.length; i++)
                if (appModules[i].section == NavSection.systeme) _entry(i),
            ],
          ),
        ),
      ),
    );
  }

  Widget _entry(int index) => _NavEntry(
    module: appModules[index],
    selected: index == current,
    onTap: () => onSelect(index),
  );
}

class _NavEntry extends StatelessWidget {
  const _NavEntry({
    required this.module,
    required this.selected,
    required this.onTap,
  });
  final AppModule module;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final radius = BorderRadius.circular(AppSize.radius);
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? colors.selected : Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          hoverColor: colors.selected,
          hoverDuration: AppMotion.fast,
          onTap: onTap,
          child: SizedBox(
            height: AppSize.control,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.s),
              child: Row(
                children: [
                  Icon(
                    module.icon,
                    size: AppSize.icon,
                    color: selected ? colors.accent : colors.muted,
                  ),
                  const SizedBox(width: AppSpace.m),
                  Expanded(
                    child: Text(
                      module.label,
                      overflow: TextOverflow.ellipsis,
                      style: selected
                          ? context.text.titleSmall
                          : context.text.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MobileShell extends StatelessWidget {
  const _MobileShell({
    required this.currentIndex,
    required this.onSelect,
    required this.body,
  });
  final int currentIndex;
  final Widget body;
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
    final currentPos = primary.indexOf(currentIndex);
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
              padding: EdgeInsets.fromLTRB(
                AppSpace.l,
                0,
                AppSpace.l,
                AppSpace.s,
              ),
              child: ScopeSelector(),
            ),
            for (final i in others) ...[
              if (appModules[i].section == NavSection.systeme)
                const Divider(height: AppSpace.s),
              ListTile(
                leading: Icon(appModules[i].icon, size: AppSize.iconTouch),
                title: Text(appModules[i].label),
                selected: i == currentIndex,
                onTap: () {
                  Navigator.pop(sheet);
                  onSelect(i);
                },
              ),
            ],
            const SizedBox(height: AppSpace.s),
          ],
        ),
      ),
    );

    return Scaffold(
      body: body,
      bottomNavigationBar: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: context.colors.line)),
        ),
        child: NavigationBar(
          selectedIndex: selected,
          onDestinationSelected: (pos) =>
              pos < primary.length ? onSelect(primary[pos]) : openMore(),
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          destinations: [
            for (final i in primary)
              NavigationDestination(
                icon: Icon(appModules[i].icon),
                label: appModules[i].shortLabel ?? appModules[i].label,
              ),
            if (others.isNotEmpty)
              const NavigationDestination(
                icon: Icon(AppIcons.menu),
                label: 'Plus',
              ),
          ],
        ),
      ),
    );
  }
}
