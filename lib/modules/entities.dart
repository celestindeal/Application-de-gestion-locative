import '../data/entity_type.dart';
import 'location/models/lease.dart';
import 'location/models/rent_payment.dart';
import 'location/models/tenant.dart';
import 'patrimoine/models/building.dart';
import 'patrimoine/models/property.dart';
import 'societes/models/company.dart';

/// Toutes les entités persistées de l'application.
///
/// Ajouter une entité ici suffit pour qu'elle soit stockée sur l'appareil,
/// synchronisée avec le serveur et incluse dans la sauvegarde JSON
/// (voir `test/registry_test.dart`).
const allEntityTypes = <EntityType>[
  companyType,
  buildingType,
  propertyType,
  tenantType,
  leaseType,
  paymentType,
];
