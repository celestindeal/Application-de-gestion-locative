import '../../../core/format.dart';
import '../../patrimoine/models/lease_info.dart';
import '../models/lease_contract.dart';
import 'doc_model.dart';
import 'lease_check.dart';
import 'lease_doc_data.dart';

// Rédaction du contrat selon le contrat type du décret n° 2015-587 du
// 29 mai 2015 (annexe 1 : logement nu ; annexe 2 : logement meublé), dans
// sa rédaction issue du décret n° 2026-596 du 6 juillet 2026 (en vigueur
// pour les contrats conclus ou renouvelés depuis le 1er octobre 2026).
// Les passages entre guillemets du contrat type sont repris mot pour mot.

const _neant = 'Néant';

String _orNeant(String s) => s.trim().isEmpty ? _neant : s.trim();

String _surface(double s) => s == s.roundToDouble()
    ? s.toStringAsFixed(0)
    : s
          .toStringAsFixed(2)
          .replaceAll('.', ',')
          .replaceAll(RegExp(r',?0+$'), '');

String _euros(int e) => Money.format(e * 100).replaceAll(RegExp(r',00'), '');

/// Contrat de location complet, suivi de la notice d'information.
/// L'état des lieux et l'inventaire du mobilier sont un document séparé
/// (`location/inspection/`) : le bail y renvoie.
DocFile leaseDocFile(LeaseDocData d) {
  final blocks = <DocBlock>[
    ..._header(d),
    ..._parties(d),
    ..._object(d),
    ..._duration(d),
    ..._financial(d),
    ..._works(d),
    ..._guarantees(d),
    ..._solidarity(d.colocation),
    ..._termination(d),
    ..._fees(),
    ..._conditions(d),
    ..._annexes(d),
    ..._signatures(d),
    if (d.hasNotice) ...[const DocPageBreak(), ...noticeBlocks(d.notice)],
  ];
  return DocFile(
    title: 'Contrat de location - ${d.property.name}',
    author: d.landlords.first.signatureName,
    blocks: blocks,
    footerNote: LeaseRules.contractTypeVersion,
  );
}

List<DocBlock> _header(LeaseDocData d) => [
  const DocTitle('CONTRAT DE LOCATION'),
  DocCentered(
    d.furnished
        ? 'Logement meublé à usage de résidence principale'
        : 'Logement vide à usage de résidence principale',
    bold: true,
  ),
  DocCentered(
    d.furnished
        ? '(Soumis au titre Ier bis de la loi du 6 juillet 1989 tendant à '
              'améliorer les rapports locatifs et portant modification de la '
              'loi n° 86-1290 du 23 décembre 1986)'
        : '(Soumis au titre Ier de la loi du 6 juillet 1989 tendant à '
              'améliorer les rapports locatifs et portant modification de la '
              'loi n° 86-1290 du 23 décembre 1986)',
    small: true,
  ),
  DocCentered(
    'Établi selon le contrat type figurant à l’annexe '
    '${d.furnished ? '2' : '1'} du décret n° 2015-587 du 29 mai 2015, dans '
    'sa rédaction issue du décret n° 2026-596 du 6 juillet 2026.',
    small: true,
  ),
];

List<DocBlock> _parties(LeaseDocData d) {
  final out = <DocBlock>[
    const DocSection('I. Désignation des parties'),
    const DocPara('Le présent contrat est conclu entre les soussignés :'),
  ];
  final landlords = d.landlords;
  for (final (k, l) in landlords.indexed) {
    if (landlords.length > 1) {
      out.add(DocPara('Bailleur n° ${k + 1} :', bold: true));
    }
    for (final (label, value) in l.lines) {
      out.add(DocBullet('$label : $value'));
    }
  }
  out
    ..add(
      DocPara(
        'désigné${landlords.length > 1 ? 's' : ''} ci-après « le bailleur » ;',
      ),
    )
    ..add(
      const DocField('Le cas échéant, représenté par le mandataire', _neant),
    );
  for (final (k, t) in d.tenants.indexed) {
    if (d.tenants.length > 1) {
      out.add(DocPara('Locataire n° ${k + 1} :', bold: true));
    }
    final birth = [
      if (t.birthDate != null) 'le ${Dates.day(t.birthDate!)}',
      if (t.birthPlace.trim().isNotEmpty) 'à ${t.birthPlace.trim()}',
    ].join(' ');
    out.add(DocBullet('Nom et prénom : ${t.formalName}'));
    if (birth.isNotEmpty) out.add(DocBullet('Né(e) $birth', level: 1));
    if (t.phone.trim().isNotEmpty) {
      out.add(DocBullet('Téléphone portable : ${t.phone.trim()}', level: 1));
    }
    if (t.email.trim().isNotEmpty) {
      out.add(DocBullet('Adresse électronique : ${t.email.trim()}', level: 1));
    }
  }
  out
    ..add(
      DocPara(
        'désigné${d.tenants.length > 1 ? 's' : ''} ci-après « le locataire »'
        '${d.colocation ? ' (colocation à bail unique)' : ''} ;',
      ),
    )
    ..add(const DocPara('Il a été convenu ce qui suit :'));
  return out;
}

