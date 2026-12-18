import '../../../core/format.dart';
import '../../../core/number_words.dart';
import '../../location/lease_document/doc_model.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/models/property.dart';
import '../../societes/models/company.dart';
import '../models/opportunity.dart';
import '../models/purchase_offer.dart';

/// Tout ce qu'il faut pour rédiger une offre d'achat.
class OfferDocData {
  const OfferDocData({
    required this.offer,
    required this.opportunity,
    required this.building,
    required this.lots,
    required this.buyer,
  });

  final PurchaseOffer offer;
  final Opportunity opportunity;
  final Building building;
  final List<Property> lots;

  /// Société acquéreuse ou fiche « Nom propre » (null : non choisie).
  final Company? buyer;

  /// Adresse du bien : celle de l'immeuble, sinon celle de la piste.
  String get address {
    final b = building.fullAddress;
    if (b.isNotEmpty) return b;
    final o = opportunity;
    return [o.address, o.location].where((s) => s.trim().isNotEmpty).join(', ');
  }

  /// Nom de l'acquéreur tel qu'il signe.
  String get buyerName => buyer?.landlordName ?? '';

  String get fileStem {
    final place = (building.city.isNotEmpty ? building.city : building.name)
        .replaceAll(RegExp(r'[^\wÀ-ÿ-]+'), '_');
    return 'Offre_achat_${place}_${Dates.isoDate(offer.date)}';
  }
}

/// Points bloquants (⛔) avant de rédiger l'offre ; vide si tout va bien.
List<String> offerBlockers(OfferDocData d) => [
  if (d.offer.priceCents <= 0) 'Indiquez le prix proposé.',
  if (d.buyer == null)
    'Choisissez l’acquéreur (société ou nom propre).'
  else if (d.buyerName.isEmpty)
    d.buyer!.isPersonal
        ? 'Renseignez votre nom sur la fiche « Nom propre ».'
        : 'La société acquéreuse n’a pas de nom.',
  if (d.address.isEmpty) 'Renseignez l’adresse du bien.',
  if (d.offer.validUntil == null) 'Indiquez la durée de validité de l’offre.',
];

