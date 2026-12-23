import '../../../core/format.dart';
import '../lease_document/doc_model.dart';
import '../lease_document/lease_doc_data.dart';
import '../models/inspection.dart';

/// Ce qui empêche de générer l'état des lieux (mentions exigées par
/// l'article 2 du décret n° 2016-382 du 30 mars 2016).
List<String> inspectionBlockers(LeaseDocData d) => [
  if (d.landlords.any((l) => l.signatureName.trim().isEmpty))
    'Nom du bailleur manquant (fiche de la société ou « Nom propre »).',
  if (d.tenants.isEmpty) 'Aucun locataire sur le bail.',
  if (d.property.fullAddress.isEmpty) 'Adresse du logement manquante.',
];

/// Ce qui reste à compléter, à l'écran ou à la main sur le papier.
List<String> inspectionWarnings(Inspection i, {Inspection? entry}) => [
  if (i.content.withoutCondition case final n when n > 0)
    '$n ligne${n > 1 ? 's' : ''} sans état : les lettres à entourer seront '
        'imprimées pour remplir à la main.',
  if (i.kind == InspectionKind.sortie) ...[
    if (i.newAddress.trim().isEmpty)
      'Nouvelle adresse du locataire à compléter.',
    if (entry == null && i.entryDate == null)
      'Date de l’état des lieux d’entrée à compléter.',
  ],
];

const _blank = '______________________________';

String _or(String value) => value.trim().isEmpty ? _blank : value.trim();

