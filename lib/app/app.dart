import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/env.dart';
import '../data/providers.dart';
import '../data/sync/sync_service.dart';
import '../core/ui/ui.dart';
import '../modules/annuaire/annuaire_providers.dart';
import '../modules/depenses/depenses_providers.dart';
import '../modules/patrimoine/lot_migration.dart';
import '../modules/patrimoine/models/property.dart';
import '../modules/patrimoine/patrimoine_providers.dart';
import '../modules/prospection/mail_importer.dart';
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
      if (s.state == SyncState.ok || s.state == SyncState.disabled) {
        _recordRecurring();
      }
      if (s.state == SyncState.ok) {
        _uploadFiles();
        _readMails();
      }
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

  /// Envoie au serveur les justificatifs ajoutés sur cet appareil. En cas
  /// d'échec (hors ligne), ils repartent à la synchronisation suivante.
  Future<void> _uploadFiles() async {
    try {
      final files = ref.read(fileStoreProvider);
      if ((await files.waiting()).isEmpty || !mounted) return;
      final remote = await fileRemoteOf(ref.read(syncConfigRepositoryProvider));
      if (remote != null) await files.upload(remote);
    } catch (e) {
      debugPrint('Justificatifs non envoyés : $e');
    }
  }

  /// Dépenses récurrentes automatiques arrivées à échéance.
  Future<void> _recordRecurring() async {
    try {
      await ref
          .read(recurringServiceProvider)
          .run(DateUtils.dateOnly(DateTime.now()));
    } catch (e) {
      debugPrint('Dépenses récurrentes non enregistrées : $e');
    }
  }

  /// Annonces des mails d'alerte reçus par la synchronisation.
  Future<void> _readMails() async {
    try {
      await ref.read(mailImporterProvider).run();
    } catch (e) {
      debugPrint('Mails d’alerte non lus : $e');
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
      theme: AppTheme.of(Brightness.light),
      darkTheme: AppTheme.of(Brightness.dark),
      // iPhone : contrôles plus hauts, à la taille du doigt.
      builder: (context, child) => Theme(
        data: AppTheme.of(Theme.of(context).brightness, touch: !context.isWide),
        child: child!,
      ),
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