List<DocBlock> _object(LeaseDocData d) {
  final p = d.property;
  final dw = d.dwelling;
  final bi = d.buildingInfo;
  final location = [
    p.fullAddress,
    if (dw.buildingPart.trim().isNotEmpty) 'bâtiment ${dw.buildingPart.trim()}',
    if (dw.staircase.trim().isNotEmpty) 'escalier ${dw.staircase.trim()}',
    if (p.floor.trim().isNotEmpty) 'étage ${p.floor.trim()}',
    if (p.door.trim().isNotEmpty) 'porte ${p.door.trim()}',
  ].join(', ');
  final year = d.building?.constructionYear;
  String mode(String m, String split) => m == 'collectif' || m == 'collective'
      ? '$m – modalités de répartition de la consommation du locataire : '
            '${split.trim()}'
      : m;
  final dpe = [
    'classe ${d.dpeClass}',
    if (dw.dpeNumber.trim().isNotEmpty) 'diagnostic n° ${dw.dpeNumber.trim()}',
    if (dw.dpeDate != null) 'établi le ${Dates.day(dw.dpeDate!)}',
  ].join(', ');
  return [
    const DocSection('II. Objet du contrat'),
    const DocPara(
      "Le présent contrat a pour objet la location d'un logement ainsi "
      'déterminé :',
    ),
    const DocSub('A. Consistance du logement'),
    DocBullet('Localisation du logement : $location'),
    DocBullet(
      'Identifiant fiscal du logement : ${dw.fiscalId.replaceAll(' ', '')}',
    ),
    DocBullet(
      "Type d'habitat : "
      '${bi.collective == true ? 'immeuble collectif' : 'individuel'}',
    ),
    DocBullet(
      "Régime juridique de l'immeuble : "
      '${d.building?.coOwnership == true ? 'copropriété' : 'mono propriété'}',
    ),
    DocBullet(
      'Période de construction : ${d.constructionPeriod}'
      '${year == null ? '' : ' (construit en $year)'}',
    ),
    DocBullet('Surface habitable : ${_surface(p.surface!)} m²'),
    DocBullet('Nombre de pièces principales : ${p.rooms}'),
    DocBullet('Autres parties du logement : ${_orNeant(p.otherParts)}'),
    DocBullet("Éléments d'équipements du logement : ${d.equipmentText}"),
    DocBullet(
      'Modalité de production de chauffage : '
      '${mode(d.heatingMode, dw.heatingSplit)}',
    ),
    DocBullet(
      "Modalité de production d'eau chaude sanitaire : "
      '${mode(d.hotWaterMode, dw.hotWaterSplit)}',
    ),
    if (d.furnished)
      const DocBullet(
        'Mobilier : le logement est loué meublé ; la liste et l’état du '
        'mobilier figurent dans l’inventaire et état détaillé du mobilier '
        'annexé au présent contrat.',
      ),
    const DocBullet(
      'Rappel : un logement décent doit respecter les critères minimaux de '
      'performance suivants :',
    ),
    const DocPara('a) En France métropolitaine :'),
    DocBullet(
      'i) A compter du 1er janvier 2025, le niveau de performance minimal '
      '${d.furnished ? '' : 'du logement '}correspond à la classe F du DPE ;',
      level: 1,
    ),
    DocBullet(
      'ii) A compter du 1er janvier 2028, le niveau de performance minimal '
      '${d.furnished ? '' : 'du logement '}correspond à la classe E du DPE ;',
      level: 1,
    ),
    DocBullet(
      'iii) A compter du 1er janvier 2034, le niveau de performance minimal '
      '${d.furnished ? '' : 'du logement '}correspond à la classe D du DPE.',
      level: 1,
    ),
    const DocPara(
      'b) En Guadeloupe, en Martinique, en Guyane, à La Réunion et à '
      'Mayotte :',
    ),
    const DocBullet(
      'i) A compter du 1er janvier 2028, le niveau de performance minimal du '
      'logement correspond à la classe F du DPE ;',
      level: 1,
    ),
    const DocBullet(
      'ii) A compter du 1er janvier 2031, le niveau de performance minimal du '
      'logement correspond à la classe E du DPE.',
      level: 1,
    ),
    const DocPara(
      "La consommation d'énergie finale et le niveau de performance du "
      'logement sont déterminés selon la méthode du diagnostic de performance '
      "énergétique mentionné à l'article L. 126-26 du code de la construction "
      "et de l'habitation.",
    ),
    DocBullet('Niveau de performance du logement : $dpe'),
    const DocSub('B. Destination des locaux'),
    DocPara(
      d.lease.contract.mixedUse
          ? 'Usage mixte professionnel et d’habitation à titre de résidence '
                'principale'
          : 'Usage d’habitation à titre de résidence principale',
    ),
    if (bi.mainResidenceEasement)
      const DocPara(
        'Logement soumis à la servitude de résidence principale '
        '(art. L. 151-14-1 du code de l’urbanisme) : le logement objet du '
        "présent contrat est soumis à l'obligation prévue à l'article "
        "L. 151-14-1 du code de l'urbanisme ; il est à usage exclusif de "
        "résidence principale, au sens de l'article 2 de la loi du 6 juillet "
        '1989 susmentionnée.',
      ),
    const DocSub(
      "C. Désignation des locaux et équipements accessoires de l'immeuble à "
      'usage privatif du locataire',
    ),
    DocPara(_orNeant(p.privateAnnexes)),
    const DocSub(
      "D. Énumération des locaux, parties, équipements et accessoires de "
      "l'immeuble à usage commun",
    ),
    DocPara(_orNeant(p.commonAreas)),
    const DocSub(
      "E. Équipement d'accès aux technologies de l'information et de la "
      'communication',
    ),
    DocPara(_orNeant(p.itAccess)),
  ];
}

