import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/platform/file_io.dart';
import '../../../core/ui/ui.dart';
import '../../../services/geo_service.dart';
import '../../../services/public_http.dart';
import '../listing_providers.dart';
import '../listing_service.dart';
import '../logic/zone.dart';
import '../models/prospect_settings.dart';
import '../models/study_settings.dart';
import '../models/travel_table.dart';
import 'commune_rules_page.dart';
import 'dictionary_page.dart';
import 'study_settings_page.dart';
import 'zone_bar.dart';

/// Réglages de la zone : point de départ, communes, correction des temps.
class ProspectSettingsPage extends ConsumerWidget {
  const ProspectSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = ref.watch(prospectSettingsProvider).value;
    if (loaded == null) {
      return const PageScaffold(
        title: 'Réglages des annonces',
        breadcrumbs: [('Prospection', '/prospection')],
        body: AppLoading(),
      );
    }
    final zone = ref.watch(zoneProvider);
    return PageScaffold(
      title: 'Réglages des annonces',
      breadcrumbs: const [('Prospection', '/prospection')],
      maxWidth: AppTokens.formWidth,
      actions: [
        AppMenuButton<String>(
          onSelected: (v) =>
              v == 'exporter' ? _export(ref, loaded) : _import(context, ref),
          items: [
            AppMenuItem(
              value: 'importer',
              icon: AppIcons.upload,
              label: 'Importer un fichier de réglages',
            ),
            AppMenuItem(
              value: 'exporter',
              icon: AppIcons.download,
              label: 'Exporter les réglages',
            ),
          ],
        ),
      ],
      children: [
        AppSection(
          title: 'Étude des annonces',
          child: Column(
            children: [
              AppListRow(
                first: true,
                icon: AppIcons.simulation,
                title: 'Hypothèses et objectifs',
                subtitle: 'Travaux, prêt, charges, loyers, score',
                onTap: () => context.go(studySettingsPath),
              ),
              AppListRow(
                icon: AppIcons.search,
                title: 'Dictionnaire de lecture',
                subtitle: 'Expressions cherchées dans les annonces',
                onTap: () => context.go(dictionaryPath),
              ),
              AppListRow(
                icon: AppIcons.map,
                title: 'Règles par commune',
                subtitle: 'Division et stationnement, zone par zone',
                onTap: () => context.go(communeRulesPath),
              ),
            ],
          ),
        ),
        _Origin(settings: loaded, zone: zone),
        // Une clé par version des réglages : un import remplit les champs.
        _Limits(
          key: ValueKey((
            loaded.departments.join(),
            loaded.radiusKm,
            loaded.marginMinutes,
            loaded.smallAreaSqm,
          )),
          settings: loaded,
        ),
        if (zone.table != null) ...[
          _Correction(zone: zone),
          _Communes(zone: zone),
        ],
      ],
    );
  }

  Future<void> _export(WidgetRef ref, ProspectSettings s) => FileIO.saveOrShare(
    Uint8List.fromList(
      utf8.encode(
        exportSettings(
          s,
          ref.read(studySettingsProvider).value ?? StudySettings(),
        ),
      ),
    ),
    'reglages-prospection.json',
    'application/json',
  );

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final content = await FileIO.pickTextFile();
    if (content == null || !context.mounted) return;
    try {
      final repository = ref.read(prospectSettingsRepositoryProvider);
      final studies = ref.read(studySettingsRepositoryProvider);
      final read = importSettings(
        content,
        await repository.getById(ProspectSettings.settingsId) ??
            ProspectSettings(),
        await studies.getById(StudySettings.settingsId) ?? StudySettings(),
      );
      await repository.save(read.zone);
      await studies.save(read.study);
      if (context.mounted) showMessage(context, 'Réglages importés');
    } on FormatException catch (e) {
      if (context.mounted) showMessage(context, e.message, error: true);
    }
  }
}

Future<void> _update(
  WidgetRef ref,
  ProspectSettings Function(ProspectSettings s) change,
) => updateProspectSettings(
  ref.read(prospectSettingsRepositoryProvider),
  change,
);

/// Département d'un code INSEE (« 42234 » → « 42 », « 97411 » → « 974 »).
String departmentOf(String cityCode) =>
    cityCode.substring(0, cityCode.startsWith('97') ? 3 : 2);

