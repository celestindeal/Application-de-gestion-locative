import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/format.dart';
import '../../parametres/models/landlord_settings.dart';
import '../../societes/models/company.dart';
import '../../patrimoine/models/property.dart';
import '../models/rent_payment.dart';
import '../models/tenant.dart';

/// Tout ce qu'il faut pour produire une quittance.
class ReceiptData {
  const ReceiptData({
    required this.landlord,
    required this.issuer,
    required this.property,
    required this.tenants,
    required this.payment,
  });

  /// Réglages d'envoi (modèle de mail, Gmail).
  final LandlordSettings landlord;

  /// Bailleur qui délivre la quittance : la personne en nom propre, ou la
  /// société propriétaire de l'immeuble.
  final ReceiptIssuer issuer;
  final Property property;
  final List<Tenant> tenants;
  final RentPayment payment;

  String get tenantNames => tenants.map((t) => t.formalName).join(' et ');

  String get fileName {
    final p = payment;
    final kind = p.isPartial ? 'Recu' : 'Quittance';
    final who = tenants.isEmpty
        ? ''
        : '_${tenants.first.lastName.replaceAll(RegExp(r'[^A-Za-z0-9]'), '')}';
    return '${kind}_${p.year}-${p.month.toString().padLeft(2, '0')}$who.pdf';
  }
}

/// Identité du bailleur sur la quittance.
class ReceiptIssuer {
  const ReceiptIssuer({
    required this.name,
    required this.address,
    required this.postalCity,
    required this.signatureCity,
    this.representative = '',
  });

  /// Ancien fonctionnement (lot sans société) : les coordonnées encore
  /// présentes dans les Paramètres.
  factory ReceiptIssuer.fromLandlord(LandlordSettings l) => ReceiptIssuer(
    name: l.name,
    address: l.address,
    postalCity: [l.postalCode, l.city].join(' ').trim(),
    signatureCity: l.effectiveSignatureCity,
  );

  /// Le propriétaire de l'immeuble : en nom propre, la personne renseignée
  /// sur la fiche « Nom propre » ; sinon la société, signée par son gérant.
  factory ReceiptIssuer.fromCompany(Company c) => ReceiptIssuer(
    name: c.landlordName,
    address: c.address.trim(),
    postalCity: [c.postalCode, c.city].join(' ').trim(),
    signatureCity: c.city.trim(),
    representative: c.isPersonal ? '' : c.managerName.trim(),
  );

  /// Bailleur d'un lot : la société de son immeuble, à défaut la fiche
  /// « Nom propre », à défaut les anciens Paramètres.
  static ReceiptIssuer resolve({
    required Company? owner,
    required Company? personal,
    required LandlordSettings landlord,
  }) {
    final c = owner ?? personal;
    return c == null
        ? ReceiptIssuer.fromLandlord(landlord)
        : ReceiptIssuer.fromCompany(c);
  }

  /// Nom et adresse présents : la quittance peut être établie.
  bool get isComplete =>
      name.trim().isNotEmpty &&
      address.trim().isNotEmpty &&
      postalCity.trim().isNotEmpty;

  final String name;
  final String address;
  final String postalCity;
  final String signatureCity;

  /// Gérant signataire (vide en nom propre).
  final String representative;

  /// « Je soussigné(e) … » selon qu'il s'agit d'une personne ou d'une société.
  String get signatory => representative.isEmpty
      ? 'Je soussigné(e) $name'
      : 'Je soussigné(e) $representative, agissant pour le compte de $name';
}

pw.ThemeData? _cachedTheme;

/// Police Roboto embarquée : les polices PDF standard (Helvetica) ne savent
/// pas afficher le symbole €.
Future<pw.ThemeData> pdfTheme() async {
  if (_cachedTheme != null) return _cachedTheme!;
  Future<pw.Font> load(String name) async =>
      pw.Font.ttf(await rootBundle.load('assets/fonts/$name.ttf'));
  return _cachedTheme = pw.ThemeData.withFont(
    base: await load('Roboto-Regular'),
    bold: await load('Roboto-Bold'),
    italic: await load('Roboto-Italic'),
  );
}

/// Roboto n'a pas l'espace fine insécable (U+202F) que `Money.format` met
/// entre les milliers : elle s'imprimerait en carré. On la remplace par
/// l'espace insécable ordinaire (U+00A0), présente dans la police.
String pdfText(String text) => text.replaceAll('\u202F', '\u00A0');

/// Montant prêt à imprimer dans un PDF (voir [pdfText]).
String pdfMoney(int cents) => pdfText(Money.format(cents));