List<DocBlock> _duration(LeaseDocData d) {
  final c = d.lease.contract;
  final renewal = d.threeYearLandlord ? '3' : '6';
  final out = <DocBlock>[
    const DocSection('III. Date de prise d’effet et durée du contrat'),
    const DocPara(
      'La durée du contrat et sa date de prise d’effet sont ainsi définies :',
    ),
    DocField(
      'A. Date de prise d’effet du contrat',
      Dates.day(d.lease.startDate),
    ),
    DocField('B. Durée du contrat', durationLabel(d.durationMonths)),
  ];
  if (!d.furnished) {
    if (d.reducedLease) {
      out.add(
        DocField(
          'C. Événement et raison justifiant la durée réduite du contrat de '
          'location',
          c.reducedDurationEvent.trim(),
        ),
      );
    }
    out.add(
      DocPara(
        "En l'absence de proposition de renouvellement du contrat, celui-ci "
        'est, à son terme, reconduit tacitement pour $renewal ans et dans les '
        'mêmes conditions. Le locataire peut mettre fin au bail à tout '
        'moment, après avoir donné congé. Le bailleur, quant à lui, peut '
        'mettre fin au bail à son échéance et après avoir donné congé, soit '
        'pour reprendre le logement en vue de l’occuper lui-même ou une '
        'personne de sa famille, soit pour le vendre, soit pour un motif '
        'sérieux et légitime.',
      ),
    );
    final tense = d.buildingInfo.tenseZone == true;
    out.add(
      DocPara(
        tense
            ? 'Rappel : le logement étant situé dans une zone tendue, le congé '
                  'délivré par le locataire est soumis à un délai de préavis '
                  "d'un mois (article 15 de la loi du 6 juillet 1989). Le "
                  'congé délivré par le bailleur doit l’être au moins six mois '
                  'avant le terme du contrat.'
            : 'Rappel : le congé délivré par le locataire est soumis à un '
                  'délai de préavis de trois mois, réduit à un mois dans les '
                  "cas prévus par l'article 15 de la loi du 6 juillet 1989 "
                  "(notamment obtention d'un premier emploi, mutation, perte "
                  "d'emploi ou nouvel emploi consécutif à une perte d'emploi, "
                  'état de santé justifiant un changement de domicile, '
                  "bénéficiaire du revenu de solidarité active ou de "
                  "l'allocation aux adultes handicapés, attribution d'un "
                  'logement social). Le congé délivré par le bailleur doit '
                  'l’être au moins six mois avant le terme du contrat.',
        small: true,
      ),
    );
    if (!d.threeYearLandlord) {
      out.add(
        const DocPara(
          'Le bailleur, personne morale autre qu’une société civile '
          'constituée exclusivement entre parents et alliés jusqu’au '
          'quatrième degré inclus, ne peut pas donner congé pour reprendre '
          "le logement (article 13 de la loi du 6 juillet 1989).",
          small: true,
        ),
      );
    }
  } else if (d.studentLease) {
    out.add(
      const DocPara(
        'Les contrats de locations meublées consenties à un étudiant pour une '
        'durée de neuf mois ne sont pas reconduits tacitement à leur terme et '
        'le locataire peut mettre fin au bail à tout moment, après avoir '
        'donné congé. Le bailleur peut, quant à lui, mettre fin au bail à son '
        'échéance et après avoir donné congé.',
      ),
    );
  } else {
    out
      ..add(
        const DocPara(
          "A l'exception des locations consenties à un étudiant pour une durée "
          'de neuf mois, les contrats de location de logements meublés sont '
          'reconduits tacitement à leur terme pour une durée d’un an et dans '
          'les mêmes conditions. Le locataire peut mettre fin au bail à tout '
          'moment, après avoir donné congé. Le bailleur peut, quant à lui, '
          'mettre fin au bail à son échéance et après avoir donné congé, soit '
          'pour reprendre le logement en vue de l’occuper lui-même ou une '
          'personne de sa famille, soit pour le vendre, soit pour un motif '
          'sérieux et légitime.',
        ),
      )
      ..add(
        const DocPara(
          'Rappel : le congé délivré par le locataire est soumis à un délai de '
          "préavis d'un mois ; le congé délivré par le bailleur doit l’être au "
          'moins trois mois avant le terme du contrat et être motivé '
          "(article 25-8 de la loi du 6 juillet 1989).",
          small: true,
        ),
      );
  }
  return out;
}

