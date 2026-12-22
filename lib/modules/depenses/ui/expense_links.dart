/// Adresse du formulaire de dépense, avec l'écran où revenir.
String expenseFormUrl({
  String? expenseId,
  String? buildingId,
  String? propertyId,
  String? workProjectId,
  String? quoteId,
  String? bankLineId,
  String? returnTo,
}) => Uri(
  path: expenseId == null ? '/depenses/nouvelle' : '/depenses/$expenseId',
  queryParameters: {
    'immeuble': ?buildingId,
    'lot': ?propertyId,
    'chantier': ?workProjectId,
    'devis': ?quoteId,
    'releve': ?bankLineId,
    'retour': ?returnTo,
  },
).toString();
