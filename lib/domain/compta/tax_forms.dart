/// Une case d'un formulaire. [key] : ce qu'elle contient, stable d'une année à
/// l'autre ; seul [code] peut changer avec le millésime.
class TaxBox {
  const TaxBox(this.key, this.form, this.code, this.label);
  final String key;
  final String form;
  final String code;
  final String label;
}

/// Formulaires d'une année de dépôt.
class TaxForms {
  const TaxForms({
    required this.filingYear,
    required this.source,
    required this.checkedOn,
    required this.boxes,
  });

  /// Année de dépôt : celle qui suit l'exercice.
  final int filingYear;
  final String source;
  final String checkedOn;
  final List<TaxBox> boxes;

  /// Table la plus récente connue pour l'exercice [fiscalYear].
  static TaxForms forFiscalYear(int fiscalYear) => _all.lastWhere(
    (f) => f.filingYear <= fiscalYear + 1,
    orElse: () => _all.first,
  );

  /// Les cases de l'année n'ont pas encore été vérifiées.
  bool isOutdatedFor(int fiscalYear) => filingYear != fiscalYear + 1;

  static const _all = [_forms2026];
}

const _forms2026 = TaxForms(
  filingYear: 2026,
  source: 'Formulaires 2033-A-SD à 2033-D-SD, millésime 2026 (impots.gouv.fr)',
  checkedOn: '2026-12-22',
  boxes: [
    TaxBox('brut', '2033-A', '028', 'Immobilisations corporelles, brut'),
    TaxBox('amortissements', '2033-A', '030', 'Amortissements'),
    TaxBox('immoTotal', '2033-A', '044', 'Total I, brut'),
    TaxBox('immoAmort', '2033-A', '048', 'Total I, amortissements'),
    TaxBox('clients', '2033-A', '068', 'Clients (loyers à recevoir)'),
    TaxBox('creances', '2033-A', '072', 'Autres créances'),
    TaxBox('banque', '2033-A', '084', 'Disponibilités'),
    TaxBox('chargesAvance', '2033-A', '092', "Charges constatées d'avance"),
    TaxBox('circulant', '2033-A', '096', 'Total II'),
    TaxBox('actifBrut', '2033-A', '110', 'Total général, brut'),
    TaxBox('actifAmort', '2033-A', '112', 'Total général, amortissements'),
    TaxBox('capital', '2033-A', '120', 'Capital social ou individuel'),
    TaxBox('reserves', '2033-A', '132', 'Autres réserves'),
    TaxBox('report', '2033-A', '134', 'Report à nouveau'),
    TaxBox('resultat', '2033-A', '136', "Résultat de l'exercice"),
    TaxBox('capitaux', '2033-A', '142', 'Total des capitaux propres'),
    TaxBox('emprunts', '2033-A', '156', 'Emprunts et dettes assimilées'),
    TaxBox('fournisseurs', '2033-A', '166', 'Fournisseurs'),
    TaxBox('dettesFiscales', '2033-A', '172', 'Dettes fiscales et sociales'),
    TaxBox('associes', '2033-A', '173', "Comptes courants d'associés"),
    TaxBox('autresDettes', '2033-A', '175', 'Autres dettes'),
    TaxBox('produitsAvance', '2033-A', '174', "Produits constatés d'avance"),
    TaxBox('dettes', '2033-A', '176', 'Total des dettes'),
    TaxBox('passif', '2033-A', '180', 'Total général'),
    TaxBox('dettesLongues', '2033-A', '195', "Dont dettes à plus d'un an"),
    TaxBox(
      'acquisitions',
      '2033-A',
      '182',
      "Immobilisations acquises dans l'année",
    ),
    TaxBox('loyers', '2033-B', '218', 'Services : loyers et charges facturées'),
    TaxBox('produits', '2033-B', '232', "Total des produits d'exploitation"),
    TaxBox('externes', '2033-B', '242', 'Autres charges externes'),
    TaxBox('impots', '2033-B', '244', 'Impôts et taxes'),
    TaxBox('cfe', '2033-B', '243', 'Dont CFE'),
    TaxBox('dotations', '2033-B', '254', 'Dotations aux amortissements'),
    TaxBox('chargesTotal', '2033-B', '264', "Total des charges d'exploitation"),
    TaxBox('exploitation', '2033-B', '270', "Résultat d'exploitation"),
    TaxBox('exceptionnels', '2033-B', '290', 'Produits exceptionnels'),
    TaxBox('interets', '2033-B', '294', 'Charges financières'),
    TaxBox('chargesExcept', '2033-B', '300', 'Charges exceptionnelles'),
    TaxBox('impotSocietes', '2033-B', '306', 'Impôt sur les bénéfices'),
    TaxBox('comptable', '2033-B', '310', 'Bénéfice ou perte'),
    TaxBox('benefice', '2033-B', '312', 'Bénéfice comptable'),
    TaxBox('perte', '2033-B', '314', 'Déficit comptable'),
    TaxBox('nonDeduits', '2033-B', '318', 'Amortissements non déductibles'),
    TaxBox('impotsNonDeduits', '2033-B', '324', 'Impôts non déductibles'),
    TaxBox('reintegrations', '2033-B', '330', 'Réintégrations diverses'),
    TaxBox(
      'deductions',
      '2033-B',
      '350',
      'Déductions diverses : amortissements différés utilisés',
    ),
    TaxBox(
      'beneficeAvant',
      '2033-B',
      '352',
      'Bénéfice fiscal avant déficits antérieurs',
    ),
    TaxBox(
      'deficitAvant',
      '2033-B',
      '354',
      'Déficit fiscal avant déficits antérieurs',
    ),
    TaxBox('deficitsUtilises', '2033-B', '360', 'Déficits antérieurs utilisés'),
    TaxBox('beneficeFiscal', '2033-B', '370', 'Bénéfice fiscal'),
    TaxBox('deficitFiscal', '2033-B', '372', 'Déficit fiscal'),
    TaxBox('terrains.debut', '2033-C', '420', 'Terrains, début'),
    TaxBox('terrains.plus', '2033-C', '422', 'Terrains, augmentations'),
    TaxBox('terrains.moins', '2033-C', '424', 'Terrains, diminutions'),
    TaxBox('terrains.fin', '2033-C', '426', 'Terrains, fin'),
    TaxBox('constructions.debut', '2033-C', '430', 'Constructions, début'),
    TaxBox(
      'constructions.plus',
      '2033-C',
      '432',
      'Constructions, augmentations',
    ),
    TaxBox(
      'constructions.moins',
      '2033-C',
      '434',
      'Constructions, diminutions',
    ),
    TaxBox('constructions.fin', '2033-C', '436', 'Constructions, fin'),
    TaxBox('agencements.debut', '2033-C', '450', 'Agencements, début'),
    TaxBox('agencements.plus', '2033-C', '452', 'Agencements, augmentations'),
    TaxBox('agencements.moins', '2033-C', '454', 'Agencements, diminutions'),
    TaxBox('agencements.fin', '2033-C', '456', 'Agencements, fin'),
    TaxBox('autres.debut', '2033-C', '470', 'Autres (mobilier), début'),
    TaxBox('autres.plus', '2033-C', '472', 'Autres (mobilier), augmentations'),
    TaxBox('autres.moins', '2033-C', '474', 'Autres (mobilier), diminutions'),
    TaxBox('autres.fin', '2033-C', '476', 'Autres (mobilier), fin'),
    TaxBox('immo.debut', '2033-C', '490', 'Total, début'),
    TaxBox('immo.plus', '2033-C', '492', 'Total, augmentations'),
    TaxBox('immo.moins', '2033-C', '494', 'Total, diminutions'),
    TaxBox('immo.fin', '2033-C', '496', 'Total, fin'),
    TaxBox(
      'constructions.amort.debut',
      '2033-C',
      '520',
      'Constructions, amortissements au début',
    ),
    TaxBox(
      'constructions.amort.plus',
      '2033-C',
      '522',
      'Constructions, dotations',
    ),
    TaxBox(
      'constructions.amort.moins',
      '2033-C',
      '524',
      'Constructions, reprises',
    ),
    TaxBox(
      'constructions.amort.fin',
      '2033-C',
      '526',
      'Constructions, amortissements à la fin',
    ),
    TaxBox(
      'agencements.amort.debut',
      '2033-C',
      '540',
      'Agencements, amortissements au début',
    ),
    TaxBox('agencements.amort.plus', '2033-C', '542', 'Agencements, dotations'),
    TaxBox('agencements.amort.moins', '2033-C', '544', 'Agencements, reprises'),
    TaxBox(
      'agencements.amort.fin',
      '2033-C',
      '546',
      'Agencements, amortissements à la fin',
    ),
    TaxBox(
      'autres.amort.debut',
      '2033-C',
      '560',
      'Autres (mobilier), amortissements au début',
    ),
    TaxBox(
      'autres.amort.plus',
      '2033-C',
      '562',
      'Autres (mobilier), dotations',
    ),
    TaxBox(
      'autres.amort.moins',
      '2033-C',
      '564',
      'Autres (mobilier), reprises',
    ),
    TaxBox(
      'autres.amort.fin',
      '2033-C',
      '566',
      'Autres (mobilier), amortissements à la fin',
    ),
    TaxBox(
      'immo.amort.debut',
      '2033-C',
      '570',
      'Total, amortissements au début',
    ),
    TaxBox('immo.amort.plus', '2033-C', '572', 'Total, dotations'),
    TaxBox('immo.amort.moins', '2033-C', '574', 'Total, reprises'),
    TaxBox('immo.amort.fin', '2033-C', '576', 'Total, amortissements à la fin'),
    TaxBox(
      'resultatFoyer.deficit',
      '2042-C-PRO',
      '5NY',
      'Déficit de location meublée non professionnelle',
    ),
    // Seule la case du déficit est confirmée par le cahier des charges.
    TaxBox(
      'resultatFoyer.benefice',
      '2042-C-PRO',
      'à vérifier',
      'Bénéfice de location meublée non professionnelle',
    ),
    TaxBox(
      'deficits.debut',
      '2033-D',
      '982',
      'Déficits restant à reporter au début',
    ),
    TaxBox('deficits.utilises', '2033-D', '983', 'Déficits imputés'),
    TaxBox('deficits.reste', '2033-D', '984', 'Déficits reportables'),
    TaxBox('deficits.annee', '2033-D', '860', "Déficit de l'exercice"),
    TaxBox('deficits.fin', '2033-D', '870', 'Total des déficits à reporter'),
    // Cases des 2065 et 2572 non vérifiées : montants donnés sans numéro.
    TaxBox(
      'is.reduit',
      '2065-SD',
      'à vérifier',
      'Bénéfice imposable au taux réduit',
    ),
    TaxBox(
      'is.normal',
      '2065-SD',
      'à vérifier',
      'Bénéfice imposable au taux normal',
    ),
    TaxBox('is.deficit', '2065-SD', 'à vérifier', 'Déficit'),
    TaxBox('is.impot', '2572-SD', 'à vérifier', "Impôt de l'exercice"),
    TaxBox(
      'is.solde',
      '2572-SD',
      'à vérifier',
      'Solde à payer, acomptes déduits',
    ),
    TaxBox(
      'is.crl',
      '2572-SD',
      'à vérifier',
      'Contribution sur les revenus locatifs',
    ),
  ],
);

/// Date limite de la liasse pour un exercice clos au 31 décembre : 2e jour
/// ouvré après le 1er mai, plus 15 jours en télétransmission.
DateTime taxReturnDeadline(int filingYear) {
  var day = DateTime(filingYear, 5, 1);
  for (var n = 0; n < 2;) {
    day = DateTime(day.year, day.month, day.day + 1);
    if (day.weekday < DateTime.saturday) n++;
  }
  return DateTime(day.year, day.month, day.day + 15);
}