List<DocBlock> _financial(LeaseDocData d) {
  final l = d.lease;
  final c = l.contract;
  final dw = d.dwelling;
  final hasCharges = l.chargesCents > 0;
  final chargesLabel = l.chargesFlat
      ? 'forfait de charges'
      : 'provisions sur charges';
  final chargesAmountLabel = l.chargesFlat
      ? 'Montant du forfait de charges'
      : 'Montant des provisions sur charges';
  final out = <DocBlock>[
    const DocSection('IV. Conditions financières'),
    const DocPara(
      'Les parties conviennent des conditions financières suivantes :',
    ),
    const DocSub('A. Loyer'),
    const DocPara('1° Fixation du loyer initial :', bold: true),
    DocField(
      'a) Montant du loyer mensuel',
      '${Money.format(l.rentCents)} hors charges',
    ),
  ];
  final tense = d.buildingInfo.tenseZone == true;
  out.addAll([
    const DocPara(
      'b) Modalités particulières de fixation initiale du loyer applicables '
      'dans certaines zones tendues :',
    ),
    DocBullet(
      'le loyer du logement objet du présent contrat est soumis au décret '
      "fixant annuellement le montant maximum d'évolution des loyers à la "
      'relocation : ${tense ? 'Oui' : 'Non'} ;',
    ),
    const DocBullet(
      'le loyer du logement objet du présent contrat est soumis au loyer de '
      'référence majoré fixé par arrêté préfectoral : Non.',
    ),
  ]);
  if (tense) {
    out.addAll([
      const DocPara(
        'Rappel : en application de ce décret, le loyer d’un nouveau contrat '
        'ne peut excéder le dernier loyer appliqué au précédent locataire, '
        'révisé dans la limite de la variation de l’indice de référence des '
        'loyers, sauf dans les cas prévus par ce décret.',
        small: true,
      ),
    ]);
  }
  out.add(
    const DocPara('c) Informations relatives au loyer du dernier locataire :'),
  );
  if (c.previousTenantRecent == true) {
    out.addAll([
      DocBullet(
        'montant du dernier loyer acquitté par le précédent locataire : '
        '${Money.format(l.previousRentCents ?? 0)} hors charges ;',
      ),
      DocBullet(
        'date de versement : '
        '${c.previousRentPaidDate == null ? _neant : Dates.day(c.previousRentPaidDate!)} ;',
      ),
      DocBullet(
        'date de la dernière révision du loyer : '
        '${c.previousRentRevisionDate == null ? _neant : Dates.day(c.previousRentRevisionDate!)}.',
      ),
    ]);
  } else {
    out.add(
      const DocBullet(
        'Sans objet (pas de précédent locataire ou départ depuis plus de '
        '18 mois).',
      ),
    );
  }
  out.add(const DocPara('2° Modalités de révision :', bold: true));
  if (d.revisionForbidden) {
    out.add(
      const DocPara(
        'Le logement étant classé F ou G au diagnostic de performance '
        'énergétique, le loyer ne peut faire l’objet ni d’une révision ni '
        'd’une majoration (articles 17-1 et 17-2 de la loi du 6 juillet '
        '1989).',
      ),
    );
  } else if (!c.rentRevision) {
    out.add(
      const DocPara('Néant : le loyer ne fait l’objet d’aucune révision.'),
    );
  } else {
    out.addAll([
      DocField(
        'a) Date de révision',
        c.revisionDate.trim().isEmpty
            ? 'chaque année, à la date anniversaire de la prise d’effet du '
                  'contrat'
            : c.revisionDate.trim(),
      ),
      DocField(
        "b) Date ou trimestre de référence de l'IRL",
        '${l.irlQuarter.trim()}'
            '${l.irlValue == null ? '' : ' (valeur : ${Pct.toInput(l.irlValue!)})'}',
      ),
      const DocPara(
        'Le loyer est révisé selon la variation de l’indice de référence des '
        "loyers publié par l'INSEE, dans les conditions de l'article 17-1 de "
        'la loi du 6 juillet 1989.',
        small: true,
      ),
    ]);
  }

  out
    ..add(const DocSub('B. Charges récupérables'))
    ..add(
      DocField(
        '1. Modalité de règlement des charges récupérables',
        !hasCharges
            ? 'Néant : aucune charge récupérable n’est réclamée au locataire'
            : l.chargesFlat
            ? 'récupération des charges par le bailleur sous la forme d’un '
                  'forfait'
            : 'provisions sur charges avec régularisation annuelle',
      ),
    );
  if (hasCharges) {
    out.add(
      DocField(
        '2. $chargesAmountLabel',
        '${Money.format(l.chargesCents)} par mois',
      ),
    );
    if (l.chargesFlat) {
      out.add(
        const DocField(
          '3. Modalités de révision du forfait de charges',
          'le forfait est révisé chaque année aux mêmes conditions que le '
              'loyer principal ; son montant ne doit pas être manifestement '
              'disproportionné au regard des charges dont le locataire '
              'ne s’acquitte pas directement',
        ),
      );
    }
  }
  // Lettres fixes du contrat type (annexe 1 : C contribution, D assurance
  // colocation, E paiement, F renouvellement, G énergie ; annexe 2 : C
  // assurance colocation, D paiement, E renouvellement, F énergie).
  final nu = !d.furnished;
  if (nu) {
    out.add(
      DocField(
        'C. Contribution pour le partage des économies de charges',
        _orNeant(c.savingsContribution),
      ),
    );
  }
  if (d.colocation) {
    out.add(
      DocField(
        '${nu ? 'D' : 'C'}. En cas de colocation, souscription par le bailleur d’une '
            'assurance pour le compte des colocataires',
        'Non',
      ),
    );
  }
  final contribution = !d.furnished && c.savingsContribution.trim().isNotEmpty
      ? ' + contribution pour le partage des économies de charges'
      : '';
  out.addAll([
    DocSub('${nu ? 'E' : 'D'}. Modalités de paiement'),
    const DocBullet('Périodicité du paiement : mensuelle ;'),
    DocBullet(
      'Paiement ${c.paidInArrears ? 'à terme échu' : 'à échoir (d’avance)'} ;',
    ),
    DocBullet(
      'Date de paiement : le ${l.dueDay == 1 ? '1er' : l.dueDay} de chaque '
      'mois ;',
    ),
    if (c.paymentPlace.trim().isNotEmpty)
      DocBullet('Lieu de paiement : ${c.paymentPlace.trim()} ;'),
    DocBullet('Mode de paiement : ${l.paymentMethod.trim()} ;'),
    DocBullet(
      'Montant total dû à la première échéance de paiement pour une période '
      'complète de location : loyer ${Money.format(l.rentCents)}'
      '${hasCharges ? ' + $chargesLabel ${Money.format(l.chargesCents)}' : ''}'
      '$contribution = ${Money.format(l.totalCents)}.',
    ),
    if (d.firstMonthProrated)
      DocBullet(
        'Montant du premier versement (entrée le '
        '${Dates.day(l.startDate)}, au prorata des jours d’occupation du '
        'premier mois) : ${Money.format(d.firstPaymentCents)}.',
      ),
    DocSub('${nu ? 'G' : 'F'}. Dépenses énergétiques (pour information)'),
    DocPara(
      "Montant estimé des dépenses annuelles d'énergie pour un usage standard "
      "de l'ensemble des usages énumérés dans le diagnostic de performance "
      "énergétique (chauffage, refroidissement, production d'eau chaude "
      "sanitaire, éclairage et auxiliaires de chauffage, de refroidissement, "
      "d'eau chaude sanitaire et de ventilation) mentionné à l'article "
      "L. 126-26 du code de la construction et de l'habitation : entre "
      '${_euros(dw.energyCostMinEuros ?? 0)} et '
      '${_euros(dw.energyCostMaxEuros ?? 0)} par an (estimation réalisée à '
      'partir des prix énergétiques de référence de l’année : '
      '${dw.energyPriceYear}).',
    ),
  ]);
  return out;
}

