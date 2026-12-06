import '../../data/repository.dart';
import '../../data/settings_repository.dart';
import '../patrimoine/models/building.dart';
import 'models/company.dart';

/// Avant les sociétés, l'identité du bailleur était saisie une seule fois
/// dans Paramètres. Elle est désormais portée par chaque société, et en nom
/// propre par la fiche « Nom propre ».
///
/// Recopie ces anciennes coordonnées sur la fiche « Nom propre » (sans
/// écraser un champ déjà rempli), puis les retire des Paramètres : la
/// migration ne se fait qu'une fois. L'adresse Gmail reste dans les
/// Paramètres (elle sert à l'envoi des mails). Renvoie true si quelque chose
/// a été déplacé.
Future<bool> moveLandlordToPersonalCompany({
  required Repository<Company> companies,
  required SettingsRepository settings,
}) async {
  final s = await settings.get();
  final legacy = [s.name, s.address, s.postalCode, s.city, s.phone];
  if (legacy.every((v) => v.trim().isEmpty)) return false;

  final current =
      await companies.getById(Company.personalId) ??
      Company(
        id: Company.personalId,
        name: 'Nom propre',
        kind: CompanyKind.personal,
      );
  String keep(String value, String old) =>
      value.trim().isNotEmpty ? value : old.trim();
  await companies.save(
    current.copyWith(
      managerName: keep(current.managerName, s.name),
      address: keep(current.address, s.address),
      postalCode: keep(current.postalCode, s.postalCode),
      city: keep(current.city, s.city),
      phone: keep(current.phone, s.phone),
      email: keep(current.email, s.email),
    ),
  );
  await settings.save(
    s.copyWith(
      name: '',
      address: '',
      postalCode: '',
      city: '',
      phone: '',
      signatureCity: '',
    ),
  );
  return true;
}

/// Crée la fiche « Nom propre » si un immeuble est détenu en nom propre
/// sans qu'elle existe (données d'une ancienne version) : c'est elle qui
/// porte le nom et le domicile du bailleur. Renvoie true si elle a été créée.
Future<bool> ensurePersonalCompany({
  required Repository<Company> companies,
  required List<Building> buildings,
}) async {
  if (!buildings.any((b) => b.companyId == Company.personalId)) return false;
  if (await companies.getById(Company.personalId) != null) return false;
  await companies.save(
    Company(
      id: Company.personalId,
      name: 'Nom propre',
      kind: CompanyKind.personal,
    ),
  );
  return true;
}
