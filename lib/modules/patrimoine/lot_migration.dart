import 'package:uuid/uuid.dart';

import '../../data/repository.dart';
import '../societes/models/company.dart';
import 'models/building.dart';
import 'models/property.dart';

/// Identifiant de l'immeuble créé pour un ancien « bien » : toujours le même
/// pour un même bien, sur tous les appareils. Si deux appareils migrent en
/// même temps, ils produisent exactement les mêmes enregistrements : aucun
/// doublon après synchronisation.
String buildingIdForLegacyLot(String propertyId) => const Uuid().v5(
  Namespace.url.value,
  'gestion-locative:immeuble:$propertyId',
);

/// Range dans un immeuble chaque lot qui n'en a pas encore.
///
/// Les biens créés avant la refonte (ou modifiés par une ancienne version de
/// l'app encore en cache) n'ont pas d'immeuble : on crée un immeuble par
/// bien, détenu en nom propre. Idempotent : sans effet si tout est rangé.
/// Renvoie le nombre de lots rangés.
Future<int> assignLotsToBuildings({
  required Repository<Property> lots,
  required Repository<Building> buildings,
  required Repository<Company> companies,
}) async {
  final orphans = (await lots.getAll())
      .where((p) => p.buildingId == null || p.buildingId!.isEmpty)
      .toList();
  if (orphans.isEmpty) return 0;

  if (await companies.getById(Company.personalId) == null) {
    await companies.save(
      Company(
        id: Company.personalId,
        name: 'Nom propre',
        kind: CompanyKind.personal,
      ),
    );
  }
  for (final lot in orphans) {
    final id = buildingIdForLegacyLot(lot.id);
    if (await buildings.getById(id) == null) {
      await buildings.save(
        Building(
          id: id,
          name: lot.name,
          companyId: Company.personalId,
          status: BuildingStatus.location,
          address: lot.address,
          postalCode: lot.postalCode,
          city: lot.city,
          purchaseDate: lot.purchaseDate,
          purchasePriceCents: lot.purchasePriceCents,
          createdAt: lot.createdAt,
        ),
      );
    }
    await lots.save(lot.copyWith(buildingId: id));
  }
  return orphans.length;
}
