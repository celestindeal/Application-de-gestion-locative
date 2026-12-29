import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/data/sync/sync_queue.dart';
import 'package:gestion_locative/domain/finance/rentability.dart';
import 'package:gestion_locative/modules/annuaire/models/contact.dart';
import 'package:gestion_locative/modules/comptabilite/models/bank_line.dart';
import 'package:gestion_locative/modules/comptabilite/models/fiscal_closing.dart';
import 'package:gestion_locative/modules/comptabilite/models/journal_entry.dart';
import 'package:gestion_locative/modules/depenses/models/expense.dart';
import 'package:gestion_locative/modules/entities.dart';
import 'package:gestion_locative/modules/financement/models/loan_operation.dart';
import 'package:gestion_locative/modules/location/models/inspection.dart';
import 'package:gestion_locative/modules/location/models/lease.dart';
import 'package:gestion_locative/modules/location/models/rent_payment.dart';
import 'package:gestion_locative/modules/patrimoine/models/building.dart';
import 'package:gestion_locative/modules/patrimoine/models/property.dart';
import 'package:gestion_locative/modules/prospection/logic/visit_catalog.dart';
import 'package:gestion_locative/modules/prospection/models/opportunity.dart';
import 'package:gestion_locative/modules/taches/models/project_note.dart';
import 'package:gestion_locative/modules/prospection/models/simulation.dart';
import 'package:gestion_locative/modules/prospection/models/visit_sheet.dart';
import 'package:gestion_locative/modules/prospection/project_service.dart';
import 'package:gestion_locative/modules/travaux/models/work_expense.dart';
import 'package:gestion_locative/modules/travaux/models/work_project.dart';
import 'package:gestion_locative/modules/travaux/models/work_task.dart';
import 'package:uuid/uuid.dart';

import 'connecteur_modele.dart';

// Le connecteur Claude (connecteur/, en Python) écrit directement des éléments
// au format de l'app. Ces tests garantissent que les deux restent d'accord.

const _modelPath = 'connecteur/gestion_mcp/app_model.json';
const _samplesPath = 'connecteur/tests/exemples.json';
const _dataSamplesPath = 'connecteur/tests/exemples_donnees.json';

List<Map<String, Object?>> _read(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as List)
        .cast<Map<String, Object?>>();

/// Relu puis réécrit par l'app : identique, sinon la synchronisation
/// perdrait une information ou s'arrêterait.
void _expectSame(Map<String, Object?> r) {
  final type = allEntityTypes.firstWhere((t) => t.sync.code == r['type']);
  final data = (r['data'] as Map).cast<String, Object?>();
  final entity = type.fromJson(data);
  expect(jsonDecode(jsonEncode(entity.toJson())), data);
  expect(r['uid'], entity.id);
  expect(r['id'], remoteId(type.sync, entity.id));
  expect(SyncType.fromCode(r['type']), type.sync);
}

