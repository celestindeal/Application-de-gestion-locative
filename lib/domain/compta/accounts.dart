/// Plan de comptes utilisé (6 chiffres, libellés du Plan comptable général).
/// Les comptes propres à un régime sont réservés à la SCI ou au LMNP.
enum AccountUse { tous, lmnp, sci }

class Account {
  const Account(this.number, this.label, [this.use = AccountUse.tous]);
  final String number;
  final String label;
  final AccountUse use;
}

abstract final class Accounts {
  static const capital = '101000';
  static const owner = '108000';
  static const loan = '164000';
  static const deposits = '165000';
  static const accruedInterest = '168840';
  static const suppliers = '401000';
  static const assetSuppliers = '404000';
  static const tenants = '411000';
  static const partners = '455000';
  static const otherDebts = '467000';
  static const bank = '512000';
  static const insuranceLoan = '616800';
  static const bankFees = '627000';
  static const interest = '661160';
  static const construction = '231000';
  static const depreciation = '681120';

  /// Cessions et mises au rebut (plan en vigueur depuis 2025 : 657 et 757 ont
  /// remplacé 675 et 775).
  static const assetsSoldValue = '657000';
  static const assetsSoldPrice = '757000';
  static const incomeTax = '695000';
  static const incomeTaxDue = '444000';
  static const rentTax = '635800';
  static const otherTaxesDue = '447000';
  static const partnerInterest = '661500';
  static const dividends = '457000';
  static const reserves = '106800';
  static const profit = '120000';
  static const loss = '129000';
  static const retained = '110000';
  static const retainedLoss = '119000';
  static const rent = '706100';
  static const rentCharges = '706200';

  static const all = [
    Account(capital, 'Capital'),
    Account(owner, "Compte de l'exploitant", AccountUse.lmnp),
    Account(reserves, 'Réserves', AccountUse.sci),
    Account('110000', 'Report à nouveau (créditeur)', AccountUse.sci),
    Account('119000', 'Report à nouveau (débiteur)', AccountUse.sci),
    Account('120000', "Résultat de l'exercice (bénéfice)"),
    Account('129000', "Résultat de l'exercice (perte)"),
    Account(loan, 'Emprunts'),
    Account(deposits, 'Dépôts de garantie reçus'),
    Account(accruedInterest, 'Intérêts courus sur emprunts'),
    Account('211500', 'Terrains'),
    Account('213100', 'Bâtiments'),
    Account('213500', 'Agencements et travaux'),
    Account('218400', 'Mobilier et électroménager'),
    Account(construction, 'Chantiers en cours'),
    Account('281310', 'Amortissements des bâtiments'),
    Account('281350', 'Amortissements des agencements'),
    Account('281840', 'Amortissements du mobilier'),
    Account(suppliers, 'Fournisseurs'),
    Account(assetSuppliers, "Fournisseurs d'immobilisations"),
    Account('408100', 'Fournisseurs, factures non parvenues'),
    Account(tenants, 'Locataires'),
    Account('418100', 'Locataires, produits à recevoir'),
    Account('444000', 'Impôt sur les sociétés', AccountUse.sci),
    Account(otherTaxesDue, 'Autres impôts à payer', AccountUse.sci),
    Account(partners, "Comptes courants d'associés", AccountUse.sci),
    Account('457000', 'Dividendes à payer', AccountUse.sci),
    Account(otherDebts, 'Autres créditeurs et débiteurs'),
    Account('486000', "Charges constatées d'avance"),
    Account('487000', "Produits constatés d'avance"),
    Account(bank, 'Banque'),
    Account('606100', 'Électricité, eau, gaz'),
    Account('606300', 'Petit équipement'),
    Account('614000', 'Charges de copropriété'),
    Account('614100', 'Fonds de travaux ALUR'),
    Account('615200', 'Entretien et réparations'),
    Account('616100', 'Assurance du propriétaire'),
    Account(insuranceLoan, 'Assurance emprunteur'),
    Account('622600', 'Honoraires'),
    Account('622700', "Frais d'actes"),
    Account('623000', 'Annonces'),
    Account('625100', 'Déplacements'),
    Account('626000', 'Internet, téléphone'),
    Account(bankFees, 'Services bancaires'),
    Account('635110', 'CFE'),
    Account('635120', 'Taxe foncière'),
    Account('635400', "Droits d'enregistrement"),
    Account('635800', 'Autres droits (CRL)', AccountUse.sci),
    Account(assetsSoldValue, 'Valeur comptable des immobilisations sorties'),
    Account(interest, "Intérêts d'emprunt"),
    Account('661500', 'Intérêts des comptes courants', AccountUse.sci),
    Account(depreciation, 'Dotations aux amortissements'),
    Account('695000', 'Impôt sur les bénéfices', AccountUse.sci),
    Account(rent, 'Loyers hors charges'),
    Account(rentCharges, 'Charges facturées aux locataires'),
    Account(assetsSoldPrice, "Produits des cessions d'immobilisations"),
  ];

  static final _byNumber = {for (final a in all) a.number: a};

  static Account? find(String number) => _byNumber[number];
  static String label(String number) =>
      _byNumber[number]?.label ?? 'Compte $number';

  /// Compte utilisable dans ce régime.
  static bool isAllowed(String number, {required bool sci}) {
    final use = _byNumber[number]?.use;
    return use != null && use != (sci ? AccountUse.lmnp : AccountUse.sci);
  }

  static bool isResult(String number) =>
      number.startsWith('6') || number.startsWith('7');
}
