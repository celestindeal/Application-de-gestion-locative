import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../modules/accueil/accueil_module.dart';
import '../modules/acquisition/acquisition_module.dart';
import '../modules/annuaire/annuaire_module.dart';
import '../modules/charges/charges_module.dart';
import '../modules/financement/financement_module.dart';
import '../modules/location/location_module.dart';
import '../modules/parametres/parametres_module.dart';
import '../modules/prospection/prospection_module.dart';
import '../modules/patrimoine/models/building.dart';
import '../modules/patrimoine/patrimoine_module.dart';
import '../modules/societes/societes_module.dart';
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
class BuildingTab {
  const BuildingTab({
    required this.label,
    required this.icon,
    required this.builder,
    this.order = 50,
  });
  final String label;

  /// Position dans la fiche (Synthèse 0, Lots 10, Achat 20, Emprunts 30,
  /// Travaux 40, Location 50, Charges 55, Rentabilité 60).
  final int order;
  final IconData icon;
  final Widget Function(BuildContext context, Building building) builder;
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
    required this.selectedIcon,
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
  final IconData selectedIcon;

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
  prospectionModule,
  acquisitionModule,
  travauxModule,
  patrimoineModule,
  locationModule,
  chargesModule,
  societesModule,
  financementModule,
  annuaireModule,
  parametresModule,
];

/// Onglets de la fiche immeuble, tous modules confondus.
List<BuildingTab> get allBuildingTabs =>
    [for (final m in appModules) ...m.buildingTabs]
      ..sort((a, b) => a.order.compareTo(b.order));
