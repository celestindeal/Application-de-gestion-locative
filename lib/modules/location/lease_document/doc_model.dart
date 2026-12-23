import 'dart:convert';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../receipts/receipt_pdf.dart';

/// Document juridique décrit une fois, rendu en PDF (à imprimer) et en RTF
/// (version modifiable, ouverte par Word, LibreOffice ou Pages).
sealed class DocBlock {
  const DocBlock();
}

class DocTitle extends DocBlock {
  const DocTitle(this.text);
  final String text;
}

/// Ligne centrée (sous-titre, mention légale).
class DocCentered extends DocBlock {
  const DocCentered(this.text, {this.bold = false, this.small = false});
  final String text;
  final bool bold;
  final bool small;
}

/// Rubrique principale (« I. Désignation des parties »).
class DocSection extends DocBlock {
  const DocSection(this.text);
  final String text;
}

/// Sous-rubrique (« A. Consistance du logement »).
class DocSub extends DocBlock {
  const DocSub(this.text);
  final String text;
}

/// « Libellé : valeur ».
class DocField extends DocBlock {
  const DocField(this.label, this.value);
  final String label;
  final String value;
}

class DocPara extends DocBlock {
  const DocPara(this.text, {this.small = false, this.bold = false});
  final String text;
  final bool small;
  final bool bold;
}

class DocBullet extends DocBlock {
  const DocBullet(this.text, {this.level = 0});
  final String text;
  final int level;
}

class DocSigner {
  const DocSigner(this.title, this.name);
  final String title;
  final String name;
}

/// Blocs de signature, deux par ligne.
class DocSignatures extends DocBlock {
  const DocSignatures(this.signers, {this.intro = ''});
  final List<DocSigner> signers;

  /// Phrase « Fait à … » gardée sur la même page que les signatures.
  final String intro;
}

class DocTable extends DocBlock {
  const DocTable(this.headers, this.rows, this.flex);
  final List<String> headers;
  final List<List<String>> rows;
  final List<int> flex;
}

class DocPageBreak extends DocBlock {
  const DocPageBreak();
}

class DocFile {
  const DocFile({
    required this.title,
    required this.author,
    required this.blocks,
    required this.footerNote,
    this.initials = true,
  });
  final String title;
  final String author;
  final List<DocBlock> blocks;

  /// Mention imprimée en pied de page (version du contrat type).
  final String footerNote;

  /// Zone de paraphes en bas de chaque page.
  final bool initials;
}

final _accent = PdfColor.fromHex('#1F4E79');

/// Bloc dont le texte est imprimable en Roboto (voir [pdfText]).
DocBlock pdfSafeBlock(DocBlock b) => switch (b) {
  DocTitle(:final text) => DocTitle(pdfText(text)),
  DocCentered(:final text, :final bold, :final small) => DocCentered(
    pdfText(text),
    bold: bold,
    small: small,
  ),
  DocSection(:final text) => DocSection(pdfText(text)),
  DocSub(:final text) => DocSub(pdfText(text)),
  DocField(:final label, :final value) => DocField(
    pdfText(label),
    pdfText(value),
  ),
  DocPara(:final text, :final small, :final bold) => DocPara(
    pdfText(text),
    small: small,
    bold: bold,
  ),
  DocBullet(:final text, :final level) => DocBullet(
    pdfText(text),
    level: level,
  ),
  DocSignatures(:final signers, :final intro) => DocSignatures([
    for (final s in signers) DocSigner(pdfText(s.title), pdfText(s.name)),
  ], intro: pdfText(intro)),
  DocTable(:final headers, :final rows, :final flex) => DocTable(
    [for (final h in headers) pdfText(h)],
    [
      for (final r in rows) [for (final c in r) pdfText(c)],
    ],
    flex,
  ),
  DocPageBreak() => b,
};

