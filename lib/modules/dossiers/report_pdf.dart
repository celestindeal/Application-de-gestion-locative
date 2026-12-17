import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/format.dart';
import '../location/receipts/receipt_pdf.dart' show pdfTheme;
import 'report_model.dart';

final _accent = PdfColor.fromHex('#1F4E79');
final _accentLight = PdfColor.fromHex('#EAF1F8');
final _positive = PdfColor.fromHex('#2E7D32');
final _positiveLight = PdfColor.fromHex('#EDF6EE');
final _negative = PdfColor.fromHex('#C62828');
final _negativeLight = PdfColor.fromHex('#FBEDED');
final _muted = PdfColor.fromHex('#5F6B7A');
final _line = PdfColor.fromHex('#D5DCE4');
final _zebra = PdfColor.fromHex('#F6F8FA');

/// Espaces insécables des montants (U+202F, absente de Roboto, et U+00A0) :
/// rendues comme des espaces ordinaires, sans coupure de ligne.
final _nbsp = RegExp('[\u00A0\u202F]');

bool _isDigit(String c) => c.isNotEmpty && '0123456789'.contains(c);

/// Découpe une ligne en mots comme `String.split` sur les espaces, sauf
/// entre deux chiffres et avant « € » ou « % » : un montant
/// (« 15 000,00 € ») ne se coupe jamais en fin de ligne.
List<String> reportWords(String line) {
  final words = <String>[];
  final word = StringBuffer();
  for (var i = 0; i < line.length; i++) {
    final c = line[i];
    if (c == ' ' || c == '\t') {
      final prev = i > 0 ? line[i - 1] : '';
      final next = i + 1 < line.length ? line[i + 1] : '';
      if (_isDigit(prev) && (_isDigit(next) || next == '€' || next == '%')) {
        word.write(' ');
        continue;
      }
      words.add(word.toString());
      word.clear();
    } else {
      word.write(c);
    }
  }
  words.add(word.toString());
  return words;
}

pw.Widget _t(String text, {pw.TextStyle? style, pw.TextAlign? textAlign}) =>
    pw.Text(
      text.replaceAll(_nbsp, ' '),
      style: style,
      textAlign: textAlign,
      lineSplitter: reportWords,
    );

PdfColor _toneColor(RTone? t) => switch (t) {
  RTone.positive => _positive,
  RTone.negative => _negative,
  _ => _accent,
};