/// Génère la quittance (ou le reçu en cas de paiement partiel) en PDF,
/// conforme à l'article 21 de la loi n° 89-462 du 6 juillet 1989 :
/// détail du loyer et des charges, période, identité des parties, adresse.
Future<Uint8List> buildReceiptPdf(ReceiptData d) async {
  final p = d.payment;
  final l = d.issuer;
  final from = p.effectiveStart;
  final to = p.effectiveEnd;
  final prorata = p.isProrated
      ? ' (prorata ${p.coveredDays}/${p.daysInMonth} jours)'
      : '';
  final title = p.isPartial ? 'REÇU DE PAIEMENT PARTIEL' : 'QUITTANCE DE LOYER';
  final accent = PdfColor.fromHex('#1F4E79');

  final doc = pw.Document(
    title: '$title - ${p.periodLabel}',
    author: l.name,
    theme: await pdfTheme(),
  );

  pw.Widget block(String label, List<String> lines) => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Text(
        label,
        style: pw.TextStyle(
          fontSize: 9,
          color: PdfColors.grey700,
          letterSpacing: 1,
        ),
      ),
      pw.SizedBox(height: 3),
      for (final line in lines.where((s) => s.trim().isNotEmpty))
        pw.Text(line, style: const pw.TextStyle(fontSize: 11)),
    ],
  );

  pw.TableRow row(String label, String value, {bool bold = false}) {
    final style = pw.TextStyle(
      fontSize: 11,
      fontWeight: bold ? pw.FontWeight.bold : null,
    );
    return pw.TableRow(
      decoration: bold
          ? const pw.BoxDecoration(color: PdfColors.grey200)
          : null,
      children: [
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: pw.Text(label, style: style),
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: pw.Text(value, style: style, textAlign: pw.TextAlign.right),
        ),
      ],
    );
  }

  final period = 'du ${Dates.day(from)} au ${Dates.day(to)}';
  final statement = p.isPartial
      ? '${l.signatory}, bailleur du logement désigné ci-dessus, '
            'déclare avoir reçu de ${d.tenantNames} la somme de '
            '${pdfMoney(p.paidCents)} à titre d\'acompte sur le loyer et '
            'les charges de la période $period. '
            'Il reste dû la somme de ${pdfMoney(p.remainingCents)}. '
            'Le présent reçu ne vaut pas quittance.'
      : '${l.signatory}, bailleur du logement désigné ci-dessus, '
            'déclare avoir reçu de ${d.tenantNames} la somme de '
            '${pdfMoney(p.paidCents)} au titre du paiement du loyer et des '
            'charges pour la période $period, et lui en donne quittance, sous '
            'réserve de tous mes droits.';

  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(48, 48, 48, 40),
      build: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    title,
                    style: pw.TextStyle(
                      fontSize: 20,
                      fontWeight: pw.FontWeight.bold,
                      color: accent,
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    p.isProrated
                        ? 'Période : du ${Dates.day(from)} au ${Dates.day(to)}'
                        : 'Période : ${p.periodLabel}',
                    style: const pw.TextStyle(fontSize: 12),
                  ),
                ],
              ),
              pw.Text(
                p.receiptNumber.isEmpty ? '' : 'N° ${p.receiptNumber}',
                style: const pw.TextStyle(
                  fontSize: 10,
                  color: PdfColors.grey700,
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 6),
          pw.Divider(color: accent, thickness: 1.5),
          pw.SizedBox(height: 16),
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: block('BAILLEUR', [l.name, l.address, l.postalCity]),
              ),
              pw.SizedBox(width: 24),
              pw.Expanded(
                child: block(
                  d.tenants.length > 1 ? 'LOCATAIRES' : 'LOCATAIRE',
                  d.tenants.map((t) => t.formalName).toList(),
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 16),
          block('ADRESSE DU LOGEMENT LOUÉ', [
            d.property.address,
            [d.property.postalCode, d.property.city].join(' '),
          ]),
          pw.SizedBox(height: 24),
          pw.Text(
            statement,
            style: const pw.TextStyle(fontSize: 11, lineSpacing: 3),
            textAlign: pw.TextAlign.justify,
          ),
          pw.SizedBox(height: 20),
          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
            columnWidths: const {
              0: pw.FlexColumnWidth(3),
              1: pw.FlexColumnWidth(1.4),
            },
            children: [
              row('Loyer hors charges$prorata', pdfMoney(p.rentCents)),
              row('Provision pour charges$prorata', pdfMoney(p.chargesCents)),
              row('Total dû pour la période', pdfMoney(p.dueCents), bold: true),
              row('Montant reçu', pdfMoney(p.paidCents), bold: true),
              if (p.isPartial) row('Reste dû', pdfMoney(p.remainingCents)),
              row('Date du paiement', Dates.day(p.paymentDate)),
            ],
          ),
          pw.SizedBox(height: 32),
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'Fait à ${l.signatureCity}, le ${Dates.day(p.createdAt)}',
                  style: const pw.TextStyle(fontSize: 11),
                ),
                pw.SizedBox(height: 8),
                if (l.representative.isNotEmpty)
                  pw.Text(
                    'Pour ${l.name}, ${l.representative}',
                    style: pw.TextStyle(
                      fontSize: 11,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  )
                else
                  pw.Text(
                    l.name,
                    style: pw.TextStyle(
                      fontSize: 11,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
              ],
            ),
          ),
          pw.Spacer(),
          pw.Divider(color: PdfColors.grey400, thickness: 0.5),
          pw.Text(
            p.isPartial
                ? 'En cas de paiement partiel, le bailleur délivre un reçu '
                      '(article 21 de la loi n° 89-462 du 6 juillet 1989).'
                : 'Cette quittance annule tous les reçus qui auraient pu être '
                      'établis précédemment en cas de paiement partiel du montant '
                      'du présent terme. Document à conserver par le locataire.',
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
          ),
        ],
      ),
    ),
  );

  return doc.save();
}