List<DocBlock> _works(LeaseDocData d) {
  final l = d.lease;
  final c = l.contract;
  final amount = c.worksAmountCents == null || c.worksAmountCents == 0
      ? ''
      : ' – montant : ${Money.format(c.worksAmountCents!)}';
  return [
    const DocSection('V. Travaux'),
    DocField(
      "A. Montant et nature des travaux d'amélioration ou de mise en "
          'conformité avec les caractéristiques de décence effectués depuis la '
          'fin du dernier contrat de location ou depuis le dernier '
          'renouvellement',
      '${_orNeant(l.worksDescription)}$amount',
    ),
    DocField(
      'B. Majoration du loyer en cours de bail consécutive à des travaux '
      "d'amélioration entrepris par le bailleur"
      '${d.furnished ? ' ou d’acquisitions d’équipements' : ''}',
      _orNeant(c.landlordWorksIncrease),
    ),
    DocField(
      'C. Diminution de loyer en cours de bail consécutive à des travaux '
      'entrepris par le locataire',
      _orNeant(c.tenantWorksDecrease),
    ),
  ];
}

List<DocBlock> _guarantees(LeaseDocData d) {
  final l = d.lease;
  final c = l.contract;
  return [
    const DocSection('VI. Garanties'),
    DocField(
      'Montant du dépôt de garantie de l’exécution des obligations du '
      'locataire',
      l.depositCents == 0 ? _neant : Money.format(l.depositCents),
    ),
    if (l.depositCents > 0)
      const DocPara(
        'Le dépôt de garantie est restitué dans un délai maximal d’un mois à '
        'compter de la remise des clés par le locataire lorsque l’état des '
        'lieux de sortie est conforme à l’état des lieux d’entrée, et de deux '
        'mois dans le cas contraire, déduction faite des sommes restant dues '
        'au bailleur. À défaut de restitution dans ces délais, le dépôt de '
        'garantie restant dû est majoré d’une somme égale à 10 % du loyer '
        'mensuel en principal pour chaque période mensuelle commencée en '
        'retard (article 22 de la loi du 6 juillet 1989).',
        small: true,
      ),
    switch (c.guarantee) {
      GuaranteeType.none => const DocField('Cautionnement', _neant),
      GuaranteeType.person => DocField(
        'Cautionnement',
        '${c.guarantorName.trim()}, demeurant ${c.guarantorAddress.trim()}, '
            'se porte caution des obligations du locataire dans les termes de '
            "l'acte de cautionnement joint au présent contrat.",
      ),
      GuaranteeType.visale => DocField(
        'Cautionnement',
        'garantie Visale (Action Logement)'
            '${c.guaranteeOrganization.trim().isEmpty ? '' : ' – ${c.guaranteeOrganization.trim()}'}',
      ),
      GuaranteeType.organization => DocField(
        'Cautionnement',
        _orNeant(c.guaranteeOrganization),
      ),
    },
  ];
}