/// Rendu PDF (police Roboto : symbole € et accents).
Future<Uint8List> renderPdf(DocFile source) async {
  final f = DocFile(
    title: source.title,
    author: source.author,
    blocks: [for (final b in source.blocks) pdfSafeBlock(b)],
    footerNote: pdfText(source.footerNote),
    initials: source.initials,
  );
  final doc = pw.Document(
    title: f.title,
    author: f.author,
    theme: await pdfTheme(),
  );
  const body = pw.TextStyle(fontSize: 9.5, lineSpacing: 1.4);
  final bold = body.copyWith(fontWeight: pw.FontWeight.bold);
  final small = body.copyWith(fontSize: 8, color: PdfColors.grey800);

  List<pw.Widget> widgets(DocBlock b) => switch (b) {
    DocTitle(:final text) => [
      pw.Center(
        child: pw.Text(
          text,
          style: pw.TextStyle(
            fontSize: 17,
            fontWeight: pw.FontWeight.bold,
            color: _accent,
          ),
        ),
      ),
      pw.SizedBox(height: 4),
    ],
    DocCentered(:final text, bold: final isBold, small: final isSmall) => [
      pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 2),
        child: pw.Center(
          child: pw.Text(
            text,
            textAlign: pw.TextAlign.center,
            style: isSmall
                ? small
                : (isBold ? bold.copyWith(fontSize: 11) : body),
          ),
        ),
      ),
    ],
    DocSection(:final text) => [
      pw.Container(
        margin: const pw.EdgeInsets.only(top: 12, bottom: 4),
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        color: _accent,
        child: pw.Text(
          text.toUpperCase(),
          style: pw.TextStyle(
            color: PdfColors.white,
            fontWeight: pw.FontWeight.bold,
            fontSize: 10,
          ),
        ),
      ),
    ],
    DocSub(:final text) => [
      pw.Padding(
        padding: const pw.EdgeInsets.only(top: 6, bottom: 2),
        child: pw.Text(text, style: bold.copyWith(color: _accent)),
      ),
    ],
    DocField(:final label, :final value) => [
      pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 2),
        child: pw.RichText(
          textAlign: pw.TextAlign.justify,
          text: pw.TextSpan(
            style: body,
            children: [
              pw.TextSpan(text: '$label : ', style: bold),
              pw.TextSpan(text: value),
            ],
          ),
        ),
      ),
    ],
    DocPara(:final text, small: final isSmall, bold: final isBold) => [
      pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 3),
        child: pw.Text(
          text,
          textAlign: pw.TextAlign.justify,
          style: isSmall ? small : (isBold ? bold : body),
        ),
      ),
    ],
    DocBullet(:final text, :final level) => [
      pw.Padding(
        padding: pw.EdgeInsets.only(left: 10.0 + 12 * level, bottom: 2),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.SizedBox(width: 8, child: pw.Text('–', style: body)),
            pw.Expanded(
              child: pw.Text(
                text,
                style: body,
                textAlign: pw.TextAlign.justify,
              ),
            ),
          ],
        ),
      ),
    ],
    DocSignatures(:final signers, :final intro) => [
      // Conteneur insécable : la mention « Fait à » et les signatures
      // restent sur la même page.
      pw.Container(
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.SizedBox(height: 10),
            if (intro.isNotEmpty)
              pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 10),
                child: pw.Text(intro, style: body),
              ),
            for (var i = 0; i < signers.length; i += 2)
              pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 16),
                child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    for (final s in signers.skip(i).take(2))
                      pw.Expanded(
                        child: pw.Container(
                          height: 90,
                          margin: const pw.EdgeInsets.only(right: 12),
                          padding: const pw.EdgeInsets.all(6),
                          decoration: pw.BoxDecoration(
                            border: pw.Border.all(
                              color: PdfColors.grey500,
                              width: .5,
                            ),
                          ),
                          child: pw.Column(
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            children: [
                              pw.Text(s.title, style: bold),
                              pw.Text(s.name, style: body),
                              pw.Text('Signature', style: small),
                            ],
                          ),
                        ),
                      ),
                    if (signers.length - i == 1)
                      pw.Expanded(child: pw.SizedBox()),
                  ],
                ),
              ),
          ],
        ),
      ),
    ],
    DocTable(:final headers, :final rows, :final flex) => [
      pw.Table(
        border: pw.TableBorder.all(color: PdfColors.grey600, width: .5),
        columnWidths: {
          for (var i = 0; i < flex.length; i++)
            i: pw.FlexColumnWidth(flex[i].toDouble()),
        },
        children: [
          pw.TableRow(
            repeat: true,
            decoration: const pw.BoxDecoration(color: PdfColors.grey200),
            children: [
              for (final h in headers)
                pw.Padding(
                  padding: const pw.EdgeInsets.all(3),
                  child: pw.Text(h, style: bold.copyWith(fontSize: 8.5)),
                ),
            ],
          ),
          for (final r in rows)
            pw.TableRow(
              children: [
                for (final c in r)
                  pw.Container(
                    constraints: const pw.BoxConstraints(minHeight: 16),
                    padding: const pw.EdgeInsets.all(3),
                    child: pw.Text(c, style: body.copyWith(fontSize: 8.5)),
                  ),
              ],
            ),
        ],
      ),
    ],
    DocPageBreak() => [pw.NewPage()],
  };

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(40, 36, 40, 36),
      footer: (ctx) => pw.Column(
        children: [
          pw.Divider(color: PdfColors.grey400, thickness: .5),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                f.initials
                    ? 'Paraphes : bailleur ______   locataire(s) ______'
                    : '',
                style: small,
              ),
              pw.Text(
                'Page ${ctx.pageNumber} / ${ctx.pagesCount}',
                style: small,
              ),
            ],
          ),
          pw.Text(f.footerNote, style: small.copyWith(fontSize: 7)),
        ],
      ),
      build: (_) => [for (final b in f.blocks) ...widgets(b)],
    ),
  );
  return doc.save();
}