/// Rendu PDF d'un dossier de présentation : couverture (chiffres clés et
/// sommaire), puis les parties, numérotées, avec date d'édition et
/// pagination en pied de page. Police Roboto (symbole €).
Future<Uint8List> renderReportPdf(Report r) async {
  final doc = pw.Document(
    title: '${r.kind} – ${r.title}',
    author: r.author,
    creator: 'Gestion locative',
    theme: await pdfTheme(),
  );
  const body = pw.TextStyle(fontSize: 9.5, lineSpacing: 1.5);
  final small = body.copyWith(fontSize: 8, color: _muted);
  final bold = body.copyWith(fontWeight: pw.FontWeight.bold);
  final edited = 'Édité le ${Dates.long(r.editedOn)}';
  const margin = pw.EdgeInsets.fromLTRB(44, 40, 44, 40);

  pw.Widget kpis(List<RKpi> items, {double valueSize = 13}) => pw.Column(
    children: [
      for (var i = 0; i < items.length; i += 3)
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 8),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              for (var k = i; k < i + 3; k++)
                pw.Expanded(
                  child: k >= items.length
                      ? pw.SizedBox()
                      : pw.Container(
                          margin: pw.EdgeInsets.only(right: k % 3 == 2 ? 0 : 8),
                          padding: const pw.EdgeInsets.fromLTRB(9, 7, 6, 7),
                          decoration: pw.BoxDecoration(
                            color: _zebra,
                            border: pw.Border(
                              left: pw.BorderSide(
                                color: _toneColor(items[k].tone),
                                width: 3,
                              ),
                            ),
                          ),
                          child: pw.Column(
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            children: [
                              _t(
                                items[k].label.toUpperCase(),
                                style: small.copyWith(
                                  fontSize: 6.5,
                                  letterSpacing: .6,
                                ),
                              ),
                              pw.SizedBox(height: 3),
                              _t(
                                items[k].value,
                                style: pw.TextStyle(
                                  fontSize: valueSize,
                                  fontWeight: pw.FontWeight.bold,
                                  color: items[k].tone == RTone.negative
                                      ? _negative
                                      : PdfColors.black,
                                ),
                              ),
                              if (items[k].caption.isNotEmpty)
                                _t(
                                  items[k].caption,
                                  style: small.copyWith(fontSize: 7),
                                ),
                            ],
                          ),
                        ),
                ),
            ],
          ),
        ),
    ],
  );

  pw.Widget cell(String text, {bool right = false, pw.TextStyle? style}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        child: _t(
          text,
          textAlign: right ? pw.TextAlign.right : pw.TextAlign.left,
          style: style ?? body.copyWith(fontSize: 8, lineSpacing: 1),
        ),
      );

  pw.Widget table(RTable t) {
    final cols = t.headers.length;
    final flex = t.flex ?? List.filled(cols, 1);
    final cellStyle = body.copyWith(fontSize: 8, lineSpacing: 1);
    final rows = t.rows;
    return pw.Padding(
      padding: const pw.EdgeInsets.only(top: 2, bottom: 8),
      child: pw.Table(
        columnWidths: {
          for (var i = 0; i < cols; i++)
            i: pw.FlexColumnWidth(flex[i].toDouble()),
        },
        border: pw.TableBorder(
          horizontalInside: pw.BorderSide(color: _line, width: .5),
          bottom: pw.BorderSide(color: _line, width: .5),
        ),
        children: [
          pw.TableRow(
            repeat: true,
            decoration: pw.BoxDecoration(color: _accent),
            children: [
              for (var i = 0; i < cols; i++)
                cell(
                  t.headers[i],
                  right: t.numeric.contains(i),
                  style: cellStyle.copyWith(
                    color: PdfColors.white,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
            ],
          ),
          for (var r = 0; r < rows.length; r++)
            pw.TableRow(
              decoration: r.isOdd ? pw.BoxDecoration(color: _zebra) : null,
              children: [
                for (var i = 0; i < cols; i++)
                  cell(
                    i < rows[r].length ? rows[r][i] : '',
                    right: t.numeric.contains(i),
                    style: cellStyle,
                  ),
              ],
            ),
          if (t.total != null)
            pw.TableRow(
              decoration: pw.BoxDecoration(
                color: _accentLight,
                border: pw.Border(
                  top: pw.BorderSide(color: _accent, width: .8),
                ),
              ),
              children: [
                for (var i = 0; i < cols; i++)
                  cell(
                    i < t.total!.length ? t.total![i] : '',
                    right: t.numeric.contains(i),
                    style: cellStyle.copyWith(fontWeight: pw.FontWeight.bold),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  pw.Widget facts(RFacts f) {
    if (f.items.isEmpty) return pw.SizedBox();
    return pw.Padding(
      padding: const pw.EdgeInsets.only(top: 2, bottom: 8),
      child: pw.Table(
        columnWidths: const {
          0: pw.FlexColumnWidth(4),
          1: pw.FlexColumnWidth(6),
        },
        border: pw.TableBorder(
          horizontalInside: pw.BorderSide(color: _line, width: .5),
        ),
        children: [
          for (final (label, value) in f.items)
            pw.TableRow(
              children: [
                cell(label, style: small.copyWith(fontSize: 8.5)),
                cell(
                  value,
                  style: body.copyWith(fontSize: 8.5, lineSpacing: 1),
                ),
              ],
            ),
        ],
      ),
    );
  }

  var sectionNo = 0;
  List<pw.Widget> widgets(ReportBlock b) => switch (b) {
    RSection(:final title, :final newPage) => [
      if (newPage) pw.NewPage(),
      () {
        sectionNo++;
        final text = '$sectionNo. $title';
        return pw.Outline(
          name: 'section$sectionNo',
          title: text,
          child: pw.Container(
            width: double.infinity,
            margin: pw.EdgeInsets.only(top: newPage ? 0 : 14, bottom: 6),
            padding: const pw.EdgeInsets.only(bottom: 3),
            decoration: pw.BoxDecoration(
              border: pw.Border(
                bottom: pw.BorderSide(color: _accent, width: 1.2),
              ),
            ),
            child: _t(
              text,
              style: pw.TextStyle(
                fontSize: 13.5,
                fontWeight: pw.FontWeight.bold,
                color: _accent,
              ),
            ),
          ),
        );
      }(),
    ],
    RSub(:final title) => [
      pw.Padding(
        padding: const pw.EdgeInsets.only(top: 8, bottom: 4),
        child: _t(title, style: bold.copyWith(fontSize: 10.5, color: _accent)),
      ),
    ],
    RKpis(:final items) => [kpis(items)],
    RFacts() => [facts(b)],
    RTable() => [table(b)],
    RPara(:final text, :final muted) => [
      pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 5),
        child: _t(
          text,
          textAlign: pw.TextAlign.justify,
          style: muted ? small.copyWith(lineSpacing: 1.3) : body,
        ),
      ),
    ],
    RBullets(:final items) => [
      for (final t in items)
        pw.Padding(
          padding: const pw.EdgeInsets.only(left: 8, bottom: 2),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.SizedBox(
                width: 10,
                child: _t('•', style: body.copyWith(color: _accent)),
              ),
              pw.Expanded(child: _t(t, style: body)),
            ],
          ),
        ),
      pw.SizedBox(height: 4),
    ],
    RCallout(:final text, :final tone) => [
      pw.Container(
        margin: const pw.EdgeInsets.only(top: 2, bottom: 8),
        padding: const pw.EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: pw.BoxDecoration(
          color: switch (tone) {
            RTone.positive => _positiveLight,
            RTone.negative => _negativeLight,
            RTone.neutral => _accentLight,
          },
          border: pw.Border(
            left: pw.BorderSide(color: _toneColor(tone), width: 3),
          ),
        ),
        child: _t(
          text,
          textAlign: pw.TextAlign.justify,
          style: body.copyWith(fontSize: 10),
        ),
      ),
    ],
  };

  // Couverture : titre, chiffres clés, sommaire (numéros de page connus
  // une fois les parties mises en page, d'où la construction différée).
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: pw.EdgeInsets.zero,
      build: (ctx) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Container(
            width: double.infinity,
            color: _accent,
            padding: const pw.EdgeInsets.fromLTRB(44, 56, 44, 30),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _t(
                  r.kind.toUpperCase(),
                  style: pw.TextStyle(
                    color: PdfColors.white,
                    fontSize: 10,
                    letterSpacing: 2,
                  ),
                ),
                pw.SizedBox(height: 12),
                _t(
                  r.title,
                  style: pw.TextStyle(
                    color: PdfColors.white,
                    fontSize: 26,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 4),
                _t(
                  r.subtitle,
                  style: pw.TextStyle(
                    color: PdfColor.fromHex('#C9D9EA'),
                    fontSize: 13,
                  ),
                ),
                pw.SizedBox(height: 14),
                for (final l in r.coverLines.where((l) => l.isNotEmpty))
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(bottom: 2),
                    child: _t(
                      l,
                      style: const pw.TextStyle(
                        color: PdfColors.white,
                        fontSize: 10,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          pw.Padding(
            padding: const pw.EdgeInsets.fromLTRB(44, 26, 44, 0),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _t(
                  'CHIFFRES CLÉS AU ${Dates.day(r.editedOn)}',
                  style: bold.copyWith(
                    fontSize: 9,
                    color: _accent,
                    letterSpacing: 1,
                  ),
                ),
                pw.SizedBox(height: 8),
                kpis(r.coverKpis, valueSize: 15),
                pw.SizedBox(height: 18),
                _t(
                  'SOMMAIRE',
                  style: bold.copyWith(
                    fontSize: 9,
                    color: _accent,
                    letterSpacing: 1,
                  ),
                ),
                pw.SizedBox(height: 6),
                for (final o in ctx.document.outline.outlines)
                  if (o.title != null)
                    pw.Padding(
                      padding: const pw.EdgeInsets.only(bottom: 3),
                      child: pw.Link(
                        destination: o.anchor!,
                        child: pw.Row(
                          children: [
                            _t(o.title!, style: body.copyWith(fontSize: 10)),
                            pw.SizedBox(width: 6),
                            pw.Expanded(
                              child: pw.Divider(
                                borderStyle: pw.BorderStyle.dotted,
                                thickness: .5,
                                color: PdfColors.grey500,
                              ),
                            ),
                            pw.SizedBox(width: 6),
                            pw.DelayedWidget(
                              build: (_) => _t(
                                '${o.page}',
                                style: body.copyWith(fontSize: 10),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
              ],
            ),
          ),
          pw.Spacer(),
          pw.Padding(
            padding: const pw.EdgeInsets.fromLTRB(44, 0, 44, 36),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Divider(color: _line, thickness: .5),
                _t(
                  [edited, if (r.author.isNotEmpty) r.author].join(' · '),
                  style: small,
                ),
                _t(
                  'Document de présentation établi à partir des données de '
                  'gestion à la date d’édition. Confidentiel.',
                  style: small.copyWith(fontSize: 7),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: margin,
      header: (ctx) => pw.Container(
        margin: const pw.EdgeInsets.only(bottom: 10),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            _t(r.title, style: small.copyWith(color: _accent)),
            _t(r.kind, style: small),
          ],
        ),
      ),
      footer: (ctx) => pw.Column(
        children: [
          pw.Divider(color: _line, thickness: .5),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              _t(edited, style: small.copyWith(fontSize: 7)),
              _t(
                'Page ${ctx.pageNumber} / ${ctx.pagesCount}',
                style: small.copyWith(fontSize: 7),
              ),
            ],
          ),
        ],
      ),
      build: (_) => [for (final b in r.blocks) ...widgets(b)],
    ),
  );
  return doc.save();
}