List<DocBlock> _solidarity(bool colocation) => !colocation
    ? const [
        DocSection('VII. Clause de solidarité'),
        DocPara('Néant (locataire unique).'),
      ]
    : const [
        DocSection('VII. Clause de solidarité'),
        DocPara(
          'Modalités particulières des obligations en cas de pluralité de '
          'locataires : les locataires sont tenus solidairement et indivisiblement '
          'de l’exécution de l’ensemble des obligations du présent contrat, '
          'notamment du paiement du loyer, des charges et des réparations '
          'locatives.',
        ),
        DocPara(
          'Conformément à l’article 8-1 de la loi du 6 juillet 1989, la solidarité '
          'd’un colocataire sortant et celle de la personne qui s’est portée '
          'caution pour lui prennent fin à la date d’effet de son congé '
          'régulièrement délivré lorsqu’un nouveau colocataire figure au bail ; à '
          'défaut, elles s’éteignent au plus tard à l’expiration d’un délai de six '
          'mois après la date d’effet du congé.',
          small: true,
        ),
      ];

List<DocBlock> _termination(LeaseDocData d) {
  final c = d.lease.contract;
  final easement = d.buildingInfo.mainResidenceEasement;
  final optional = <String>[
    if (c.clauseInsurance)
      'pour la non-souscription par le locataire d’une assurance des risques '
          'locatifs, cette clause ne produisant effet qu’un mois après un '
          'commandement demeuré infructueux ;',
    if (c.clauseNuisance)
      'pour le non-respect de l’obligation d’user paisiblement des locaux '
          'loués, résultant de troubles de voisinage constatés par une '
          'décision de justice passée en force de chose jugée ;',
    if (easement && c.clauseMainResidence)
      'le logement étant soumis à l’obligation prévue à l’article L. 151-14-1 '
          'du code de l’urbanisme, pour le non-respect de l’obligation de '
          'l’occuper exclusivement à titre de résidence principale ; dans ce '
          'cas, la clause ne peut produire effet qu’à l’expiration d’un délai '
          'de mise en demeure fixé par le maire conformément au II de '
          'l’article L. 481-4 du code de l’urbanisme ;',
  ];
  return [
    const DocSection('VIII. Clause résolutoire'),
    const DocPara(
      'Le contrat de location est résilié de plein droit pour défaut de '
      'paiement du loyer ou des charges aux termes convenus ou pour non '
      'versement du dépôt de garantie. La clause de résiliation de plein droit '
      'ne produit effet que six semaines après la date d’un commandement de '
      'payer demeuré infructueux.',
    ),
    if (optional.isNotEmpty) ...[
      const DocPara(
        'Modalités de résiliation de plein droit du contrat pour des motifs '
        'autres que le défaut de paiement du loyer ou des charges ou le non '
        'versement du dépôt de garantie : le contrat est également résilié de '
        'plein droit',
      ),
      for (var i = 0; i < optional.length; i++)
        DocBullet(
          i == optional.length - 1
              ? '${optional[i].substring(0, optional[i].length - 2)}.'
              : optional[i],
        ),
    ],
  ];
}

List<DocBlock> _fees() => const [
  DocSection('IX. Honoraires de location'),
  DocPara('Contrat conclu directement entre les parties : aucun honoraire.'),
];

List<DocBlock> _conditions(LeaseDocData d) => [
  const DocSection('X. Autres conditions particulières'),
  DocPara(_orNeant(d.lease.specialConditions)),
];