/// Avertissements (⚠️) : l'offre reste rédigeable.
List<String> offerWarnings(OfferDocData d) {
  final o = d.offer;
  final c = d.buyer;
  return [
    if (c != null && c.fullAddress.isEmpty)
      c.isPersonal
          ? 'Votre adresse n’est pas renseignée (fiche « Nom propre »).'
          : 'Le siège de la société n’est pas renseigné.',
    if (c != null && !c.isPersonal && c.managerName.trim().isEmpty)
      'Le gérant de la société n’est pas renseigné.',
    if (o.financing == OfferFinancing.loan && o.loanCents == null)
      'Montant du prêt non précisé : la condition suspensive sera imprécise.',
    if (o.agencyFeesPayer == AgencyFeesPayer.buyer && o.agencyFeesCents == null)
      'Montant des honoraires d’agence non précisé.',
    if (o.validUntil != null && o.validUntil!.isBefore(_day(o.date)))
      'La date de validité est antérieure à la date de l’offre.',
    if (o.recipient.trim().isEmpty)
      'Destinataire (vendeur ou agence) non précisé.',
  ];
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// Montant formaté, sans centimes s'il est rond (« 230 000 € ») ;
/// l'espace fine des milliers (U+202F), absente de Roboto, devient une
/// espace insécable ordinaire.
String _money(int cents) =>
    Money.format(cents).replaceAll(',00', '').replaceAll('\u202F', '\u00A0');

String _pct(double v) =>
    '${v.toStringAsFixed(v == v.roundToDouble() ? 0 : 2).replaceAll('.', ',')} %';

/// « la société civile immobilière » / « la SARL de famille » / vide.
String _legalForm(Company c) => switch (c.kind) {
  CompanyKind.sciIr || CompanyKind.sciIs => 'société civile immobilière',
  CompanyKind.sarlFamille => 'société à responsabilité limitée de famille',
  _ => '',
};

/// Identité de l'acquéreur, en une phrase.
String buyerIdentity(Company c) {
  if (c.isPersonal) {
    final name = c.managerName.trim();
    return c.fullAddress.isEmpty ? name : '$name, demeurant ${c.fullAddress}';
  }
  final form = _legalForm(c);
  final parts = <String>[
    c.name.trim(),
    if (form.isNotEmpty)
      c.capitalCents == null
          ? form
          : '$form au capital de ${_money(c.capitalCents!)}',
    if (c.siren.trim().isNotEmpty)
      c.rcsCity.trim().isNotEmpty
          ? 'immatriculée au RCS de ${c.rcsCity.trim()} sous le numéro '
                '${c.siren.trim()}'
          : 'SIREN ${c.siren.trim()}',
    if (c.fullAddress.isNotEmpty)
      'dont le siège social est situé ${c.fullAddress}',
    if (c.managerName.trim().isNotEmpty)
      'représentée par ${c.managerName.trim()}, en sa qualité de '
          '${c.managerTitle.trim().isEmpty ? 'gérant' : c.managerTitle.trim()}',
  ];
  return parts.join(', ');
}

/// Désignation du bien : « Immeuble de 4 lots d’une surface totale
/// d’environ 180 m² ».
String propertyDesignation(OfferDocData d) {
  final lots = d.lots;
  final o = d.opportunity;
  final lotSurface = lots.fold<double>(0, (s, l) => s + (l.surface ?? 0));
  final surface = o.surface ?? (lotSurface == 0 ? null : lotSurface);
  final count = lots.isNotEmpty ? lots.length : (o.lotCount ?? 0);
  final String what;
  if (count > 1) {
    what = 'Immeuble comprenant $count lots';
  } else if (lots.length == 1) {
    what = lots.single.type.label;
  } else {
    what = 'Bien immobilier';
  }
  return [
    what,
    if (surface != null) 'd’une surface totale d’environ ${surface.round()} m²',
    if (d.building.coOwnership) 'situé dans un immeuble en copropriété',
  ].join(', ');
}

/// Offre d'achat imprimable (PDF) et modifiable (RTF).
DocFile purchaseOfferDocFile(OfferDocData d) {
  final o = d.offer;
  final c = d.buyer;
  final opp = d.opportunity;
  final price = _money(o.priceCents);
  final blocks = <DocBlock>[
    const DocTitle('OFFRE D’ACHAT'),
    const DocCentered(
      'Proposition d’acquisition d’un bien immobilier',
      small: true,
    ),
    if (o.recipient.trim().isNotEmpty) ...[
      const DocSub('Destinataire'),
      for (final line in o.recipient.trim().split('\n'))
        if (line.trim().isNotEmpty) DocPara(line.trim()),
    ],

    const DocSection('1. L’acquéreur'),
    DocPara(
      '${c == null ? '' : buyerIdentity(c)}, ci-après dénommé'
      '${c != null && !c.isPersonal ? 'e' : ''} « l’acquéreur », déclare '
      'faire une offre ferme d’achat, aux conditions ci-après, pour le bien '
      'désigné ci-dessous.',
    ),
    if (o.substitution)
      const DocPara(
        'L’acquéreur se réserve la faculté de se substituer toute personne '
        'physique ou morale de son choix pour la signature de l’avant-contrat '
        'et de l’acte authentique ; il demeurera solidairement tenu avec le '
        'substitué des engagements résultant de la présente offre.',
      ),

    const DocSection('2. Le bien'),
    DocField('Adresse', d.address),
    DocField('Désignation', propertyDesignation(d)),
    if (d.lots.length > 1)
      DocTable(
        const ['Lot', 'Type', 'Étage', 'Surface'],
        [
          for (final l in d.lots)
            [
              l.name,
              l.type.label,
              l.floor,
              l.surface == null ? '' : '${l.surface!.round()} m²',
            ],
        ],
        const [4, 3, 2, 2],
      ),
    if (opp.askingPriceCents != null)
      DocField('Prix demandé', _money(opp.askingPriceCents!)),
    if (opp.visits.isNotEmpty)
      DocPara(
        'Le bien a été visité par l’acquéreur le '
        '${Dates.long(opp.visits.map((v) => v.date).reduce((a, b) => a.isAfter(b) ? a : b))}.',
      ),

    const DocSection('3. Prix proposé'),
    DocPara(
      'L’acquéreur offre d’acquérir le bien désigné ci-dessus au prix de '
      '$price (${NumberWords.euros(o.priceCents)}).',
      bold: true,
    ),
    DocPara(switch (o.agencyFeesPayer) {
      AgencyFeesPayer.seller =>
        'Ce prix s’entend honoraires de négociation inclus, ceux-ci étant à '
            'la charge du vendeur'
            '${o.agencyFeesCents == null ? '' : ' (${_money(o.agencyFeesCents!)})'}.',
      AgencyFeesPayer.buyer =>
        o.agencyFeesCents == null
            ? 'Ce prix s’entend net vendeur ; les honoraires de négociation '
                  'de l’agence, à la charge de l’acquéreur, s’y ajoutent.'
            : 'Ce prix s’entend net vendeur ; les honoraires de négociation '
                  'de l’agence, à la charge de l’acquéreur, s’élèvent à '
                  '${_money(o.agencyFeesCents!)}, soit un total de '
                  '${_money(o.totalCents)}.',
      AgencyFeesPayer.none =>
        'L’offre est faite directement au vendeur, sans intermédiaire : '
            'aucun honoraire de négociation n’est dû.',
    }),
    const DocPara(
      'Les frais de l’acte (droits d’enregistrement, émoluments et débours '
      'du notaire) seront à la charge de l’acquéreur, en sus du prix.',
    ),

    const DocSection('4. Financement'),
    DocPara(_financing(o)),

    const DocSection('5. Conditions suspensives'),
    const DocPara(
      'La présente offre est faite sous les conditions suspensives '
      'suivantes, qui seront reprises dans l’avant-contrat :',
    ),
    if (o.financing == OfferFinancing.loan)
      DocBullet(
        'obtention du ou des prêts décrits à l’article 4 dans un délai de '
        '${o.loanDelayDays} jours à compter de la signature de '
        'l’avant-contrat ;',
      ),
    for (final cond in o.conditions)
      if (cond.trim().isNotEmpty) DocBullet('${_lower(cond.trim())} ;'),
    const DocBullet(
      'conditions d’usage : non-exercice de tout droit de préemption ; état '
      'hypothécaire ne révélant pas d’inscription d’un montant supérieur au '
      'prix ; documents d’urbanisme ne révélant aucune servitude ni charge de '
      'nature à déprécier le bien ou à le rendre impropre à sa destination.',
    ),

    ..._calendar(o),

    const DocSection('7. Validité et suite de l’offre'),
    DocPara(
      'La présente offre est valable jusqu’au '
      '${o.validUntil == null ? '…' : Dates.long(o.validUntil!)} inclus. '
      'À défaut d’acceptation écrite du vendeur dans ce délai, elle sera '
      'caduque de plein droit, sans formalité. Toute contre-proposition du '
      'vendeur vaudra refus de la présente offre.',
    ),
    const DocPara(
      'En cas d’acceptation, les parties s’engagent à signer un avant-contrat '
      '(compromis ou promesse de vente) reprenant les conditions ci-dessus. '
      'L’acquéreur bénéficiera, le cas échéant, du délai de rétractation de '
      'dix jours prévu par l’article L.\u00A0271-1 du code de la construction et '
      'de l’habitation.',
    ),
    const DocPara(
      'Conformément à l’article 1589-1 du code civil, aucune somme n’est '
      'versée par l’acquéreur à l’occasion de la présente offre.',
    ),
    DocPara(
      'L’acquéreur fait précéder sa signature de la mention manuscrite « Bon '
      'pour offre d’achat au prix de $price ». Le vendeur, s’il accepte, '
      'date et signe en faisant précéder sa signature de la mention « Bon '
      'pour acceptation ».',
      small: true,
    ),
    DocSignatures(
      [
        DocSigner('L’acquéreur', _signerName(c)),
        const DocSigner('Le vendeur', 'Date :'),
      ],
      intro:
          'Fait${o.place.trim().isEmpty ? '' : ' à ${o.place.trim()}'}, le '
          '${Dates.long(o.date)}, en deux exemplaires.',
    ),
  ];
  return DocFile(
    title: 'Offre d’achat – ${d.address}',
    author: d.buyerName,
    blocks: blocks,
    footerNote: 'Offre d’achat – ${d.address} – ${Dates.day(o.date)}',
    initials: false,
  );
}

String _signerName(Company? c) {
  if (c == null) return '';
  if (c.isPersonal) return c.managerName.trim();
  final m = c.managerName.trim();
  return m.isEmpty ? c.name.trim() : '${c.name.trim()}\nreprésentée par $m';
}

String _lower(String s) => s.isEmpty ? s : s[0].toLowerCase() + s.substring(1);

String _financing(PurchaseOffer o) {
  if (o.financing == OfferFinancing.cash) {
    return 'L’acquéreur déclare financer cette acquisition sans recourir à un '
        'prêt. La présente offre n’est donc pas soumise à la condition '
        'suspensive d’obtention d’un prêt.';
  }
  final loan = [
    'd’un ou plusieurs prêts',
    if (o.loanCents != null)
      'd’un montant total maximal de ${_money(o.loanCents!)}',
    if (o.loanYears != null) 'd’une durée maximale de ${o.loanYears} ans',
    if (o.loanRatePct != null)
      'au taux nominal maximal de ${_pct(o.loanRatePct!)} l’an, hors '
          'assurance',
  ].join(', ');
  final down = o.downPaymentCents == null || o.downPaymentCents == 0
      ? ''
      : 'd’un apport personnel de ${_money(o.downPaymentCents!)} et ';
  return 'L’acquéreur financera cette acquisition au moyen $down$loan.';
}

List<DocBlock> _calendar(PurchaseOffer o) {
  final notary = o.notary.trim();
  final lines = [
    if (o.compromisBy != null)
      'L’avant-contrat sera signé au plus tard le '
          '${Dates.long(o.compromisBy!)}'
          '${notary.isEmpty ? '' : ', en présence de $notary, notaire de l’acquéreur'}.'
    else if (notary.isNotEmpty)
      'L’acquéreur sera assisté de son notaire, $notary.',
    if (o.deedBy != null)
      'L’acte authentique de vente sera signé au plus tard le '
          '${Dates.long(o.deedBy!)}.',
    for (final l in o.otherTerms.split('\n'))
      if (l.trim().isNotEmpty) l.trim(),
  ];
  return [
    const DocSection('6. Conditions particulières'),
    if (lines.isEmpty) const DocPara('Néant.'),
    for (final l in lines) DocPara(l),
  ];
}
