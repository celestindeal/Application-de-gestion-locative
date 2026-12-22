import 'package:gestion_locative/data/entity.dart';
import 'package:gestion_locative/data/providers.dart';
import 'package:gestion_locative/modules/acquisition/models/acquisition.dart';
import 'package:gestion_locative/modules/location/models/lease.dart';
import 'package:gestion_locative/modules/location/models/rent_payment.dart';
import 'package:gestion_locative/modules/location/models/tenant.dart';
import 'package:gestion_locative/modules/entities.dart';
import 'package:gestion_locative/modules/patrimoine/models/building.dart';
import 'package:gestion_locative/modules/patrimoine/models/property.dart';
import 'package:gestion_locative/modules/societes/models/company.dart';
import 'package:gestion_locative/modules/travaux/models/work_expense.dart';
import 'package:gestion_locative/modules/travaux/models/work_project.dart';
import 'package:gestion_locative/modules/travaux/models/work_task.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Données fictives pour l'aperçu du design et ses tests : tous les statuts
/// de loyer, un lot vide, une fin de bail, un chantier en retard.
Future<void> seedDemoData(ProviderContainer container, {DateTime? now}) async {
  final n = now ?? DateTime.now();
  final y = n.year, m = n.month;
  DateTime day(int offset) => DateTime(y, m, n.day + offset);

  final sci = Company(
    id: 'sci',
    name: 'SCI des Lilas',
    address: '1 place du Marché',
    postalCode: '69000',
    city: 'Lyon',
    managerName: 'Alex Morel',
  );
  final own = Company(
    id: Company.personalId,
    name: 'Nom propre',
    kind: CompanyKind.personal,
    address: '1 place du Marché',
    postalCode: '69000',
    city: 'Lyon',
    managerName: 'Alex Morel',
  );
  final buildings = [
    Building(id: 'lilas', name: '12 rue des Lilas', companyId: 'sci'),
    Building(id: 'clos', name: 'Le Clos', companyId: 'sci'),
    Building(
      id: 'bellevue',
      name: 'Maison Bellevue',
      companyId: Company.personalId,
    ),
  ];
  Property lot(String id, String name, String b) =>
      Property(id: id, name: name, buildingId: b);
  final lots = [
    lot('1a', 'Appartement 1A', 'lilas'),
    lot('1b', 'Appartement 1B', 'lilas'),
    lot('2a', 'Appartement 2A', 'lilas'),
    lot('2b', 'Appartement 2B', 'lilas'),
    lot('s3', 'Studio 3', 'lilas'),
    lot('3b', 'Appartement 3B', 'lilas'),
    lot('t3', 'T3 rez-de-jardin', 'clos'),
    lot('p4', 'Parking 4', 'clos'),
    lot('mb', 'Maison Bellevue', 'bellevue'),
  ];
  final people = {
    '1a': [('Sofia', 'Lopes')],
    '1b': [('Paul', 'Girard')],
    '2a': [('Camille', 'Roche')],
    '2b': [('Marc', 'Vidal')],
    's3': [('Nadia', 'Benali')],
    't3': [('Hugo', 'Martin'), ('Léa', 'Faure')],
    'p4': [('Julien', 'Caron')],
    'mb': [('Anne', 'Perrin')],
  };
  final tenants = [
    for (final e in people.entries)
      for (final (first, last) in e.value)
        Tenant(
          id: last,
          firstName: first,
          lastName: last,
          email: last == 'Benali' ? '' : '${last.toLowerCase()}@exemple.fr',
        ),
  ];
  const rents = {
    '1a': (54000, 7000),
    '1b': (51000, 7000),
    '2a': (55000, 7000),
    '2b': (57000, 7000),
    's3': (38500, 5000),
    't3': (79000, 10000),
    'p4': (6500, 0),
    'mb': (91000, 14000),
  };
  final leases = [
    for (final e in rents.entries)
      Lease(
        id: 'bail-${e.key}',
        propertyId: e.key,
        tenantIds: [for (final (_, last) in people[e.key]!) last],
        startDate: DateTime(y - 2, 3, 1),
        endDate: e.key == 'p4' ? day(24) : null,
        rentCents: e.value.$1,
        chargesCents: e.value.$2,
        dueDay: e.key == 'mb' ? 1 : 5,
      ),
    Lease(
      id: 'bail-3b',
      propertyId: '3b',
      tenantIds: const [],
      startDate: DateTime(y - 3, 1, 1),
      endDate: day(-22),
      rentCents: 60000,
    ),
  ];
  RentPayment paid(String lot, int d, {int? cents, bool sent = true}) =>
      RentPayment(
        id: 'paiement-$lot',
        leaseId: 'bail-$lot',
        propertyId: lot,
        year: y,
        month: m,
        rentCents: rents[lot]!.$1,
        chargesCents: rents[lot]!.$2,
        paidCents: cents ?? rents[lot]!.$1 + rents[lot]!.$2,
        paymentDate: DateTime(y, m, d),
        receiptNumber: '$y-$m-$lot',
        sentAt: sent ? DateTime(y, m, d, 9) : null,
      );
  final data = <Entity>[
    sci,
    own,
    ...buildings,
    ...lots,
    ...tenants,
    ...leases,
    paid('1a', 2),
    paid('2b', 4),
    paid('mb', 1),
    paid('p4', 5),
    paid('1b', 3, sent: false),
    paid('t3', 6, cents: 50000, sent: false),
    WorkProject(
      id: 'chantier',
      buildingId: 'lilas',
      name: 'Ravalement Lilas',
      status: WorkProjectStatus.enCours,
    ),
    WorkTask(
      id: 'peinture',
      projectId: 'chantier',
      name: 'Peinture cage d’escalier',
      startDate: day(-20),
      endDate: day(-4),
      progress: 80,
    ),
    WorkExpense(
      id: 'facture',
      projectId: 'chantier',
      label: 'Plomberie',
      kind: ExpenseKind.facture,
      status: ExpenseStatus.aPayer,
      amountCents: 124000,
      dueDate: day(6),
    ),
    Acquisition(
      id: 'achat',
      buildingId: 'clos',
      steps: [
        AcquisitionStep(kind: AcquisitionStepKind.acte, plannedDate: day(16)),
      ],
    ),
  ];
  for (final e in data) {
    final type = allEntityTypes.firstWhere((t) => t.store == _store(e));
    await container.read(repositoryProvider(type)).save(e);
  }
}

String _store(Entity e) => switch (e) {
  Company() => companyType.store,
  Building() => buildingType.store,
  Property() => propertyType.store,
  Tenant() => tenantType.store,
  Lease() => leaseType.store,
  RentPayment() => paymentType.store,
  WorkProject() => workProjectType.store,
  WorkTask() => workTaskType.store,
  WorkExpense() => workExpenseType.store,
  Acquisition() => acquisitionType.store,
  _ => throw ArgumentError('$e'),
};