List<DocBlock> _annexes(LeaseDocData d) {
  final items = annexChecklist(d).where((a) => a.inLease).toList();
  bool has(String k) => items.any((a) => a.key == k);
  final diag = [
    for (final k in [
      'dpe',
      'plomb',
      'amiante',
      'electricite',
      'gaz',
      'erp',
      'bruit',
    ])
      if (has(k)) items.firstWhere((a) => a.key == k),
  ];
  final dpeLine = d.dwelling.dpeNumber.trim().isEmpty
      ? 'un diagnostic de performance énergétique'
      : 'un diagnostic de performance énergétique (n° '
            '${d.dwelling.dpeNumber.trim()})';
  String diagLabel(AnnexItem a) => switch (a.key) {
    'dpe' => dpeLine,
    'plomb' =>
      "un constat de risque d'exposition au plomb (immeuble construit avant "
          'le 1er janvier 1949)',
    'amiante' =>
      "une copie d'un état mentionnant l'absence ou la présence de matériaux "
          "ou de produits de la construction contenant de l'amiante",
    'electricite' =>
      "un état de l'installation intérieure d'électricité, dont l'objet est "
          "d'évaluer les risques pouvant porter atteinte à la sécurité des "
          'personnes',
    'gaz' =>
      "un état de l'installation intérieure de gaz, dont l'objet est "
          "d'évaluer les risques pouvant porter atteinte à la sécurité des "
          'personnes',
    'erp' => 'un état des risques',
    'bruit' =>
      "un document d'information relatif à la situation du logement dans une "
          "zone d'exposition au bruit d'un aérodrome",
    _ => a.label,
  };
  // Lettres fixes de la rubrique XI du contrat type.
  return [
    const DocSection('XI. Annexes'),
    const DocPara(
      'Sont annexées et jointes au contrat de location les pièces suivantes :',
    ),
    if (has('reglement'))
      DocPara(
        'A. Un extrait du règlement concernant la destination de '
        "l'immeuble, la jouissance et l'usage des parties privatives et "
        'communes, et précisant la quote-part afférente au lot loué dans '
        'chacune des catégories de charges',
      ),
    const DocPara('B. Un dossier de diagnostic technique comprenant :'),
    for (final a in diag) DocBullet('${diagLabel(a)} ;'),
    DocPara(
      "C. Une notice d'information relative aux droits et obligations "
      'des locataires et des bailleurs',
    ),
    DocPara(
      d.furnished
          ? 'D. Un état des lieux, un inventaire et un état détaillé du '
                'mobilier'
          : 'D. Un état des lieux',
    ),
    if (has('permis'))
      DocPara(
        d.buildingInfo.rentalPermit == RentalPermit.authorization
            ? 'E. Une autorisation préalable de mise en location'
                  '${d.buildingInfo.rentalPermitRef.trim().isEmpty ? '' : ' (${d.buildingInfo.rentalPermitRef.trim()})'}'
            : 'E. Le récépissé de la déclaration de mise en location'
                  '${d.buildingInfo.rentalPermitRef.trim().isEmpty ? '' : ' (${d.buildingInfo.rentalPermitRef.trim()})'}',
      ),
    if (d.lease.contract.guarantee == GuaranteeType.person)
      const DocPara('Est également joint : l’acte de cautionnement.'),
  ];
}

List<DocBlock> _signatures(LeaseDocData d) {
  final c = d.lease.contract;
  return [
    DocSignatures(
      intro: c.electronicSignature
          ? 'Fait le ${Dates.day(d.signDate)}, signé électroniquement par les '
                'parties.'
          : 'Fait à ${c.signPlace.trim()}, le ${Dates.day(d.signDate)}, en '
                '${d.copies} exemplaires originaux, dont un remis à chaque '
                'partie.',
      [
        for (final l in d.landlords)
          DocSigner(l.signatureTitle, l.signatureName),
        for (final t in d.tenants)
          DocSigner(
            d.colocation ? 'Le colocataire' : 'Le locataire',
            t.formalName,
          ),
      ],
    ),
  ];
}

