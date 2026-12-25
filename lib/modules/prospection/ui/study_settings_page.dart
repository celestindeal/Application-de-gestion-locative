import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../listing_providers.dart';
import '../logic/listing_catalog.dart';
import '../logic/listing_text.dart';
import '../models/study_settings.dart';
import 'zone_bar.dart';

const studySettingsPath = '/prospection/annonces/hypotheses';

/// Hypothèses de l'étude des annonces, par rubrique.
class StudySettingsPage extends ConsumerWidget {
  const StudySettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(studySettingsProvider).value;
    return PageScaffold(
      title: 'Hypothèses des annonces',
      breadcrumbs: const [
        ('Prospection', '/prospection'),
        ('Réglages', prospectSettingsPath),
      ],
      maxWidth: AppTokens.formWidth,
      body: settings == null
          ? const AppLoading()
          // Une version des réglages : un import remplit les champs.
          : _Form(key: ValueKey(settings.updatedAt), settings: settings),
    );
  }
}

class _Form extends ConsumerStatefulWidget {
  const _Form({super.key, required this.settings});
  final StudySettings settings;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

typedef _RentRow = ({
  TextEditingController city,
  TextEditingController rent,
  TextEditingController min,
  TextEditingController max,
  RentReference from,
});

class _FormState extends ConsumerState<_Form> {
  final _form = GlobalKey<FormState>();
  late final _params = {
    for (final p in StudyParam.values)
      p: TextEditingController(text: _text(p, widget.settings[p])),
  };
  static final _spaces = [
    for (final t in findingCatalog)
      if (t.family == FindingFamily.espace) t,
  ];
  late final _usable = {
    for (final t in _spaces)
      t.code: TextEditingController(
        text: Pct.toInput(
          widget.settings.usablePct[t.code] ?? t.usablePct.toDouble(),
        ),
      ),
  };
  late final _grid = TextEditingController(text: widget.settings.priceGridUrl);
  late final List<_RentRow> _rents = [
    for (final r in widget.settings.rents) _rentRow(r),
  ];
  late final List<bool?> _houses = [
    for (final r in widget.settings.rents) r.house,
  ];
  late bool _accounting = widget.settings.withAccounting;

  static _RentRow _rentRow(RentReference r) {
    TextEditingController number(double? v) =>
        TextEditingController(text: v == null ? '' : Pct.toInput(v));
    return (
      city: TextEditingController(text: r.city),
      rent: TextEditingController(
        text: r.centsPerSqm == 0 ? '' : Money.toInput(r.centsPerSqm),
      ),
      min: number(r.minArea),
      max: number(r.maxArea),
      from: r,
    );
  }

  static String _text(StudyParam p, num v) => p.unit == StudyUnitKind.euros
      ? Money.toInput(v.round())
      : Pct.toInput(v.toDouble());

  static num? _parse(StudyParam p, String s) =>
      p.unit == StudyUnitKind.euros ? Money.parse(s) : Pct.parse(s);

  static String _unit(StudyParam p) => switch (p.unit) {
    StudyUnitKind.euros => '€',
    StudyUnitKind.pct => '%',
    StudyUnitKind.sqm => 'm²',
    StudyUnitKind.years => 'ans',
    StudyUnitKind.points => 'points',
    StudyUnitKind.months => 'mois',
    StudyUnitKind.count => 'ventes',
    StudyUnitKind.minutes => 'min',
  };

  static void _disposeRent(_RentRow r) {
    for (final c in [r.city, r.rent, r.min, r.max]) {
      c.dispose();
    }
  }

  @override
  void dispose() {
    for (final c in [..._params.values, ..._usable.values, _grid]) {
      c.dispose();
    }
    _rents.forEach(_disposeRent);
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) {
      showMessage(context, 'Une valeur est à corriger.', error: true);
      return;
    }
    final now = DateTime.now();
    final params = {
      for (final e in _params.entries) e.key: _parse(e.key, e.value.text)!,
    };
    final usable = {
      for (final t in _spaces)
        if (Pct.parse(_usable[t.code]!.text) case final v?
            when v != t.usablePct)
          t.code: v.clamp(0, 100).toDouble(),
    };
    final rents = [
      for (final (i, r) in _rents.indexed)
        if (Money.parse(r.rent.text) case final cents? when cents > 0)
          RentReference(
            city: r.city.text.trim(),
            centsPerSqm: cents,
            house: _houses[i],
            minArea: Pct.parse(r.min.text),
            maxArea: Pct.parse(r.max.text),
            // Un loyer changé porte la date du changement.
            date: cents == r.from.centsPerSqm ? r.from.date : now,
            source: r.from.source,
          ),
    ];
    showMessage(context, 'Hypothèses enregistrées');
    await updateStudySettings(
      ref.read(studySettingsRepositoryProvider),
      (s) => s
          .withParams(params)
          .copyWith(
            withAccounting: _accounting,
            usablePct: usable,
            rents: rents,
            priceGridUrl: _grid.text.trim(),
          ),
    );
  }

