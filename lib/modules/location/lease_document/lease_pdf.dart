import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/format.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/models/property.dart';
import '../models/lease.dart';
import '../models/tenant.dart';
import '../receipts/receipt_pdf.dart';

/// Tout ce qu'il faut pour rédiger le contrat de bail.
class LeaseDocData {
  const LeaseDocData({
    required this.lease,
    required this.property,
    required this.tenants,
    required this.issuer,
    this.building,
    this.companyLandlord = false,
    this.companyForm = '',
    this.companySiren = '',
    this.landlordEmail = '',
  });

  final Lease lease;
  final Property property;
  final Building? building;
  final List<Tenant> tenants;

  /// Bailleur : la personne en nom propre, ou la société (et son gérant).
  final ReceiptIssuer issuer;
  final bool companyLandlord;

  /// Forme de la société (SCI…) et SIREN, vides en nom propre.
  final String companyForm;
  final String companySiren;
  final String landlordEmail;

  bool get furnished => property.furnished;

  /// « SCI Les Tilleuls » : forme ajoutée si le nom ne la contient pas.
  String get landlordName {
    final name = issuer.name.trim();
    if (companyForm.isEmpty ||
        name.toUpperCase().startsWith(companyForm.toUpperCase())) {
      return name;
    }
    return '$companyForm $name';
  }

  int get durationMonths => lease.effectiveDurationMonths(
    furnished: furnished,
    companyLandlord: companyLandlord,
  );

  String get fileName {
    String clean(String s) => s.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    final who = tenants.isEmpty ? '' : '_${clean(tenants.first.lastName)}';
    return 'Bail_${clean(property.name)}$who.pdf';
  }
}

/// Valeur à imprimer, ou une ligne à compléter à la main.
String _b(String? v, [int n = 28]) =>
    v == null || v.trim().isEmpty ? '_' * n : v.trim();

String _box(bool checked) => checked ? '[X]' : '[  ]';

String _duration(int months) {
  if (months % 12 == 0) {
    final y = months ~/ 12;
    return '$y an${y > 1 ? 's' : ''}';
  }
  return '$months mois';
}

