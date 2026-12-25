import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/platform/file_io.dart';
import '../../../core/ui/ui.dart';
import '../../../domain/dpe_rules.dart';
import '../listing_providers.dart';
import '../listing_service.dart';
import '../logic/listing_catalog.dart';
import '../logic/listing_text.dart';
import '../logic/study.dart';
import '../logic/urban.dart';
import '../models/listing.dart';
import '../models/listing_checks.dart';
import 'commune_rules_page.dart';

/// Zone du PLU, règle de la commune, risques et DPE.
class ListingUrbanView extends ConsumerStatefulWidget {
  const ListingUrbanView(this.listing, {super.key});
  final Listing listing;

  @override
  ConsumerState<ListingUrbanView> createState() => _ListingUrbanViewState();
}

class _ListingUrbanViewState extends ConsumerState<ListingUrbanView> {
  bool _running = false;

  ListingStore get _store => ref.read(listingStoreProvider);

  Future<void> _run() async {
    setState(() => _running = true);
    // La zone du PLU demande une adresse située.
    final located = await _store.locate(widget.listing.id);
    final checked = await _store.checkPlace(widget.listing.id, force: true);
    final ok = located && checked;
    if (!mounted) return;
    setState(() => _running = false);
    if (!ok) {
      showMessage(
        context,
        'Un service ne répond pas : contrôle à refaire plus tard.',
        error: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = ref.watch(analysesProvider)[widget.listing.id];
    if (a == null) return const SizedBox.shrink();
    final u = a.urban, l = a.listing, c = u.checks;
    final located = l.currentPlace?.hasPoint ?? false;
    final canRun = checksKey(l, a.cityCode).isNotEmpty;
    return AppSection(
      title: 'Urbanisme et risques',
      action: canRun
          ? TextButton(
              onPressed: _running ? null : _run,
              child: Text(
                _running
                    ? 'Contrôle…'
                    : c == null
                    ? 'Contrôler'
                    : 'Refaire',
              ),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ..._plu(context, a, located),
          const SectionTitle('Risques'),
          ..._risks(c, located, canRun),
          if (u.doubts.isNotEmpty || (c?.verified ?? false))
            AppCheck(
              title: 'Urbanisme et risques vérifiés',
              subtitle: 'Ces points ne pèsent plus sur l’avis',
              value: c!.verified,
              onChanged: (v) => _store.changeChecks(l.id, {'verified': v}),
            ),
          const SectionTitle('Énergie'),
          ..._energy(a),
        ],
      ),
    );
  }

  List<Widget> _plu(BuildContext context, ListingAnalysis a, bool located) {
    final u = a.urban, c = u.checks, l = a.listing;
    final all = c?.zones ?? const <PluZone>[];
    final hint = !located && l.placeQuery.isNotEmpty
        ? l.currentPlace == null || l.currentPlace!.failed
              ? 'Adresse pas encore située : relancez le contrôle.'
              : 'Adresse non reconnue : vérifiez-la pour lire la zone du PLU.'
        : !located
        ? 'Il manque l’adresse, ou au moins la rue, pour lire la zone du PLU.'
        : c == null
        ? 'Zone du PLU pas encore cherchée.'
        : c.zonesFailed
        ? 'Service indisponible : zone du PLU à refaire.'
        : all.isEmpty
        ? 'Aucun zonage publié à cet endroit : à demander en mairie.'
        : null;
    return [
      if (hint != null) AppHint(hint),
      if (all.length > 1) ...[
        AppNotice(
          u.exact
              ? 'Plusieurs zones publiées à cette adresse : lisez le plan.'
              : 'Position approximative : adresse exacte nécessaire. Zones '
                    'possibles autour de la rue :',
          tone: AppTone.warn,
        ),
        const SizedBox(height: AppSpace.s),
        AppDropdown<String>(
          label: 'Zone du bien',
          value: c!.chosenZone,
          items: {'': 'Pas encore sûre', for (final z in all) z.code: z.code},
          onChanged: (v) => _store.changeChecks(l.id, {'chosenZone': v ?? ''}),
        ),
      ],
      for (final z in u.zones) ...[
        StatusText(
          'Zone ${z.zone.code}',
          tone: switch (z.level) {
            FindingLevel.rouge => AppTone.bad,
            FindingLevel.orange => AppTone.warn,
            _ => AppTone.neutral,
          },
          detail: z.text,
          stacked: true,
        ),
        if (z.zone.label.isNotEmpty) AppHint(z.zone.label),
        if (z.rule case final r?) ...[
          InfoRow(
            'Votre règle (${r.statusLabel})',
            [r.extraUnit.label, r.note].where((s) => s.isNotEmpty).join('. '),
          ),
          InfoRow('Stationnement', r.parking),
        ],
        if (webLink(z.zone.url) != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => FileIO.openUrl(z.zone.url),
              icon: const Icon(AppIcons.external),
              label: Text('Règlement de la zone ${z.zone.code}'),
            ),
          ),
      ],
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: () => context.go(communeRulesPath),
          child: const Text('Règles par commune'),
        ),
      ),
      const AppHint(urbanReminder),
    ];
  }

  List<Widget> _risks(ListingChecks? c, bool located, bool canRun) => [
    if (!canRun)
      const AppHint('Il manque la commune pour chercher les risques.')
    else if (c == null)
      const AppHint('Risques pas encore cherchés.')
    else if (c.risksFailed)
      const AppHint('Géorisques ne répond pas : contrôle à refaire.')
    else if (c.risks?.isEmpty ?? true)
      const AppHint('Aucun risque signalé.')
    else ...[
      if (!located)
        const AppHint('Risques de la commune entière, pas du bien.'),
      for (final r in c.risks!)
        InfoRow(r.label, r.status.isEmpty ? 'Signalé' : r.status),
    ],
    if (c != null && webLink(c.risksUrl) != null)
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => FileIO.openUrl(c.risksUrl),
          icon: const Icon(AppIcons.external),
          label: const Text('Rapport Géorisques'),
        ),
      ),
  ];

  List<Widget> _energy(ListingAnalysis a) {
    final dpe = a.listing.dpe;
    final end = dpeRentalEnd[dpe];
    final over = end != null && !end.isAfter(DateTime.now());
    return [
      if (dpe.isEmpty)
        const AppHint('Classe énergie inconnue.')
      else
        StatusText(
          'DPE $dpe',
          tone: over
              ? AppTone.bad
              : end != null
              ? AppTone.warn
              : AppTone.neutral,
          detail: end == null
              ? 'aucune date limite de location'
              : over
              ? 'location interdite depuis le ${Dates.day(end)}, sans travaux'
              : 'louable jusqu’au '
                    '${Dates.day(DateTime(end.year, end.month, end.day - 1))}',
          stacked: true,
        ),
      if (a.outlook != DivisionOutlook.none)
        const AppHint('Après division, il faut un DPE par logement.'),
    ];
  }
}