/// État des lieux d'entrée ou de sortie, document distinct du bail.
/// [entry] : état des lieux d'entrée, imprimé en regard à la sortie.
DocFile inspectionDocFile(LeaseDocData d, Inspection i, {Inspection? entry}) {
  final leaving = i.kind == InspectionKind.sortie;
  final p = d.property;
  final c = i.content;
  final letters = ItemCondition.values.map((c) => c.letter).join('   ');

  String label(InspectionItem x) =>
      x.quantity > 1 ? '${x.label} (× ${x.quantity})' : x.label;

  // Le nom de la pièce sert d'en-tête : il reste collé à son tableau et se
  // répète si le tableau change de page.
  DocTable states(String title, List<InspectionItem> items) => leaving
      ? DocTable(
          [title, 'État à l’entrée', 'État à la sortie', 'Observations'],
          [
            for (final x in items)
              [
                label(x),
                entry?.content.find(x.key)?.stateText ?? '',
                x.condition?.label ?? letters,
                x.note,
              ],
          ],
          const [4, 3, 2, 4],
        )
      : DocTable(
          [title, 'État', 'Observations'],
          [
            for (final x in items)
              [label(x), x.condition?.label ?? letters, x.note],
          ],
          const [4, 2, 5],
        );

  DocTable values(
    List<String> headers,
    List<InspectionItem> items, {
    bool reference = false,
  }) => DocTable(
    [
      headers.first,
      if (reference) 'Numéro',
      if (leaving) '${headers.last} à l’entrée',
      leaving ? '${headers.last} à la sortie' : headers.last,
      'Observations',
    ],
    [
      for (final x in items)
        [
          x.label,
          if (reference) x.reference,
          if (leaving) entry?.content.find(x.key)?.value ?? '',
          x.value,
          x.note,
        ],
    ],
    [4, if (reference) 3, if (leaving) 2, 2, 3],
  );

  final entryDate = entry?.date ?? i.entryDate;
  final copies = d.landlords.length + d.tenants.length;
  final kind = leaving ? 'de sortie' : 'd’entrée';
  return DocFile(
    title: 'État des lieux $kind - ${p.name}',
    author: d.landlords.map((l) => l.signatureName).join(', '),
    footerNote:
        'État des lieux $kind – article 3-2 de la loi n° 89-462 du 6 juillet '
        '1989 et décret n° 2016-382 du 30 mars 2016',
    blocks: [
      DocTitle('ÉTAT DES LIEUX ${leaving ? 'DE SORTIE' : 'D’ENTRÉE'}'),
      DocCentered('Établi le ${Dates.long(i.date)}', bold: true),
      const DocCentered(
        'Établi contradictoirement entre les parties, joint au contrat de '
        'location',
        small: true,
      ),
      const DocSection('Parties'),
      for (final l in d.landlords) ...[
        const DocSub('Bailleur'),
        for (final (label, value) in l.lines)
          if (value.trim().isNotEmpty) DocField(label, value),
      ],
      DocSub(d.colocation ? 'Colocataires' : 'Locataire'),
      for (final t in d.tenants) DocField('Nom et prénom', t.formalName),
      if (leaving) DocField('Nouveau domicile', _or(i.newAddress)),
      if (i.representative.trim().isNotEmpty)
        DocField('Personne mandatée', i.representative.trim()),
      const DocSection('Logement'),
      DocField('Adresse', p.fullAddress),
      DocField(
        'Désignation',
        [
          p.type.label,
          if (d.dwelling.buildingPart.trim().isNotEmpty)
            'bâtiment ${d.dwelling.buildingPart.trim()}',
          if (d.dwelling.staircase.trim().isNotEmpty)
            'escalier ${d.dwelling.staircase.trim()}',
          if (p.floor.trim().isNotEmpty) 'étage ${p.floor.trim()}',
          if (p.door.trim().isNotEmpty) 'porte ${p.door.trim()}',
          if (p.surface != null)
            '${p.surface!.toString().replaceAll(RegExp(r'\.0$'), '').replaceAll('.', ',')} m²',
          p.furnished ? 'loué meublé' : 'loué vide',
        ].join(', '),
      ),
      if (p.privateAnnexes.trim().isNotEmpty)
        DocField('Locaux accessoires', p.privateAnnexes.trim()),
      DocField('Bail', 'prenant effet le ${Dates.day(d.lease.startDate)}'),
      if (leaving)
        DocField(
          'État des lieux d’entrée',
          entryDate == null ? _blank : 'établi le ${Dates.day(entryDate)}',
        ),
      if (c.meters.isNotEmpty) ...[
        const DocSection('Relevé des compteurs'),
        values(const ['Compteur', 'Relevé'], c.meters, reference: true),
      ],
      if (c.keys.isNotEmpty) ...[
        const DocSection('Clés et moyens d’accès'),
        values(const ['Destination', 'Nombre'], c.keys),
      ],
      if (c.rooms.isNotEmpty) const DocSection('État des pièces'),
      DocPara(
        'Légende : '
        '${ItemCondition.values.map((c) => '${c.letter} = ${c.label.toLowerCase()}').join(', ')}. '
        'Entourer la lettre lorsque l’état n’est pas déjà imprimé.',
        small: true,
      ),
      for (final r in c.rooms)
        if (r.items.isNotEmpty) ...[
          states(r.name, r.items),
          const DocPara('', small: true),
        ],
      if (c.furniture.isNotEmpty) ...[
        const DocSection('Inventaire et état détaillé du mobilier'),
        states('Meuble ou équipement', c.furniture),
      ],
      const DocSection('Observations générales'),
      DocPara(
        i.observations.trim().isEmpty
            ? '$_blank$_blank$_blank\n\n$_blank$_blank$_blank'
            : i.observations.trim(),
      ),
      if (!leaving)
        const DocPara(
          'Le locataire peut demander au bailleur de compléter l’état des '
          'lieux d’entrée dans un délai de dix jours à compter de son '
          'établissement, et, pour les éléments de chauffage, pendant le '
          'premier mois de la période de chauffe.',
          small: true,
        ),
      DocSignatures(
        intro:
            'Fait à ${_or(i.place)}, le ${Dates.day(i.date)}, en $copies '
            'exemplaires, dont un remis à chaque partie.',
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
    ],
  );
}

/// Nom du fichier, sur le modèle de celui du bail.
String inspectionFileStem(LeaseDocData d, Inspection i) =>
    d.fileStem.replaceFirst(
      'Bail_',
      'EtatDesLieux_${i.kind == InspectionKind.sortie ? 'Sortie' : 'Entree'}_',
    );
