import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/env.dart';
import '../data/providers.dart';
import '../data/sync/sync_service.dart';
import '../core/ui/tokens.dart';
import '../modules/annuaire/annuaire_providers.dart';
import '../modules/patrimoine/lot_migration.dart';
import '../modules/patrimoine/models/property.dart';
import '../modules/patrimoine/patrimoine_providers.dart';
import '../modules/prospection/opportunity_contacts.dart';
import '../modules/prospection/project_service.dart';
import '../modules/prospection/prospection_providers.dart';
import '../modules/societes/landlord_migration.dart';
import '../modules/societes/societes_providers.dart';
import '../services/gmail_service.dart';
import 'router.dart';
import 'test_mail_guard.dart';

class GestionLocativeApp extends ConsumerStatefulWidget {
  const GestionLocativeApp({super.key});

  @override
  ConsumerState<GestionLocativeApp> createState() => _GestionLocativeAppState();
}

class _GestionLocativeAppState extends ConsumerState<GestionLocativeApp> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Synchronisation avec le serveur : au démarrage, toutes les 30 s, et au
    // retour dans l'app.
    final sync = ref.read(syncServiceProvider)..start();
    // Migrations qui créent des données : pas pendant une réception (un
    // immeuble peut arriver avant sa piste), on les relance ensuite.
    _syncSub = sync.status.listen((s) {
      if (s.state != SyncState.syncing) _migrateProjects();
    });
    if (AppEnv.isTest) {
      ref.read(gmailServiceProvider).testGuard = (message, self) async {
        final context = rootNavigatorKey.currentContext;
        if (context == null) return null;
        return confirmTestMail(context, message, self);
      };
    }
    _lifecycle = AppLifecycleListener(onResume: sync.syncNow);
  }

  bool _migrating = false;

  /// Range dans un immeuble tout lot qui n'en a pas (anciens biens, ou
  /// bien reçu d'un appareil resté sur une ancienne version).
  Future<void> _assignLots(List<Property> lots) async {
    if (_migrating || lots.every((l) => l.buildingId != null)) return;
    _migrating = true;
    try {
      await assignLotsToBuildings(
        lots: ref.read(propertyRepositoryProvider),
        buildings: ref.read(buildingRepositoryProvider),
        companies: ref.read(companyRepositoryProvider),
      );
    } finally {
      _migrating = false;
    }
  }

  StreamSubscription<SyncStatus>? _syncSub;
  bool _migratingProjects = false;

  /// Chaque piste a son projet (immeuble hors patrimoine + lots), chaque
  /// immeuble en cours d'achat a sa piste.
  Future<void> _migrateProjects() async {
    final opps = ref.read(opportunitiesProvider).value;
    final buildings = ref.read(buildingsProvider).value;
    if (_migratingProjects || opps == null || buildings == null) return;
    if (ref.read(syncServiceProvider).current.state == SyncState.syncing) {
      return;
    }
    if (!needsProjectMigration(opps, buildings)) return;
    _migratingProjects = true;
    try {
      await ref.read(projectStoreProvider).migrate();
    } finally {
      _migratingProjects = false;
    }
  }

  bool _linkingContacts = false;

  /// Ajoute à l'annuaire les contacts des pistes saisies avant le lien.
  Future<void> _linkContacts() async {
    if (_linkingContacts) return;
    _linkingContacts = true;
    try {
      await linkAllOpportunityContacts(
        opportunities: ref.read(opportunityRepositoryProvider),
        contacts: ref.read(contactRepositoryProvider),
      );
    } finally {
      _linkingContacts = false;
    }
  }

  bool _movingLandlord = false;

  /// Déplace l'ancienne identité du bailleur (Paramètres) vers la fiche
  /// « Nom propre ».
  Future<void> _moveLandlord() async {
    if (_movingLandlord) return;
    _movingLandlord = true;
    try {
      await moveLandlordToPersonalCompany(
        companies: ref.read(companyRepositoryProvider),
        settings: ref.read(settingsRepositoryProvider),
      );
    } finally {
      _movingLandlord = false;
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _syncSub?.cancel();
    super.dispose();
  }

  ThemeData _theme(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppTokens.brand,
      brightness: brightness,
    );
    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      visualDensity: VisualDensity.standard,
      cardTheme: CardThemeData(
        elevation: 0,
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      appBarTheme: const AppBarTheme(centerTitle: false),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(propertiesProvider, (_, next) {
      final lots = next.value;
      if (lots != null) _assignLots(lots);
    });
    ref.listen(buildingsProvider, (_, next) {
      final buildings = next.value;
      if (buildings != null) {
        ensurePersonalCompany(
          companies: ref.read(companyRepositoryProvider),
          buildings: buildings,
        );
        _migrateProjects();
      }
    });
    ref.listen(opportunitiesProvider, (_, next) {
      final opps = next.value;
      if (opps != null &&
          opps.any((o) => o.contactId == null && o.contactName.isNotEmpty)) {
        _linkContacts();
      }
      if (opps != null) _migrateProjects();
    });
    ref.listen(settingsProvider, (_, next) {
      final s = next.value;
      if (s != null && s.name.trim().isNotEmpty) _moveLandlord();
    });
    return MaterialApp.router(
      title: AppEnv.isTest ? 'Gestion locative (TEST)' : 'Gestion locative',
      debugShowCheckedModeBanner: false,
      builder: AppEnv.isTest
          ? (context, child) => Banner(
              message: 'TEST',
              location: BannerLocation.topEnd,
              color: Colors.deepOrange,
              child: child!,
            )
          : null,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      routerConfig: appRouter,
      locale: const Locale('fr', 'FR'),
      supportedLocales: const [Locale('fr', 'FR')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
    );
  }
}