class _Origin extends ConsumerWidget {
  const _Origin({required this.settings, required this.zone});
  final ProspectSettings settings;
  final Zone zone;

  Future<void> _choose(BuildContext context, WidgetRef ref) async {
    final a = await showDialog<GeoAddress>(
      context: context,
      builder: (_) => const _AddressDialog(),
    );
    if (a == null) return;
    final d = a.cityCode.length == 5 ? departmentOf(a.cityCode) : '';
    await _update(
      ref,
      (s) => s.copyWith(
        originLabel: a.label,
        originLon: a.lon,
        originLat: a.lat,
        departments: d.isEmpty || s.departments.contains(d)
            ? s.departments
            : [...s.departments, d],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(travelProgressProvider);
    final table = zone.table;
    void compute({bool restart = false}) => unawaited(
      ref.read(travelProgressProvider.notifier).compute(restart: restart),
    );
    return AppSection(
      title: 'Point de départ',
      action: OutlinedButton(
        onPressed: progress.running ? null : () => _choose(context, ref),
        child: Text(settings.hasOrigin ? 'Changer' : 'Choisir'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpace.s,
        children: [
          Text(
            settings.hasOrigin
                ? settings.originLabel.isEmpty
                      ? '${settings.originLat}, ${settings.originLon}'
                      : settings.originLabel
                : 'Aucun : les annonces ne sont pas triées par distance.',
            style: context.text.bodyMedium,
          ),
          if (settings.hasOrigin)
            AppHint(
              table == null
                  ? 'Temps de trajet non calculés.'
                  : '${table.communes.length} communes, calculées le '
                        '${Dates.day(table.computedAt)}'
                        '${table.missingCount > 0 ? ', ${table.missingCount} à compléter' : ''}. '
                        'Temps de l’IGN, sans trafic.',
            ),
          TravelProgressView(progress),
          if (settings.hasOrigin && !progress.running)
            Wrap(
              spacing: AppSpace.s,
              runSpacing: AppSpace.s,
              children: [
                if (table == null || !table.isComplete)
                  OutlinedButton.icon(
                    onPressed: compute,
                    icon: const Icon(AppIcons.sync),
                    label: Text(
                      table == null
                          ? 'Calculer les temps de trajet'
                          : 'Compléter les temps de trajet',
                    ),
                  ),
                if (table != null && table.isComplete) ...[
                  OutlinedButton.icon(
                    onPressed: compute,
                    icon: const Icon(AppIcons.sync),
                    label: const Text('Mettre à jour les communes'),
                  ),
                  TextButton(
                    onPressed: () => compute(restart: true),
                    child: const Text('Tout recalculer'),
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }
}

/// Recherche d'une adresse ou d'une commune (service de l'IGN).
class _AddressDialog extends ConsumerStatefulWidget {
  const _AddressDialog();

  @override
  ConsumerState<_AddressDialog> createState() => _AddressDialogState();
}

class _AddressDialogState extends ConsumerState<_AddressDialog> {
  final _query = TextEditingController();
  List<GeoAddress>? _results;
  String? _error;
  bool _searching = false;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _query.text.trim();
    if (q.length < 3 || _searching) return;
    setState(() {
      _searching = true;
      _error = null;
    });
    List<GeoAddress>? found;
    String? error;
    try {
      found = await ref.read(geoServiceProvider).searchAddress(q);
    } on ServiceException catch (e) {
      error = e.message;
    }
    if (!mounted) return;
    setState(() {
      _searching = false;
      _results = found;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Point de départ'),
    content: SizedBox(
      width: AppSize.reading,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppTextField(
              controller: _query,
              label: 'Adresse ou commune',
              hint: 'Ex. 1 place de la Mairie, Lyon',
            ),
            if (_error != null) AppIssue(_error!, blocking: true),
            if (_results != null && _results!.isEmpty)
              const AppHint('Aucune adresse trouvée.'),
            for (final (i, a) in (_results ?? const <GeoAddress>[]).indexed)
              AppListRow(
                first: i == 0,
                icon: AppIcons.pin,
                title: a.label,
                onTap: () => Navigator.pop(context, a),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(
        onPressed: _searching ? null : _search,
        child: Text(_searching ? 'Recherche…' : 'Rechercher'),
      ),
    ],
  );
}

class _Limits extends ConsumerStatefulWidget {
  const _Limits({super.key, required this.settings});
  final ProspectSettings settings;

  @override
  ConsumerState<_Limits> createState() => _LimitsState();
}

class _LimitsState extends ConsumerState<_Limits> {
  final _form = GlobalKey<FormState>();
  late final _departments = TextEditingController(
    text: widget.settings.departments.join(', '),
  );
  late final _radius = TextEditingController(
    text: '${widget.settings.radiusKm}',
  );
  late final _margin = TextEditingController(
    text: '${widget.settings.marginMinutes}',
  );
  late final _small = TextEditingController(
    text: '${widget.settings.smallAreaSqm}',
  );

  @override
  void dispose() {
    for (final c in [_departments, _radius, _margin, _small]) {
      c.dispose();
    }
    super.dispose();
  }

  List<String> get _codes => [
    for (final d in _departments.text.toUpperCase().split(RegExp(r'[\s,;]+')))
      if (d.isNotEmpty) d,
  ];

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final departments = _codes, radius = int.parse(_radius.text);
    final margin = int.parse(_margin.text), small = int.parse(_small.text);
    final wider =
        radius != widget.settings.radiusKm ||
        departments.join() != widget.settings.departments.join();
    showMessage(
      context,
      wider
          ? 'Réglages enregistrés. Mettez à jour les communes pour en tenir '
                'compte.'
          : 'Réglages enregistrés',
    );
    await _update(
      ref,
      (s) => s.copyWith(
        departments: departments,
        radiusKm: radius,
        marginMinutes: margin,
        smallAreaSqm: small,
      ),
    );
  }

  Widget _integer(
    TextEditingController c,
    String label,
    String unit,
    int min,
    int max, {
    String? helper,
  }) => AppTextField(
    controller: c,
    label: label,
    suffixText: unit,
    helper: helper,
    keyboardType: TextInputType.number,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    validator: (v) {
      final n = int.tryParse(v ?? '');
      return n == null || n < min || n > max ? 'Entre $min et $max' : null;
    },
  );

  @override
  Widget build(BuildContext context) => AppSection(
    title: 'Limites',
    action: FilledButton(onPressed: _save, child: const Text('Enregistrer')),
    child: Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FieldRow(
            children: [
              AppTextField(
                controller: _departments,
                label: 'Départements',
                hint: 'Ex. 69, 01',
                validator: (_) =>
                    _codes.every(RegExp(r'^(\d{2}|2[AB]|97\d)$').hasMatch)
                    ? null
                    : 'Numéros séparés par des virgules',
              ),
              _integer(_radius, 'Rayon des communes', 'km', 5, 80),
            ],
          ),
          FieldRow(
            children: [
              _integer(_margin, 'Marge « juste à côté »', 'min', 0, 30),
              _integer(
                _small,
                'Petite surface',
                'm²',
                0,
                1000,
                helper: 'En dessous : « Vérifier les dépendances ».',
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// Un trajet connu corrige tous les temps de l'IGN.
class _Correction extends ConsumerStatefulWidget {
  const _Correction({required this.zone});
  final Zone zone;

  @override
  ConsumerState<_Correction> createState() => _CorrectionState();
}

class _CorrectionState extends ConsumerState<_Correction> {
  final _minutes = TextEditingController();
  String? _code;

  @override
  void dispose() {
    _minutes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final communes = [
      for (final c in widget.zone.table!.communes)
        if (c.minutes != null) c,
    ]..sort((a, b) => a.name.compareTo(b.name));
    final known = communes.where((c) => c.code == _code).firstOrNull;
    final proposal = correctionFor(
      ignMinutes: known?.minutes,
      realMinutes: Pct.parse(_minutes.text),
    );
    final current = widget.zone.settings.correction;
    return AppSection(
      title: 'Correction des temps',
      trailing: Text(
        'actuelle : ${Pct.toInput(current)}',
        style: context.text.bodySmall,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppHint(
            'Indiquez un trajet que vous connaissez : le coefficient '
            's’applique ensuite à toutes les communes.',
          ),
          FieldRow(
            children: [
              AppDropdown<String?>(
                label: 'Commune',
                value: known?.code,
                items: {
                  null: 'Choisir',
                  for (final c in communes) c.code: c.name,
                },
                onChanged: (v) => setState(() => _code = v),
              ),
              AppTextField(
                controller: _minutes,
                label: 'Temps réel',
                suffixText: 'min',
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
          if (known != null)
            AppHint('Temps de l’IGN : ${known.minutes!.ceil()} min.'),
          const SizedBox(height: AppSpace.xs),
          Wrap(
            spacing: AppSpace.s,
            children: [
              OutlinedButton(
                onPressed: proposal == null
                    ? null
                    : () =>
                          _update(ref, (s) => s.copyWith(correction: proposal)),
                child: Text(
                  proposal == null
                      ? 'Appliquer'
                      : 'Appliquer ${Pct.toInput(proposal)}',
                ),
              ),
              if (current != 1)
                TextButton(
                  onPressed: () =>
                      _update(ref, (s) => s.copyWith(correction: 1)),
                  child: const Text('Sans correction'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Communes proches, à décocher pour les exclure, et communes ajoutées.
class _Communes extends ConsumerWidget {
  const _Communes({required this.zone});
  final Zone zone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = zone.settings;
    final minutes = ref.watch(zoneMinutesProvider);
    final listed = <CommuneTravel>[], others = <CommuneTravel>[];
    for (final c in zone.table!.communes) {
      final state = zone.stateOfCommune(c, maxMinutes: minutes);
      final near = state == ZoneState.inside || state == ZoneState.margin;
      (near || state == ZoneState.excluded ? listed : others).add(c);
    }
    listed.sort(
      (a, b) => (a.minutes ?? double.infinity).compareTo(
        b.minutes ?? double.infinity,
      ),
    );
    others.sort((a, b) => a.name.compareTo(b.name));
    void toggle(CommuneTravel c, bool keep) => _update(
      ref,
      (s) => s.copyWith(
        excluded: [
          for (final x in s.excluded)
            if (x != c.code) x,
          if (!keep) c.code,
        ],
      ),
    );
    return AppSection(
      title: 'Communes',
      trailing: Text(
        'jusqu’à $minutes min, plus ${s.marginMinutes} min de marge',
        style: context.text.bodySmall,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppHint(
            'Décochez une commune pour ne jamais voir ses annonces.',
          ),
          LayoutBuilder(
            builder: (context, box) {
              final columns = box.maxWidth < AppSize.fieldRow ? 1 : 2;
              return Wrap(
                children: [
                  for (final c in listed)
                    SizedBox(
                      width: box.maxWidth / columns,
                      child: AppCheck(
                        title: c.name,
                        subtitle: [
                          if (zone.correctedMinutes(c) case final m?)
                            '${m.ceil()} min',
                          if (s.excluded.contains(c.code))
                            'exclue'
                          else if (s.included.contains(c.code))
                            'ajoutée',
                        ].join(' · '),
                        value: !s.excluded.contains(c.code),
                        onChanged: (v) => toggle(c, v),
                      ),
                    ),
                ],
              );
            },
          ),
          AppDropdown<String?>(
            // Après un choix, la liste repart de « Choisir ».
            key: ValueKey(s.included.join()),
            label: 'Ajouter une commune plus lointaine',
            value: null,
            items: {null: 'Choisir', for (final c in others) c.code: c.name},
            onChanged: (code) {
              if (code == null) return;
              _update(ref, (s) => s.copyWith(included: [...s.included, code]));
            },
          ),
          Wrap(
            spacing: AppSpace.s,
            runSpacing: AppSpace.s,
            children: [
              for (final c in zone.table!.communes)
                if (s.included.contains(c.code))
                  InputChip(
                    label: Text(c.name),
                    deleteIcon: const Icon(AppIcons.close),
                    deleteButtonTooltipMessage: 'Retirer',
                    onDeleted: () => _update(
                      ref,
                      (s) => s.copyWith(
                        included: [
                          for (final x in s.included)
                            if (x != c.code) x,
                        ],
                      ),
                    ),
                  ),
            ],
          ),
        ],
      ),
    );
  }
}
