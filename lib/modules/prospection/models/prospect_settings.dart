import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';

/// Réglages de la recherche d'annonces (une seule fiche, [settingsId]).
///
/// Le dépôt est public : aucune valeur personnelle par défaut. Le point de
/// départ et les communes se règlent dans l'application, ou s'importent d'un
/// fichier (`reglages-prospection-v1`).
class ProspectSettings implements Entity {
  ProspectSettings({
    this.originLabel = '',
    this.originLon,
    this.originLat,
    this.departments = const [],
    this.radiusKm = 40,
    this.maxMinutes = 25,
    this.marginMinutes = 5,
    this.correction = 1,
    this.excluded = const [],
    this.included = const [],
    this.smallAreaSqm = 80,
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? DateTime.now();

  static const settingsId = '00000000-0000-4000-8000-000000000002';
  static const format = 'reglages-prospection-v1';
  static const minMinutes = 5;
  static const topMinutes = 45;
  static const shortcuts = [10, 15, 20, 25];

  @override
  String get id => settingsId;

  final String originLabel;
  final double? originLon;
  final double? originLat;

  /// Départements où chercher les communes (« 42 », « 2A »…).
  final List<String> departments;

  /// Rayon à vol d'oiseau des communes à charger.
  final int radiusKm;

  /// Temps maximum en voiture.
  final int maxMinutes;

  /// « Juste à côté » : minutes au-delà de la limite.
  final int marginMinutes;

  /// Coefficient appliqué aux temps de l'IGN.
  final double correction;

  /// Codes INSEE exclus, et ajoutés de force. L'exclusion l'emporte.
  final List<String> excluded;
  final List<String> included;

  /// En dessous, l'annonce affiche « Vérifier les dépendances ».
  final int smallAreaSqm;
  final DateTime updatedAt;

  bool get hasOrigin => originLon != null && originLat != null;

  ProspectSettings copyWith({
    String? originLabel,
    double? originLon,
    double? originLat,
    List<String>? departments,
    int? radiusKm,
    int? maxMinutes,
    int? marginMinutes,
    double? correction,
    List<String>? excluded,
    List<String>? included,
    int? smallAreaSqm,
  }) => ProspectSettings(
    originLabel: originLabel ?? this.originLabel,
    originLon: originLon ?? this.originLon,
    originLat: originLat ?? this.originLat,
    departments: departments ?? this.departments,
    radiusKm: radiusKm ?? this.radiusKm,
    maxMinutes: maxMinutes ?? this.maxMinutes,
    marginMinutes: marginMinutes ?? this.marginMinutes,
    correction: correction ?? this.correction,
    excluded: excluded ?? this.excluded,
    included: included ?? this.included,
    smallAreaSqm: smallAreaSqm ?? this.smallAreaSqm,
  );

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'originLabel': originLabel,
    'originLon': originLon,
    'originLat': originLat,
    'departments': departments,
    'radiusKm': radiusKm,
    'maxMinutes': maxMinutes,
    'marginMinutes': marginMinutes,
    'correction': correction,
    'excluded': excluded,
    'included': included,
    'smallAreaSqm': smallAreaSqm,
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory ProspectSettings.fromJson(Map<String, Object?> j) {
    final d = ProspectSettings();
    List<String> codes(String key) => [
      for (final c in (j[key] as List?) ?? const []) '$c',
    ];
    int bounded(String key, int fallback, int min, int max) =>
        ((j[key] as num?)?.round() ?? fallback).clamp(min, max);
    final correction = (j['correction'] as num?)?.toDouble() ?? d.correction;
    return ProspectSettings(
      originLabel: j['originLabel'] as String? ?? '',
      originLon: (j['originLon'] as num?)?.toDouble(),
      originLat: (j['originLat'] as num?)?.toDouble(),
      departments: codes('departments'),
      radiusKm: bounded('radiusKm', d.radiusKm, 5, 80),
      maxMinutes: bounded('maxMinutes', d.maxMinutes, minMinutes, topMinutes),
      marginMinutes: bounded('marginMinutes', d.marginMinutes, 0, 30),
      correction: correction > 0 ? correction : 1,
      excluded: codes('excluded'),
      included: codes('included'),
      smallAreaSqm: bounded('smallAreaSqm', d.smallAreaSqm, 0, 1000),
      updatedAt: Dates.tryParseIso(j['updatedAt']),
    );
  }
}

const prospectSettingsType = EntityType<ProspectSettings>(
  store: 'prospect_settings',
  sync: SyncType('reglage_annonces', '1d'),
  fromJson: ProspectSettings.fromJson,
  label: 'Réglages des annonces',
);
