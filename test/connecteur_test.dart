import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/data/sync/sync_queue.dart';
import 'package:gestion_locative/domain/finance/rentability.dart';
import 'package:gestion_locative/modules/entities.dart';
import 'package:gestion_locative/modules/patrimoine/models/building.dart';
import 'package:gestion_locative/modules/patrimoine/models/property.dart';
import 'package:gestion_locative/modules/prospection/logic/visit_catalog.dart';
import 'package:gestion_locative/modules/prospection/models/opportunity.dart';
import 'package:gestion_locative/modules/prospection/models/project_note.dart';
import 'package:gestion_locative/modules/prospection/models/simulation.dart';
import 'package:gestion_locative/modules/prospection/models/visit_sheet.dart';
import 'package:gestion_locative/modules/prospection/project_service.dart';

// Le connecteur Claude (connecteur/, en Python) écrit directement des éléments
// au format de l'app. Ces tests garantissent que les deux restent d'accord.

const _modelPath = 'connecteur/gestion_mcp/app_model.json';
const _samplesPath = 'connecteur/tests/exemples.json';

/// Ce que le connecteur doit savoir de l'app.
Map<String, Object?> _model() {
  final at = DateTime(2000);
  return {
    'prefixes': {
      for (final t in [
        buildingType,
        propertyType,
        opportunityType,
        simulationType,
        projectNoteType,
        visitSheetType,
      ])
        t.sync.code: t.sync.prefix,
    },
    'modeles': {
      'immeuble': Building(
        id: '',
        name: '',
        companyId: '',
        status: BuildingStatus.prospection,
        createdAt: at,
      ).toJson(),
      'bien': Property(id: '', name: '', createdAt: at).toJson(),
      'piste': Opportunity(id: '', title: '', createdAt: at).toJson(),
      'simulation': Simulation(
        id: '',
        name: '',
        createdAt: at,
        updatedAt: at,
      ).toJson(),
      'note': ProjectNote(id: '', createdAt: at).toJson(),
      'visite': VisitSheet(id: '', updatedAt: at).toJson(),
    },
    'etapes': {for (final s in OpportunityStatus.values) s.name: s.label},
    'regimes': {for (final r in TaxRegime.values) r.name: r.label},
    'types_note': {for (final k in NoteKind.values) k.name: k.label},
    'etats_point': {for (final s in CheckState.values) s.name: s.label},
    'etats_document': {for (final s in DocumentState.values) s.name: s.label},
    'points_visite': [
      for (final (section, points) in visitSections)
        for (final p in points)
          {
            'cle': p.key,
            'rubrique': section,
            'libelle': p.label,
            'aide': p.hint,
          },
    ],
    'documents': {for (final (key, label) in visitDocuments) key: label},
    'lots_max': maxSeededLots,
  };
}

void main() {
  // Après un changement des modèles ou du catalogue de visite :
  // CONNECTOR_MODEL=write flutter test test/connecteur_test.dart
  // puis augmenter `version` dans connecteur/config.yaml.
  test('le modèle du connecteur est à jour', () {
    final file = File(_modelPath);
    final text = '${const JsonEncoder.withIndent('  ').convert(_model())}\n';
    if (Platform.environment['CONNECTOR_MODEL'] == 'write') {
      file.writeAsStringSync(text);
    }
    expect(jsonDecode(file.readAsStringSync()), jsonDecode(text));
  });

  group('éléments écrits par le connecteur', () {
    late List<Map<String, Object?>> records;

    setUpAll(() {
      records = (jsonDecode(File(_samplesPath).readAsStringSync()) as List)
          .cast<Map<String, Object?>>();
    });

    test('relus par l’app sans rien perdre ni changer', () {
      expect(records.map((r) => r['type']).toSet(), {
        'piste',
        'immeuble',
        'bien',
        'note',
        'visite',
        'simulation',
      });
      for (final r in records) {
        final type = allEntityTypes.firstWhere((t) => t.sync.code == r['type']);
        final data = (r['data'] as Map).cast<String, Object?>();
        final entity = type.fromJson(data);
        expect(jsonDecode(jsonEncode(entity.toJson())), data);
        expect(r['uid'], entity.id);
        expect(r['id'], remoteId(type.sync, entity.id));
        expect(SyncType.fromCode(r['type']), type.sync);
      }
    });

    test('le projet est complet, avec les identifiants de l’app', () {
      List<T> of<T>(String code, T Function(Map<String, Object?>) read) => [
        for (final r in records)
          if (r['type'] == code)
            read((r['data'] as Map).cast<String, Object?>()),
      ];
      final o = of('piste', Opportunity.fromJson).single;
      final b = of('immeuble', Building.fromJson).single;
      final lots = of('bien', Property.fromJson);
      expect(o.buildingId, buildingIdForOpportunity(o.id));
      expect(b.id, o.buildingId);
      expect(b.isProject, isTrue);
      expect(lots, hasLength(o.lotCount!));
      for (final (i, lot) in lots.indexed) {
        expect(lot.id, lotIdForOpportunity(o.id, i + 1));
      }
      // Les mêmes éléments que ceux que l'app aurait créés.
      expect(
        jsonEncode(projectBuilding(o, b.id).toJson()),
        jsonEncode(b.toJson()),
      );
      expect(
        seedLots(
          o,
          b.id,
          idFor: (k) => lotIdForOpportunity(o.id, k),
        ).map((l) => jsonEncode(l.toJson())),
        lots.map((l) => jsonEncode(l.toJson())),
      );
      expect(needsProjectMigration([o], [b]), isFalse);
      expect(of('visite', VisitSheet.fromJson).single.id, b.id);
      expect(of('simulation', Simulation.fromJson).single.buildingId, b.id);
    });
  });
}
