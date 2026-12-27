import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../modules/accueil/accueil_module.dart';
import '../modules/annuaire/annuaire_module.dart';
import '../modules/comptabilite/comptabilite_module.dart';
import '../modules/depenses/depenses_module.dart';
import '../modules/financement/financement_module.dart';
import '../modules/location/location_module.dart';
import '../modules/parametres/parametres_module.dart';
import '../modules/prospection/prospection_module.dart';
import '../modules/patrimoine/models/building.dart';
import '../modules/patrimoine/patrimoine_module.dart';
import '../modules/societes/societes_module.dart';
import '../modules/taches/taches_module.dart';
import '../modules/travaux/travaux_module.dart';

/// Rubrique de la barre latérale.
enum NavSection {
  main(null),
  projets('Projets'),
  patrimoine('Patrimoine'),
  societe('Société'),
  systeme(null);

  const NavSection(this.label);
  final String? label;
}

/// Onglet qu'un module ajoute à la fiche d'un immeuble.
///
/// La même fiche sert au projet (piste en prospection, page
/// `/prospection/projets/:id`) et à l'immeuble du patrimoine
/// (`/patrimoine/:id`) : chaque onglet dit où il apparaît.
class BuildingTab {
  const BuildingTab({
    required this.label,
    required this.builder,
    this.order = 50,
    this.inProject = false,
    this.inPortfolio = true,
    this.visibleWhen,
  });
  final String label;

  /// Position dans la fiche (Synthèse 0, Projet 5, Lots 10, Achat 20,
  /// Emprunts 30, Travaux 40, Location 50, Dépenses 55, Rentabilité 60).
  final int order;
  final Widget Function(BuildContext context, Building building) builder;

  /// Affiché pendant le projet ([Building.isProject]).
  final bool inProject;

  /// Affiché une fois l'immeuble au patrimoine.
  final bool inPortfolio;

  /// Condition supplémentaire (ex. l'immeuble vient d'une piste).
  final bool Function(WidgetRef ref, Building building)? visibleWhen;

  bool isVisible(WidgetRef ref, Building b) =>
      (b.isProject ? inProject : inPortfolio) &&
      (visibleWhen?.call(ref, b) ?? true);
}

/// Déclaration d'un module : son entrée de navigation, ses routes, et ce
/// qu'il apporte aux écrans partagés (fiche immeuble…).
///
/// Ajouter un module = créer `lib/modules/<module>/<module>_module.dart` et
/// l'ajouter à [appModules]. Ses entités vont dans `lib/modules/entities.dart`.
class AppModule {
  const AppModule({
    required this.id,
    required this.label,
    this.shortLabel,
    required this.icon,
    required this.path,
    required this.routes,
    this.section = NavSection.main,
    this.mobilePrimary = false,
    this.buildingTabs = const [],
  });

  final String id;
  final String label;

  /// Libellé de la barre du bas sur iPhone (défaut : [label]).
  final String? shortLabel;
  final IconData icon;

  /// Route d'entrée du module (cible de la navigation).
  final String path;

  /// Routes de la branche de navigation (la première doit être [path]).
  final List<RouteBase> routes;
  final NavSection section;

  /// Affiché dans la barre du bas sur iPhone (sinon dans « Plus »).
  final bool mobilePrimary;
  final List<BuildingTab> buildingTabs;
}

/// Modules dans l'ordre de la navigation.
final List<AppModule> appModules = [
  accueilModule,
  tachesModule,
  prospectionModule,
  travauxModule,
  patrimoineModule,
  locationModule,
  depensesModule,
  societesModule,
  financementModule,
  comptabiliteModule,
  annuaireModule,
  parametresModule,
];

/// Onglets de la fiche immeuble, tous modules confondus.
List<BuildingTab> get allBuildingTabs =>
    [for (final m in appModules) ...m.buildingTabs]
      ..sort((a, b) => a.order.compareTo(b.order));

/// Onglets affichés pour cet immeuble (projet ou patrimoine).
List<BuildingTab> buildingTabsFor(WidgetRef ref, Building b) =>
    allBuildingTabs.where((t) => t.isVisible(ref, b)).toList();