/// Rendu RTF : texte modifiable avec la même structure.
Uint8List renderRtf(DocFile f) {
  final out = StringBuffer()
    ..write(r'{\rtf1\ansi\ansicpg1252\deff0')
    ..write(r'{\fonttbl{\f0\fswiss Arial;}}')
    ..write(r'{\colortbl;\red31\green78\blue121;\red255\green255\blue255;}')
    ..write(r'\paperw11906\paperh16838\margl1134\margr1134\margt1000\margb1000')
    ..write(r'\f0\fs19 ')
    ..write(
      '{\\footer\\pard\\qc\\fs14 ${_rtf(f.footerNote)}'
      '${f.initials ? r'\par Paraphes : bailleur ______   locataire(s) ______' : ''}'
      r' \u8212? page {\field{\*\fldinst PAGE}} \par}',
    );
  void para(String text, {String fmt = r'\qj', int after = 80}) =>
      out.write('\\pard$fmt\\sa$after $text\\par\n');
  for (final b in f.blocks) {
    switch (b) {
      case DocTitle(:final text):
        para('{\\b\\fs32\\cf1 ${_rtf(text)}}', fmt: r'\qc', after: 60);
      case DocCentered(:final text, :final bold, :final small):
        para(
          _group('${bold ? r'\b\fs22' : ''}${small ? r'\fs16' : ''}', text),
          fmt: r'\qc',
          after: 40,
        );
      case DocSection(:final text):
        para(
          '{\\b\\fs20\\cf1 ${_rtf(text.toUpperCase())}}',
          fmt: r'\ql\sb240\brdrb\brdrs\brdrw10\brsp20',
        );
      case DocSub(:final text):
        para('{\\b\\cf1 ${_rtf(text)}}', fmt: r'\ql\sb120', after: 40);
      case DocField(:final label, :final value):
        para('{\\b ${_rtf(label)} : }${_rtf(value)}', after: 40);
      case DocPara(:final text, :final small, :final bold):
        para(_group('${small ? r'\fs16' : ''}${bold ? r'\b' : ''}', text));
      case DocBullet(:final text, :final level):
        final indent = 284 + 284 * level;
        para(
          '\\u8211? ${_rtf(text)}',
          fmt: '\\qj\\li$indent\\fi-200',
          after: 30,
        );
      case DocSignatures(:final signers, :final intro):
        if (intro.isNotEmpty) para(_group('', intro));
        for (var i = 0; i < signers.length; i += 2) {
          final pair = signers.skip(i).take(2).toList();
          out.write(r'\trowd\trgaph100');
          for (var k = 0; k < pair.length; k++) {
            out.write(
              r'\clbrdrt\brdrs\clbrdrl\brdrs\clbrdrb\brdrs\clbrdrr\brdrs'
              '\\cellx${4700 * (k + 1)}',
            );
          }
          for (final s in pair) {
            out.write(
              '\\pard\\intbl{\\b ${_rtf(s.title)}}\\line ${_rtf(s.name)}'
              r'\line {\fs16 Signature}\line\line\line\line\cell ',
            );
          }
          out.write('\\row\n');
        }
        para('', after: 120);
      case DocTable(:final headers, :final rows, :final flex):
        final total = flex.fold<int>(0, (a, b) => a + b);
        void row(List<String> cells, {bool header = false}) {
          out.write(r'\trowd\trgaph60');
          var x = 0;
          for (final fl in flex) {
            x += (9600 * fl / total).round();
            out.write(
              r'\clbrdrt\brdrs\clbrdrl\brdrs\clbrdrb\brdrs\clbrdrr\brdrs'
              '\\cellx$x',
            );
          }
          for (final c in cells) {
            out.write(
              '\\pard\\intbl{\\fs17${header ? r'\b' : ''} ${_rtf(c)}}\\cell ',
            );
          }
          out.write('\\row\n');
        }
        row(headers, header: true);
        for (final r in rows) {
          row(r);
        }
        para('', after: 80);
      case DocPageBreak():
        out.write(
          r'\page'
          '\n',
        );
    }
  }
  out.write('}');
  return Uint8List.fromList(ascii.encode(out.toString()));
}

/// Groupe RTF « {format texte} », sans espace parasite s'il n'y a pas de
/// format.
String _group(String format, String text) =>
    format.isEmpty ? '{${_rtf(text)}}' : '{$format ${_rtf(text)}}';

/// Échappement RTF : caractères spéciaux et non ASCII (\uN?).
String _rtf(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    if (r == 0x5C) {
      b.write(r'\\');
    } else if (r == 0x7B) {
      b.write(r'\{');
    } else if (r == 0x7D) {
      b.write(r'\}');
    } else if (r == 0x0A) {
      b.write(r'\line ');
    } else if (r < 0x80) {
      b.writeCharCode(r);
    } else if (r <= 0xFFFF) {
      final v = r > 0x7FFF ? r - 0x10000 : r;
      b.write('\\u$v?');
    } else {
      b.write('?');
    }
  }
  return b.toString();
}