/// Acte de cautionnement (caution personne physique), à faire signer par
/// la caution avec un exemplaire du bail.
DocFile guaranteeActDocFile(LeaseDocData d) {
  final l = d.lease;
  final c = l.contract;
  final landlordNames = d.landlords.map((x) => x.signatureName).join(', ');
  final tenantNames = d.tenants.map((t) => t.formalName).join(', ');
  final revision = d.revisionForbidden
      ? 'loyer non révisable (logement classé F ou G au DPE)'
      : !c.rentRevision
      ? 'loyer non révisable'
      : 'révision annuelle '
            '${c.revisionDate.trim().isEmpty ? 'à la date anniversaire du contrat' : '(${c.revisionDate.trim()})'} '
            'selon la variation de l’indice de référence des loyers publié '
            'par l’INSEE, indice de référence : ${l.irlQuarter.trim()}'
            '${l.irlValue == null ? '' : ' (valeur : ${Pct.toInput(l.irlValue!)})'}';
  final duration = c.guarantorOpenEnded
      ? 'à durée indéterminée'
      : 'pour une durée de ${c.guarantorDuration.trim()}';
  final max = Money.format(c.guarantorMaxCents ?? 0);
  return DocFile(
    title: 'Acte de cautionnement - ${d.property.name}',
    author: landlordNames,
    footerNote:
        'Acte de cautionnement – article 22-1 de la loi n° 89-462 du '
        '6 juillet 1989',
    initials: false,
    blocks: [
      const DocTitle('ACTE DE CAUTIONNEMENT'),
      const DocCentered(
        '(article 22-1 de la loi n° 89-462 du 6 juillet 1989)',
        small: true,
      ),
      const DocSection('La caution'),
      DocField('Nom et prénom', c.guarantorName.trim()),
      DocField('Domicile', c.guarantorAddress.trim()),
      const DocSection('Le bail garanti'),
      DocField('Bailleur', landlordNames),
      DocField('Locataire(s)', tenantNames),
      DocField('Logement', d.property.fullAddress),
      DocField(
        'Contrat',
        'bail ${d.furnished ? 'meublé' : 'vide'} à usage de résidence '
            'principale prenant effet le ${Dates.day(l.startDate)}, pour une '
            'durée de ${durationLabel(d.durationMonths)}',
      ),
      DocField(
        'Montant du loyer',
        '${Money.format(l.rentCents)} par mois hors charges'
            '${l.chargesCents > 0 ? ', ${l.chargesFlat ? 'forfait' : 'provisions'} sur charges ${Money.format(l.chargesCents)} par mois' : ''}',
      ),
      DocField('Conditions de révision du loyer', revision),
      const DocSection('Engagement de la caution'),
      DocPara(
        'Je soussigné(e) ${c.guarantorName.trim()} déclare me porter caution '
        'solidaire de $tenantNames, au profit de $landlordNames, pour le '
        'paiement du loyer, des charges, des réparations locatives, des '
        'indemnités d’occupation et des frais éventuels de procédure dus au '
        'titre du bail ci-dessus désigné, ainsi que de ses révisions.',
      ),
      DocPara(
        'Mon engagement est souscrit $duration, dans la limite d’un montant '
        'maximal de $max. J’ai pleinement connaissance de la nature et de '
        'l’étendue de l’obligation que je contracte : en cas de défaillance '
        'du locataire, je devrai payer à sa place les sommes ci-dessus, dans '
        'cette limite.',
        bold: true,
      ),
      const DocSection(
        'Reproduction de l’avant-dernier alinéa de l’article 22-1',
      ),
      const DocPara(
        '« Lorsque le cautionnement d’obligations résultant d’un contrat de '
        'location conclu en application du présent titre ne comporte aucune '
        'indication de durée ou lorsque la durée du cautionnement est stipulée '
        'indéterminée, la caution peut le résilier unilatéralement. La '
        'résiliation prend effet au terme du contrat de location, qu’il '
        's’agisse du contrat initial ou d’un contrat reconduit ou renouvelé, '
        'au cours duquel le bailleur reçoit notification de la résiliation. »',
      ),
      const DocPara(
        'Le bailleur remet à la caution un exemplaire du contrat de location.',
        small: true,
      ),
      DocSignatures(
        intro: c.electronicSignature
            ? 'Fait le ${Dates.day(d.signDate)}, signé électroniquement.'
            : 'Fait à ${c.signPlace.trim()}, le ${Dates.day(d.signDate)}, en '
                  '${1 + d.landlords.length} exemplaires originaux, dont un '
                  'remis à chaque signataire.',
        [
          DocSigner('La caution', c.guarantorName.trim()),
          for (final x in d.landlords)
            DocSigner(x.signatureTitle, x.signatureName),
        ],
      ),
    ],
  );
}

/// Notice d'information (texte officiel stocké dans `assets/lease/`) en
/// blocs de document. Balisage minimal du fichier : « # » titre centré,
/// « ## » rubrique, « ### » sous-rubrique, « #### » intertitre en gras,
/// « - » puce, « > » mention en petits caractères ; ligne vide = nouveau
/// paragraphe. Le texte lui-même n'est jamais modifié.
List<DocBlock> noticeBlocks(String raw) {
  final out = <DocBlock>[];
  final lines = raw.replaceAll('\r\n', '\n').split('\n');
  for (final line in lines) {
    final l = line.trimRight();
    if (l.trim().isEmpty || l.trimLeft().startsWith('//')) continue;
    if (l.startsWith('#### ')) {
      out.add(DocPara(l.substring(5).trim(), bold: true));
    } else if (l.startsWith('### ')) {
      out.add(DocSub(l.substring(4).trim()));
    } else if (l.startsWith('## ')) {
      out.add(DocSection(l.substring(3).trim()));
    } else if (l.startsWith('# ')) {
      out.add(DocCentered(l.substring(2).trim(), bold: true));
    } else if (l.startsWith('  - ')) {
      out.add(DocBullet(l.substring(4).trim(), level: 1));
    } else if (l.startsWith('- ')) {
      out.add(DocBullet(l.substring(2).trim()));
    } else if (l.startsWith('> ')) {
      out.add(DocPara(l.substring(2).trim(), small: true));
    } else {
      out.add(DocPara(l.trim()));
    }
  }
  return out;
}