/// Contrat de location d'un logement à usage de résidence principale,
/// selon le contrat type du décret n° 2015-587 du 29 mai 2015 (loi
/// n° 89-462 du 6 juillet 1989). Les informations manquantes sont laissées
/// en blanc, à compléter à la main avant signature.
Future<Uint8List> buildLeasePdf(LeaseDocData d) async {
  final l = d.lease;
  final p = d.property;
  final accent = PdfColor.fromHex('#1F4E79');
  final doc = pw.Document(
    title: 'Contrat de location - ${p.name}',
    author: d.issuer.name,
    theme: await pdfTheme(),
  );

  const body = pw.TextStyle(fontSize: 9.5, lineSpacing: 1.5);
  final bold = body.copyWith(fontWeight: pw.FontWeight.bold);
  final small = body.copyWith(fontSize: 8, color: PdfColors.grey700);

  pw.Widget h1(String t) => pw.Container(
    margin: const pw.EdgeInsets.only(top: 12, bottom: 4),
    padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 3),
    color: accent,
    child: pw.Text(
      t,
      style: pw.TextStyle(
        color: PdfColors.white,
        fontWeight: pw.FontWeight.bold,
        fontSize: 10,
      ),
    ),
  );
  pw.Widget h2(String t) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: 6, bottom: 2),
    child: pw.Text(t, style: bold.copyWith(color: accent)),
  );
  pw.Widget para(String t) => pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 3),
    child: pw.Text(t, style: body, textAlign: pw.TextAlign.justify),
  );
  pw.Widget row(String label, String? value, [int blank = 28]) => pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 2),
    child: pw.RichText(
      text: pw.TextSpan(
        style: body,
        children: [
          pw.TextSpan(text: '$label : ', style: bold),
          pw.TextSpan(text: _b(value, blank)),
        ],
      ),
    ),
  );
  String money(int? c) => c == null ? _b(null, 12) : Money.format(c);

  // --- Données calculées ---
  final b = d.building;
  final collective = p.type != PropertyType.maison;
  final start = l.startDate;
  final firstMonthDue = l.totalForMonth(start.year, start.month);
  final solidarity = d.tenants.length > 1;
  final law = d.furnished
      ? 'titre Ier bis de la loi n° 89-462 du 6 juillet 1989'
      : 'titre Ier de la loi n° 89-462 du 6 juillet 1989';
  final copies = d.tenants.length + 1;

  final landlordLines = <pw.Widget>[
    row(
      d.companyLandlord ? 'Bailleur (personne morale)' : 'Bailleur',
      d.landlordName,
    ),
    if (d.companyLandlord) ...[
      row('Représentée par', d.issuer.representative, 30),
      if (d.companySiren.isNotEmpty) row('SIREN', d.companySiren),
    ],
    row(
      d.companyLandlord ? 'Siège' : 'Domicile',
      [
        d.issuer.address,
        d.issuer.postalCity,
      ].where((s) => s.trim().isNotEmpty).join(', '),
      50,
    ),
    row('Adresse électronique', d.landlordEmail, 30),
    para('ci-après dénommé « le bailleur » ;'),
  ];

  final tenantLines = <pw.Widget>[
    if (d.tenants.isEmpty)
      row('Locataire', null, 50)
    else
      for (final t in d.tenants)
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 4),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              row('Locataire', t.formalName),
              para(
                'Né(e) le '
                '${t.birthDate == null ? _b(null, 12) : Dates.day(t.birthDate!)}'
                ' à ${_b(t.birthPlace, 24)}',
              ),
              row('Adresse électronique', t.email, 30),
              if (t.phone.isNotEmpty) row('Téléphone', t.phone),
            ],
          ),
        ),
    para(
      'ci-après dénommé${d.tenants.length > 1 ? 's' : ''} '
      '« le locataire » ;',
    ),
  ];

  final rentRevision = <pw.Widget>[
    h2('2° Modalités de révision'),
    row(
      'Date de révision',
      'chaque année à la date anniversaire de prise d\'effet du contrat',
    ),
    row(
      "Trimestre de référence de l'IRL",
      [
        if (l.irlQuarter.isNotEmpty) l.irlQuarter,
        if (l.irlValue != null) '(valeur ${Pct.toInput(l.irlValue!)})',
      ].join(' '),
    ),
    para(
      "Le loyer est révisé selon la variation de l'indice de référence des "
      "loyers (IRL) publié par l'INSEE, dans la limite prévue à l'article 17-1 "
      'de la loi du 6 juillet 1989.',
    ),
  ];

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(42, 36, 42, 40),
      footer: (context) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            'Paraphes : bailleur ______   locataire(s) ______',
            style: small,
          ),
          pw.Text(
            'Page ${context.pageNumber} / ${context.pagesCount}',
            style: small,
          ),
        ],
      ),
      build: (context) => [
        pw.Center(
          child: pw.Text(
            'CONTRAT DE LOCATION',
            style: pw.TextStyle(
              fontSize: 17,
              fontWeight: pw.FontWeight.bold,
              color: accent,
            ),
          ),
        ),
        pw.Center(
          child: pw.Text(
            d.furnished
                ? 'Logement meublé à usage de résidence principale'
                : 'Logement nu à usage de résidence principale',
            style: bold.copyWith(fontSize: 11),
          ),
        ),
        pw.SizedBox(height: 4),
        pw.Center(
          child: pw.Text(
            'Soumis au $law, et établi selon le contrat type défini par le '
            'décret n° 2015-587 du 29 mai 2015.',
            style: small,
            textAlign: pw.TextAlign.center,
          ),
        ),

        h1('I. DÉSIGNATION DES PARTIES'),
        para('Le présent contrat est conclu entre les soussignés :'),
        ...landlordLines,
        ...tenantLines,

        h1('II. OBJET DU CONTRAT'),
        para(
          'Le présent contrat a pour objet la location d\'un logement ainsi '
          'déterminé :',
        ),
        h2('A. Consistance du logement'),
        row('Adresse du logement', p.fullAddress, 50),
        row(
          'Étage / porte',
          [
            if (p.floor.isNotEmpty) 'étage ${p.floor}',
            if (p.door.isNotEmpty) 'porte ${p.door}',
          ].join(', '),
        ),
        row("Type d'habitat", collective ? 'immeuble collectif' : 'individuel'),
        row(
          "Régime juridique de l'immeuble",
          b == null ? null : (b.coOwnership ? 'copropriété' : 'monopropriété'),
        ),
        row('Période de construction', b?.constructionYear?.toString(), 12),
        row(
          'Surface habitable',
          p.surface == null
              ? null
              : '${p.surface.toString().replaceAll('.', ',')} m²',
          10,
        ),
        row('Nombre de pièces principales', p.rooms?.toString(), 6),
        row('Autres parties du logement', p.otherParts, 40),
        row("Éléments d'équipement du logement", p.equipment, 40),
        row('Modalité de production du chauffage', p.heating, 16),
        row("Modalité de production d'eau chaude sanitaire", p.hotWater, 16),
        row('Niveau de performance énergétique (classe DPE)', p.energyClass, 6),
        h2('B. Destination des locaux'),
        para('Usage d\'habitation, à titre de résidence principale.'),
        h2('C. Locaux et équipements accessoires à usage privatif'),
        para(_b(p.privateAnnexes, 60)),
        h2(
          "D. Locaux, parties, équipements et accessoires de l'immeuble à "
          'usage commun',
        ),
        para(_b(p.commonAreas, 60)),
        h2(
          "E. Équipements d'accès aux technologies de l'information et de la "
          'communication',
        ),
        para(_b(p.itAccess, 60)),

        h1("III. DATE DE PRISE D'EFFET ET DURÉE DU CONTRAT"),
        row("Date de prise d'effet", Dates.day(start)),
        row('Durée du contrat', _duration(d.durationMonths)),
        para(
          d.furnished
              ? "À défaut de congé, le contrat est reconduit tacitement pour "
                    "un an. Le locataire peut le résilier à tout moment avec "
                    "un préavis d'un mois ; le bailleur, à l'échéance, avec "
                    'un préavis de trois mois et pour un motif légitime et '
                    'sérieux, pour vendre ou pour reprendre le logement '
                    '(article 25-8 de la loi).'
              : "À défaut de congé, le contrat est reconduit tacitement pour "
                    "la même durée. Le locataire peut le résilier à tout "
                    "moment avec un préavis de trois mois (un mois dans les "
                    "cas prévus à l'article 15 de la loi, notamment en zone "
                    "tendue) ; le bailleur, à l'échéance, avec un préavis de "
                    'six mois et pour un motif légitime et sérieux, pour '
                    'vendre ou pour reprendre le logement.',
        ),

        h1('IV. CONDITIONS FINANCIÈRES'),
        h2('A. Loyer'),
        h2('1° Fixation du loyer initial'),
        row('Montant du loyer mensuel (hors charges)', money(l.rentCents)),
        if (l.tenseZone) ...[
          para(
            'Le logement est situé dans une zone soumise à l\'encadrement '
            'des loyers.',
          ),
          row(
            'Loyer de référence',
            l.referenceRentCents == null
                ? null
                : '${Money.format(l.referenceRentCents!)} / m²',
            12,
          ),
          row(
            'Loyer de référence majoré',
            l.majoredReferenceRentCents == null
                ? null
                : '${Money.format(l.majoredReferenceRentCents!)} / m²',
            12,
          ),
          row(
            'Complément de loyer',
            l.rentSupplementCents == null
                ? 'néant'
                : Money.format(l.rentSupplementCents!),
          ),
        ],
        row(
          'Dernier loyer acquitté par le précédent locataire',
          l.previousRentCents == null
              ? null
              : Money.format(l.previousRentCents!),
          16,
        ),
        ...rentRevision,
        h2('B. Charges récupérables'),
        row(
          'Modalité de règlement',
          l.chargesFlat
              ? 'forfait de charges'
              : 'provisions sur charges avec régularisation annuelle',
        ),
        row(
          l.chargesFlat
              ? 'Montant du forfait mensuel'
              : 'Montant des provisions mensuelles',
          money(l.chargesCents),
        ),
        h2('C. Modalités de paiement'),
        row('Périodicité', 'mensuelle, payable d\'avance (terme à échoir)'),
        row(
          'Date de paiement',
          'le ${l.dueDay == 1 ? '1er' : l.dueDay} de chaque mois',
        ),
        row('Montant total mensuel', money(l.totalCents)),
        row('Mode de paiement', l.paymentMethod, 24),
        row(
          'Montant du premier versement',
          '${Money.format(firstMonthDue)}'
              '${l.isProrated(start.year, start.month) ? ' (prorata du premier mois)' : ''}',
        ),

        h1('V. TRAVAUX'),
        row(
          'Travaux réalisés depuis la fin du dernier contrat',
          l.worksDescription,
          40,
        ),

        h1('VI. GARANTIES'),
        row('Dépôt de garantie', money(l.depositCents)),
        para(
          d.furnished
              ? 'Il ne peut excéder deux mois de loyer hors charges.'
              : 'Il ne peut excéder un mois de loyer hors charges.',
        ),
        para(
          "Il est restitué dans un délai d'un mois à compter de la remise des "
          "clés si l'état des lieux de sortie est conforme à l'état des lieux "
          "d'entrée, deux mois dans le cas contraire, déduction faite des "
          'sommes restant dues.',
        ),

        if (solidarity) ...[
          h1('VII. CLAUSE DE SOLIDARITÉ'),
          para(
            'Les locataires sont tenus solidairement et indivisiblement de '
            "l'exécution des obligations du présent contrat.",
          ),
        ],

        h1('${solidarity ? 'VIII' : 'VII'}. CLAUSE RÉSOLUTOIRE'),
        para(
          'Le présent contrat sera résilié de plein droit : à défaut de '
          'paiement du loyer, des charges ou du dépôt de garantie, six '
          'semaines après un commandement de payer demeuré infructueux ; à '
          "défaut d'assurance des risques locatifs, un mois après un "
          'commandement demeuré infructueux ; en cas de troubles de '
          'voisinage constatés par une décision de justice passée en force '
          'de chose jugée.',
        ),

        h1('${solidarity ? 'IX' : 'VIII'}. HONORAIRES DE LOCATION'),
        para(
          'Contrat conclu directement entre les parties, sans intermédiaire : '
          'aucun honoraire.',
        ),

        h1('${solidarity ? 'X' : 'IX'}. AUTRES CONDITIONS PARTICULIÈRES'),
        if (l.specialConditions.isNotEmpty)
          para(l.specialConditions)
        else
          for (var i = 0; i < 3; i++) para('_' * 95),

        h1('${solidarity ? 'XI' : 'X'}. ANNEXES'),
        para('Sont annexées et jointes au contrat de location :'),
        for (final a in [
          'Dossier de diagnostic technique : diagnostic de performance '
              'énergétique, état des risques, constat de risque d\'exposition '
              'au plomb (logement construit avant 1949), diagnostics '
              "électricité et gaz (installations de plus de 15 ans)",
          if (b?.coOwnership ?? true)
            'Extrait du règlement de copropriété (destination de '
                "l'immeuble, jouissance et usage des parties privatives et "
                'communes, quote-part des charges)',
          'Notice d\'information relative aux droits et obligations des '
              'locataires et des bailleurs',
          "État des lieux d'entrée",
          if (d.furnished) 'Inventaire et état détaillé du mobilier',
          'Attestation d\'assurance des risques locatifs (fournie par le '
              'locataire)',
        ])
          para('${_box(false)}  $a'),

        pw.SizedBox(height: 14),
        para(
          'Fait à ${_b(d.issuer.signatureCity, 20)}, le ${_b(null, 14)}, '
          'en $copies exemplaires originaux, dont un remis à chaque partie.',
        ),
        pw.SizedBox(height: 8),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('Le bailleur', style: bold),
                  pw.Text(
                    d.companyLandlord && d.issuer.representative.isNotEmpty
                        ? '${d.issuer.name}, représentée par '
                              '${d.issuer.representative}'
                        : d.issuer.name,
                    style: body,
                  ),
                  pw.Text(
                    'Signature précédée de « lu et approuvé »',
                    style: small,
                  ),
                  pw.SizedBox(height: 60),
                ],
              ),
            ),
            pw.SizedBox(width: 16),
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'Le${d.tenants.length > 1 ? 's' : ''} locataire'
                    '${d.tenants.length > 1 ? 's' : ''}',
                    style: bold,
                  ),
                  for (final t in d.tenants)
                    pw.Padding(
                      padding: const pw.EdgeInsets.only(bottom: 50),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(t.formalName, style: body),
                          pw.Text(
                            'Signature précédée de « lu et approuvé »',
                            style: small,
                          ),
                        ],
                      ),
                    ),
                  if (d.tenants.isEmpty) pw.SizedBox(height: 60),
                ],
              ),
            ),
          ],
        ),
      ],
    ),
  );
  return doc.save();
}
