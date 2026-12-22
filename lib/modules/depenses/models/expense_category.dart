import 'package:flutter/widgets.dart';

import '../../../core/ui/app_icons.dart';
import '../../charges/models/charge.dart';

/// Traitement comptable d'une catégorie.
enum ExpenseNature {
  charge('Charge'),
  immobilisation('Immobilisation'),
  horsResultat('Hors résultat');

  const ExpenseNature(this.label);
  final String label;
}

/// Catégories proposées à la saisie, en langage courant, reliées aux comptes.
///
/// Le `name` est enregistré : ne jamais renommer une valeur.
enum ExpenseCategory {
  taxeFonciere(
    'Taxe foncière',
    '635120',
    AppIcons.loan,
    group: ChargeCategory.taxeFonciere,
  ),
  syndicCourant(
    'Syndic : charges courantes',
    '614000',
    AppIcons.building,
    group: ChargeCategory.copropriete,
  ),
  syndicAlur(
    'Syndic : fonds travaux ALUR',
    '614100',
    AppIcons.building,
    group: ChargeCategory.copropriete,
    toConfirm: 'Déduit au versement par défaut (point V6 à valider).',
  ),
  entretien(
    'Entretien, réparation, peinture',
    '615200',
    AppIcons.repair,
    group: ChargeCategory.entretien,
  ),
  petitEquipement(
    'Petit équipement',
    '606300',
    AppIcons.repair,
    group: ChargeCategory.entretien,
  ),
  energie(
    'Électricité, eau, gaz du logement',
    '606100',
    AppIcons.energy,
    group: ChargeCategory.energie,
  ),
  assurancePno(
    'Assurance propriétaire (PNO)',
    '616100',
    AppIcons.insurance,
    group: ChargeCategory.assurance,
  ),
  assuranceEmprunteur('Assurance emprunteur', '616800', AppIcons.insurance),
  gestionLocative(
    'Gestion locative, agence',
    '622600',
    AppIcons.agency,
    group: ChargeCategory.gestion,
    toConfirm: 'Compte à faire valider par un comptable.',
  ),
  comptable(
    'Comptable, logiciel, expertise',
    '622600',
    AppIcons.simulation,
    group: ChargeCategory.comptabilite,
  ),
  annonces('Annonces', '623000', AppIcons.other, group: ChargeCategory.gestion),
  deplacements(
    'Déplacements',
    '625100',
    AppIcons.other,
    group: ChargeCategory.autre,
  ),
  internet(
    'Internet, téléphone',
    '626000',
    AppIcons.other,
    group: ChargeCategory.autre,
  ),
  banque(
    'Frais bancaires, dossier, garantie',
    '627000',
    AppIcons.bankCard,
    group: ChargeCategory.banque,
  ),
  cfe('CFE', '635110', AppIcons.quote, group: ChargeCategory.cfe),
  meubles(
    'Meubles et électroménager immobilisés',
    '218400',
    AppIcons.lot,
    nature: ExpenseNature.immobilisation,
  ),
  travauxImmobilises(
    'Travaux et agencements immobilisés',
    '213500',
    AppIcons.works,
    nature: ExpenseNature.immobilisation,
  ),
  chantierEnCours(
    'Chantier en cours (pas encore louable)',
    '231000',
    AppIcons.works,
    nature: ExpenseNature.immobilisation,
  ),
  achatNotaire(
    'Achat : notaire',
    '622700',
    AppIcons.purchase,
    acquisition: true,
    toConfirm: 'Ou immobilisé, selon l’option de l’entité (point V7).',
  ),
  achatAgence(
    'Achat : agence, courtier',
    '622600',
    AppIcons.purchase,
    acquisition: true,
    toConfirm: 'Ou immobilisé, selon l’option de l’entité (point V7).',
  ),
  achatEnregistrement(
    'Achat : droits d’enregistrement',
    '635400',
    AppIcons.purchase,
    acquisition: true,
    toConfirm: 'Ou immobilisé, selon l’option de l’entité (point V7).',
  ),
  achatTerrain(
    'Achat du logement : terrain',
    '211500',
    AppIcons.house,
    nature: ExpenseNature.immobilisation,
    acquisition: true,
  ),
  achatBati(
    'Achat du logement : bâti',
    '213100',
    AppIcons.house,
    nature: ExpenseNature.immobilisation,
    acquisition: true,
  ),
  depotRendu(
    'Dépôt de garantie rendu',
    '165000',
    AppIcons.letting,
    nature: ExpenseNature.horsResultat,
  ),
  impotRevenus(
    'Impôts sur les revenus',
    '108000',
    AppIcons.charges,
    accountSci: '444000',
    nature: ExpenseNature.horsResultat,
    group: ChargeCategory.impot,
  ),

  /// Payée à l'État : la charge vient du calcul de fin d'année.
  crl(
    'Contribution sur les revenus locatifs (SCI)',
    '635800',
    AppIcons.charges,
    accountSci: '447000',
    nature: ExpenseNature.horsResultat,
    group: ChargeCategory.impot,
  ),
  personnelle(
    'Dépense personnelle',
    '108000',
    AppIcons.person,
    accountSci: '455000',
    nature: ExpenseNature.horsResultat,
  ),
  amende(
    'Amende, pénalité',
    '671 ou 658',
    AppIcons.warning,
    group: ChargeCategory.autre,
    toConfirm: 'Non déductible. Compte à confirmer selon le plan en vigueur.',
  );

  const ExpenseCategory(
    this.label,
    this.account,
    this.icon, {
    this.accountSci,
    this.nature = ExpenseNature.charge,
    this.group,
    this.acquisition = false,
    this.toConfirm,
  });

  final String label;

  /// Compte (LMNP, et SCI sauf [accountSci]).
  final String account;
  final String? accountSci;
  final IconData icon;
  final ExpenseNature nature;

  /// Rubrique des bilans et dossiers (null : n'y figure pas, comme l'achat ou
  /// l'assurance emprunteur, déjà comptés avec l'immeuble et le prêt).
  final ChargeCategory? group;

  /// Frais ou prix d'achat du bien.
  final bool acquisition;

  /// Point du plan comptable encore à faire valider.
  final String? toConfirm;

  static ExpenseCategory? fromName(Object? name) =>
      values.where((c) => c.name == name).firstOrNull;

  /// Catégorie d'une ancienne charge (« Autre » : à préciser).
  static ExpenseCategory? fromCharge(ChargeCategory c) => switch (c) {
    ChargeCategory.copropriete => syndicCourant,
    ChargeCategory.taxeFonciere => taxeFonciere,
    ChargeCategory.assurance => assurancePno,
    ChargeCategory.impot => impotRevenus,
    ChargeCategory.cfe => cfe,
    ChargeCategory.gestion => gestionLocative,
    ChargeCategory.comptabilite => comptable,
    ChargeCategory.entretien => entretien,
    ChargeCategory.energie => energie,
    ChargeCategory.banque => banque,
    ChargeCategory.autre => null,
  };
}
