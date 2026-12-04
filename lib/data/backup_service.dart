import 'dart:convert';

import '../modules/parametres/models/landlord_settings.dart';
import 'entity.dart';
import 'entity_type.dart';
import 'repository.dart';
import 'settings_repository.dart';

/// Export / import de toutes les données au format JSON.
///
/// Toutes les entités déclarées dans `lib/modules/entities.dart` sont
/// incluses automatiquement, chacune sous la clé de son store. Les fichiers
/// de la version 1 (biens, locataires, baux, paiements) restent lisibles.
class BackupService {
  BackupService({required this.repositories, required this.settings});

  static const formatVersion = 2;

  final Map<EntityType, Repository<Entity>> repositories;
  final SettingsRepository settings;

  Future<String> exportJson() async {
    final data = <String, Object?>{
      'app': 'gestion_locative',
      'formatVersion': formatVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'settings': (await settings.get()).toJson(includeSecrets: false),
      for (final e in repositories.entries)
        e.key.store: (await e.value.getAll()).map((x) => x.toJson()).toList(),
    };
    return const JsonEncoder.withIndent('  ').convert(data);
  }

  /// Remplace toutes les données locales par celles du fichier.
  Future<void> importJson(String content) async {
    final data = jsonDecode(content);
    if (data is! Map<String, dynamic> || data['app'] != 'gestion_locative') {
      throw const FormatException(
        "Ce fichier n'est pas une sauvegarde de l'application.",
      );
    }
    List<Map<String, Object?>> list(String key) =>
        ((data[key] as List?) ?? const [])
            .cast<Map<String, dynamic>>()
            .map((m) => Map<String, Object?>.from(m))
            .toList();

    // On décode tout avant d'écrire quoi que ce soit.
    final decoded = {
      for (final type in repositories.keys)
        type: type.decodeAll(list(type.store)),
    };
    final current = await settings.get();
    final imported = LandlordSettings.fromJson(
      (data['settings'] as Map?)?.cast<String, Object?>(),
    );

    for (final e in decoded.entries) {
      await repositories[e.key]!.replaceAll(e.value);
    }
    // On garde le jeton Gmail de cet appareil.
    await settings.save(
      imported.copyWith(
        gmailAccessToken: current.gmailAccessToken,
        gmailTokenExpiry: current.gmailTokenExpiry,
      ),
    );
  }
}