  Widget _field(StudyParam p) => AppTextField(
    controller: _params[p]!,
    label: p.label,
    suffixText: _unit(p),
    helper: p.helper,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    validator: (v) {
      final n = _parse(p, v ?? '');
      return n == null || n < p.min || n > p.max
          ? 'Entre ${_text(p, p.min)} et ${_text(p, p.max)}'
          : null;
    },
  );

  List<Widget> _pairs(List<Widget> fields) => [
    for (var i = 0; i < fields.length; i += 2)
      FieldRow(
        children: [
          fields[i],
          if (i + 1 < fields.length) fields[i + 1] else const SizedBox(),
        ],
      ),
  ];

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: PageContent(
      top: AppSpace.s,
      maxWidth: AppTokens.formWidth,
      children: [
        Row(
          children: [
            const Expanded(
              child: AppHint(
                'Une étude figée garde les hypothèses du jour où elle l’a été.',
              ),
            ),
            FilledButton(onPressed: _save, child: const Text('Enregistrer')),
          ],
        ),
        for (final section in StudySection.values)
          AppSection(
            title: section.label,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ..._pairs([
                  for (final p in StudyParam.values)
                    if (p.section == section) _field(p),
                ]),
                if (section == StudySection.works)
                  AppTextField(
                    controller: _grid,
                    label: 'Lien vers votre grille de prix',
                    hint: 'https://',
                    validator: (v) =>
                        (v ?? '').trim().isEmpty || webLink(v!) != null
                        ? null
                        : 'Lien invalide',
                  ),
                if (section == StudySection.charges)
                  AppCheck(
                    title: 'Compter la comptabilité et la banque',
                    value: _accounting,
                    onChanged: (v) => setState(() => _accounting = v),
                  ),
                if (section == StudySection.rents) ..._rentFields(),
              ],
            ),
          ),
        AppSection(
          title: 'Part utilisable des espaces',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AppHint(
                'Hypothèses de tri, sans valeur technique. Une valeur saisie '
                'sur l’annonce les remplace.',
              ),
              ..._pairs([
                for (final t in _spaces)
                  AppTextField(
                    controller: _usable[t.code]!,
                    label: t.label,
                    suffixText: '%',
                    keyboardType: TextInputType.number,
                    validator: (v) => switch (Pct.parse(v)) {
                      final n? when n >= 0 && n <= 100 => null,
                      _ => 'Entre 0 et 100',
                    },
                  ),
              ]),
            ],
          ),
        ),
      ],
    ),
  );

  List<Widget> _rentFields() => [
    const SectionTitle('Loyers relevés'),
    const AppHint(
      'Hors charges, au m² et par mois. Ils passent avant la carte de l’ANIL.',
    ),
    for (final (i, r) in _rents.indexed) ...[
      FieldRow(
        key: ObjectKey(r.city),
        children: [
          AppTextField(
            controller: r.city,
            label: 'Commune',
            helper: r.from.date == null
                ? null
                : 'Relevé le ${Dates.day(r.from.date!)}',
            validator: (v) => (v ?? '').trim().isEmpty ? 'À remplir' : null,
          ),
          AppTextField(
            controller: r.rent,
            label: 'Loyer au m²',
            suffixText: '€',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            validator: (v) => (Money.parse(v) ?? 0) > 0 ? null : 'À remplir',
          ),
        ],
      ),
      FieldRow(
        key: ObjectKey(r.rent),
        children: [
          AppDropdown<bool?>(
            label: 'Bien',
            value: _houses[i],
            items: const {null: 'Tous', false: 'Appartement', true: 'Maison'},
            onChanged: (v) => _houses[i] = v,
          ),
          AppTextField(
            controller: r.min,
            label: 'À partir de',
            suffixText: 'm²',
          ),
          AppTextField(
            controller: r.max,
            label: 'Jusqu’à',
            suffixText: 'm²',
            suffixIcon: IconButton(
              tooltip: 'Retirer ce loyer',
              icon: const Icon(AppIcons.delete),
              onPressed: () => setState(() {
                _houses.removeAt(i);
                _disposeRent(_rents.removeAt(i));
              }),
            ),
          ),
        ],
      ),
    ],
    Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: () => setState(() {
          _rents.add(_rentRow(const RentReference(city: '', centsPerSqm: 0)));
          _houses.add(null);
        }),
        icon: const Icon(AppIcons.add),
        label: const Text('Ajouter un loyer'),
      ),
    ),
  ];
}
