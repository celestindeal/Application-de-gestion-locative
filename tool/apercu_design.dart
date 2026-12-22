// Aperçu du design : la vraie application, avec des données fictives et une
// base en mémoire (rien n'est lu ni écrit dans les données du navigateur).
//
//   flutter run -d chrome --web-port 8080 -t tool/apercu_design.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestion_locative/app/app.dart';
import 'package:gestion_locative/data/providers.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:sembast/sembast_memory.dart';

import 'demo_data.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Intl.defaultLocale = 'fr_FR';
  await initializeDateFormatting('fr_FR');
  final db = await newDatabaseFactoryMemory().openDatabase('apercu');
  final container = ProviderContainer(
    overrides: [databaseProvider.overrideWithValue(db)],
  );
  await seedDemoData(container);
  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const GestionLocativeApp(),
    ),
  );
}