/// Ce que le connecteur doit savoir de l'app.
Map<String, Object?> _model() {
  return {
    'prefixes': {for (final t in allEntityTypes) t.sync.code: t.sync.prefix},
    'modeles': {
      for (final t in allEntityTypes) t.sync.code: blankEntities[t]!.toJson(),
    },
    'etapes': {for (final s in OpportunityStatus.values) s.name: s.label},
    'regimes': {for (final r in TaxRegime.values) r.name: r.label},
    'differes': {for (final d in LoanDeferral.values) d.name: d.label},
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
    'etapes_chantier': {
      for (final s in WorkProjectStatus.values) s.name: s.label,
    },
    'statuts_devis': {
      for (final s in ExpenseStatus.of(ExpenseKind.devis)) s.name: s.label,
    },
    'roles_contact': {for (final r in ContactRole.values) r.name: r.label},
    // Pour dire ce qui empêche une suppression.
    'libelles': {for (final t in allEntityTypes) t.sync.code: t.label},
    // Genre de chaque champ, contrôlé avant toute écriture.
    'donnees': {for (final t in allEntityTypes) t.sync.code: describeFields(t)},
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

  test('la description des données est complète et à jour', () {
    expect(describesEverything, isTrue);
    expect(
      unusedDeclarations({
        for (final t in allEntityTypes) t.sync.code: describeFields(t),
      }),
      isEmpty,
    );
  });

  group('éléments écrits par le connecteur', () {
    late List<Map<String, Object?>> records;

    setUpAll(() {
      records = _read(_samplesPath);
    });

    test('relus par l’app sans rien perdre ni changer', () {
      expect(records.map((r) => r['type']).toSet(), {
        'piste',
        'immeuble',
        'bien',
        'note',
        'visite',
        'simulation',
        'chantier',
        'tache',
        'devis_facture',
        'contact',
      });
      records.forEach(_expectSame);
    });

    test('la marque « créé par Claude » ne vient jamais de l’app', () {
      // connecteur/gestion_mcp/model.py : UUID de version 8.
      String version(String id) => id[14];
      for (final r in records) {
        final type = r['type'];
        final made = !{'immeuble', 'bien', 'visite'}.contains(type);
        expect(version(r['uid'] as String), made ? '8' : '5', reason: '$type');
      }
      expect(version(const Uuid().v4()), '4');
      expect(version(buildingIdForOpportunity('x')), '5');
    });

    test('un poste mesuré vaut quantité × prix, comme dans l’app', () {
      for (final r in records.where((r) => r['type'] == 'tache')) {
        final t = WorkTask.fromJson((r['data'] as Map).cast());
        if (t.isMeasured) {
          expect(
            t.budgetCents,
            WorkTask.measuredCents(t.quantity, t.unitPriceCents),
          );
        }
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

  // connecteur/gestion_mcp/donnees.py : un élément de chaque genre.
  group('toutes les données écrites par le connecteur', () {
    final records = _read(_dataSamplesPath);
    List<T> of<T>(String code, T Function(Map<String, Object?>) read) => [
      for (final r in records)
        if (r['type'] == code) read((r['data'] as Map).cast<String, Object?>()),
    ];

    test('relues par l’app sans rien perdre ni changer', () {
      // Jamais créés par le connecteur, ou présents dans l'autre exemple.
      const others = {
        'ecriture',
        'justificatif',
        'alerte_justifiee',
        'charge',
        'visite',
        'simulation',
        'chantier',
        'tache',
        'devis_facture',
        'contact',
      };
      expect({
        for (final r in records) r['type'],
      }, {for (final t in allEntityTypes) t.sync.code}.difference(others));
      records.forEach(_expectSame);
    });

    test('identifiants imposés : les mêmes que l’app', () {
      for (final o in of('operation_pret', LoanOperation.fromJson)) {
        final expected = LoanOperation.monthId(o.loanId, o.date);
        expect(o.id, o.isDrawdown ? isNot(expected) : expected);
      }
      final c = of('exercice', FiscalClosing.fromJson).single;
      expect(c.id, FiscalClosing.idFor(c.companyId, c.year));
      final i = of('etat_des_lieux', Inspection.fromJson).single;
      expect(i.id, Inspection.idFor(i.leaseId, i.kind));
      final l = of('ligne_releve', BankLine.fromJson).single;
      expect(
        l.id,
        BankLine.idFor(l.companyId, l.account, l.date, l.amountCents, 0),
      );
    });

    test('mêmes règles que les formulaires', () {
      final expenses = of('depense', Expense.fromJson);
      expect({for (final e in expenses) e.isComplete}, {true, false});
      for (final e in expenses) {
        expect(e.state == ExpenseState.validee, e.isComplete);
      }
      final lease = of('bail', Lease.fromJson).single;
      for (final p in of('paiement', RentPayment.fromJson)) {
        expect(p.rentCents, lease.rentForMonth(p.year, p.month));
        expect(p.chargesCents, lease.chargesForMonth(p.year, p.month));
      }
      final entry = of('brouillard', JournalEntry.fromJson).single;
      expect(manualEntryType.check?.call(entry), isNull);
      expect(entry.originId, entry.id);
      final o = of('piste', Opportunity.fromJson).single;
      final project = of(
        'immeuble',
        Building.fromJson,
      ).singleWhere((b) => b.id == o.buildingId);
      expect(o.status, OpportunityStatus.compromis);
      expect(project.status, projectStatusFor(o.status));
    });
  });
}
