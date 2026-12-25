import '../../../core/format.dart';
import '../models/listing.dart';
import 'listing_catalog.dart';
import 'listing_import.dart';
import 'study.dart';

/// Questions à poser à l'agent, d'après ce que la fiche ne dit pas.
List<String> agentQuestions(ListingAnalysis a) {
  final l = a.listing;
  bool alert(String type) => l.alerts.any((c) => c.type == type);
  final spaces = [
    for (final s in l.spaces)
      if (s.surface == null || s.height == null || s.inLiving == null)
        '${findingLabel(FindingFamily.espace, s.type)} : ${[if (s.surface == null) 'quelle surface', if (s.height == null) 'quelle hauteur sous plafond', if (s.inLiving == null) 'déjà compté dans la surface habitable'].join(', ')} ?',
  ];
  return [
    if (l.priceCents == null) 'Quel est le prix, honoraires compris ?',
    if (l.address.trim().isEmpty) 'Quelle est l’adresse exacte ?',
    if (l.livingArea == null) 'Quelle est la surface habitable ?',
    ...spaces,
    if (l.spaces.isEmpty && l.type != ListingType.appartement)
      'Y a-t-il des combles, une cave, un garage ou une dépendance ? Quelles '
          'surfaces et hauteurs ?',
    if (l.existingUnits == null)
      'Combien de logements sont déclarés aux impôts et à la mairie ?'
    else if (l.existingUnits! > 1)
      'Les ${l.existingUnits} logements sont-ils tous déclarés et autorisés ?',
    if (l.type != ListingType.appartement)
      l.landArea == null
          ? 'Quelles parcelles sont vendues, et quelle surface de terrain ?'
          : 'Quelles parcelles sont vendues ? Numéros au cadastre ?',
    if (l.propertyTaxCents == null)
      'Quel est le montant de la taxe foncière, hors ordures ménagères ?',
    'Combien de compteurs d’eau, d’électricité et de gaz ?',
    alert('servitude')
        ? 'La servitude citée : laquelle, au profit de qui, est-elle écrite ?'
        : 'Y a-t-il des servitudes (passage, vue, réseaux) ?',
    'Tout-à-l’égout ou assainissement individuel ? Dernier contrôle ?',
    if (l.coOwnership ?? l.type == ListingType.appartement)
      'Copropriété : charges par an, travaux votés, impayés ?',
    if (l.dpe.isEmpty) 'Quelle est la classe énergie (DPE) ?',
    if (const {'E', 'F', 'G'}.contains(l.dpe) &&
        l.type != ListingType.appartement)
      'L’audit énergétique est-il fait ? Peut-on le recevoir ?',
    if (l.year == null) 'Quelle est l’année de construction ?',
    if (l.condition == ListingCondition.inconnu)
      'Quels travaux sont à prévoir ? Lesquels ont été faits, et quand ?',
    if (l.type == ListingType.immeuble || (l.existingUnits ?? 0) > 1)
      if (l.currentRentCents == null)
        'Quels logements sont loués, à quel loyer, avec quels baux ?',
    if (a.urban.doubts.isNotEmpty || a.outlook != DivisionOutlook.none)
      'Un certificat d’urbanisme a-t-il été demandé ? Quelle réponse ?',
    'Pourquoi le vendeur vend-il, et depuis quand ?',
    for (final c in l.toCheck) '$c ?',
  ];
}

/// Dossier proposé pour ranger les documents de la piste.
String driveFolder(Listing l, DateTime now) {
  final name = [
    l.type == ListingType.inconnu ? 'Bien' : l.type.label,
    l.city,
    l.address.trim(),
  ].where((s) => s.isNotEmpty).join(' ');
  // Une barre oblique ferait un sous-dossier.
  return '01 - Recherche de Biens/${now.year}/${name.replaceAll('/', '-')}';
}

/// Résumé de l'étude, gardé dans le carnet de la piste : l'étude de l'annonce
/// suit les réglages, ce texte garde les chiffres du jour.
String studySummary(ListingAnalysis a, DateTime now) {
  final l = a.listing;
  String money(double cents) => Money.format((cents / 100).round() * 100);
  final max = a.maxPriceCents;
  final zones = a.urban.zones.map((z) => z.zone.code).join(' ou ');
  return [
    'Étude de l’annonce au ${Dates.day(now)}, avant impôt et avant visite.',
    if (max != null)
      max <= 0
          ? 'Aucun prix n’atteint les objectifs.'
          : 'Prix maximum : ${money(max)}'
                '${l.priceCents == null ? '' : ' (affiché ${money(l.priceCents! * 1.0)})'}.',
    for (final s in a.scenarios)
      '${s.kind.code}. ${s.kind.label} : ${s.units.length} '
          'logement${s.units.length > 1 ? 's' : ''}, loyer '
          '${money(s.rentCents)}, travaux ${money(s.worksCents)}'
          '${a.hasPrice ? ', rendement ${Pct.ratio(s.quick.grossYield)}, '
                    'cash-flow ${money(s.quick.monthlyCashflowCents)} par mois' : ''}.',
    if (a.marketGap case final gap?) 'Prix affiché : ${gapText(gap)}.',
    if (zones.isNotEmpty) 'Zone du PLU : $zones.',
    if (a.urban.doubts.isNotEmpty)
      'À vérifier : ${a.urban.doubts.join(' ; ')}.',
  ].join('\n');
}
