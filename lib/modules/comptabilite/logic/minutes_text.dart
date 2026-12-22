import '../../../core/format.dart';
import '../../location/lease_document/doc_model.dart';
import '../../societes/models/company.dart';
import '../models/accounting_book.dart';
import '../models/fiscal_closing.dart';

/// Projet de procès-verbal d'approbation des comptes, à relire et à adapter
/// aux statuts avant signature.
DocFile minutesDocFile({
  required Company company,
  required AccountingBook book,
  required int year,
  required DateTime end,
  required int resultCents,
  required int retainedCents,
  required ResultAllocation allocation,
}) {
  String m(int c) => Money.format(c);
  final a = allocation;
  final rest = resultCents + retainedCents - a.dividendCents - a.reserveCents;
  final shares = book.partners.fold(0, (t, p) => t + p.shares);
  final city = company.city.trim().isEmpty ? '…' : company.city.trim();
  final manager = company.managerName.trim().isEmpty
      ? '…'
      : company.managerName.trim();
  return DocFile(
    title: "Procès-verbal d'approbation des comptes $year",
    author: company.name,
    footerNote:
        "Projet de procès-verbal d'assemblée – ${company.name} – "
        'exercice $year',
    blocks: [
      DocTitle(company.name),
      if (company.capitalCents != null)
        DocCentered('Société civile au capital de ${m(company.capitalCents!)}'),
      if (company.fullAddress.isNotEmpty)
        DocCentered('Siège : ${company.fullAddress}'),
      if (company.siren.isNotEmpty) DocCentered('SIREN ${company.siren}'),
      const DocCentered(
        "PROJET DE PROCÈS-VERBAL DE L'ASSEMBLÉE GÉNÉRALE ANNUELLE",
        bold: true,
      ),
      const DocCentered(
        'À relire et à adapter à vos statuts avant signature',
        small: true,
      ),
      DocPara(
        'Le ${Dates.long(a.date)}, les associés se sont réunis en assemblée '
        "générale, sur convocation de la gérance, pour approuver les comptes "
        "de l'exercice clos le ${Dates.long(end)}.",
      ),
      const DocSection('Associés présents ou représentés'),
      DocTable(
        const ['Associé', 'Parts'],
        [
          for (final p in book.partners) [p.name, '${p.shares}'],
          ['Total', '$shares'],
        ],
        const [3, 1],
      ),
      DocPara("$manager préside l'assemblée."),
      const DocSection('Première résolution : approbation des comptes'),
      DocPara(
        "L'assemblée approuve les comptes de l'exercice $year, qui font "
        'apparaître ${resultCents < 0 ? 'une perte' : 'un bénéfice'} de '
        '${m(resultCents.abs())}, et donne quitus à la gérance.',
      ),
      const DocPara('Vote : …'),
      const DocSection('Deuxième résolution : affectation du résultat'),
      DocPara(
        resultCents < 0
            ? "L'assemblée affecte la perte au report à nouveau, qui s'élève "
                  'désormais à ${m(rest)}.'
            : "L'assemblée affecte le bénéfice de la façon suivante, compte "
                  'tenu du report à nouveau antérieur de ${m(retainedCents)} :',
      ),
      if (resultCents >= 0) ...[
        DocBullet('dividendes : ${m(a.dividendCents)} ;'),
        DocBullet('réserves : ${m(a.reserveCents)} ;'),
        DocBullet('report à nouveau après affectation : ${m(rest)}.'),
      ],
      const DocPara('Vote : …'),
      DocSignatures([
        for (final p in book.partners) DocSigner('Associé', p.name),
      ], intro: 'Fait à $city, le ${Dates.long(a.date)}'),
    ],
  );
}
