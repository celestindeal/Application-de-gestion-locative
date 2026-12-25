import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ui/ui.dart';
import '../listing_providers.dart';
import '../logic/urban.dart';
import '../models/listing_checks.dart';
import '../models/study_settings.dart';
import 'zone_bar.dart';

const communeRulesPath = '/prospection/annonces/regles';

/// Règles d'urbanisme lues par l'utilisateur, commune par commune.
class CommuneRulesPage extends ConsumerWidget {
  const CommuneRulesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(studySettingsProvider).value;
    return PageScaffold(
      title: 'Règles par commune',
      breadcrumbs: const [
        ('Prospection', '/prospection'),
        ('Réglages', prospectSettingsPath),
      ],
      maxWidth: AppTokens.formWidth,
      body: settings == null
          ? const AppLoading()
          : _Rules(key: ValueKey(settings.updatedAt), settings: settings),
    );
  }
}

class _Row {
  _Row(CommuneRule r)
    : city = TextEditingController(text: r.city),
      zones = TextEditingController(text: r.zones),
      note = TextEditingController(text: r.note),
      parking = TextEditingController(text: r.parking),
      source = TextEditingController(text: r.source),
      extraUnit = r.extraUnit,
      readAt = r.readAt,
      confirmed = r.confirmed;
  final TextEditingController city, zones, note, parking, source;
  ExtraUnitRule extraUnit;
  DateTime? readAt;
  bool confirmed;

  CommuneRule get rule => CommuneRule(
    city: city.text.trim(),
    zones: zones.text.trim(),
    extraUnit: extraUnit,
    note: note.text.trim(),
    parking: parking.text.trim(),
    source: source.text.trim(),
    readAt: readAt,
    confirmed: confirmed,
  );

  void dispose() {
    for (final c in [city, zones, note, parking, source]) {
      c.dispose();
    }
  }
}

class _Rules extends ConsumerStatefulWidget {
  const _Rules({super.key, required this.settings});
  final StudySettings settings;

  @override
  ConsumerState<_Rules> createState() => _RulesState();
}

class _RulesState extends ConsumerState<_Rules> {
  final _form = GlobalKey<FormState>();
  late final _rows = [for (final r in widget.settings.rules) _Row(r)];

  @override
  void dispose() {
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) {
      showMessage(context, 'Une valeur est à compléter.', error: true);
      return;
    }
    final rules = [for (final r in _rows) r.rule];
    showMessage(context, 'Règles enregistrées');
    await updateStudySettings(
      ref.read(studySettingsRepositoryProvider),
      (s) => s.copyWith(rules: rules),
    );
  }

  static String? _required(String? v) =>
      (v ?? '').trim().isEmpty ? 'À remplir' : null;

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: PageContent(
      top: AppSpace.s,
      spacing: AppSpace.xl,
      maxWidth: AppTokens.formWidth,
      children: [
        Row(
          children: [
            const Expanded(child: AppHint(urbanReminder)),
            FilledButton(onPressed: _save, child: const Text('Enregistrer')),
          ],
        ),
        for (final r in _rows)
          AppSection(
            key: ObjectKey(r),
            title: r.city.text.isEmpty
                ? 'Nouvelle règle'
                : '${r.city.text}, ${r.zones.text}',
            action: IconButton(
              tooltip: 'Retirer cette règle',
              icon: const Icon(AppIcons.delete),
              onPressed: () => setState(() {
                _rows.remove(r);
                WidgetsBinding.instance.addPostFrameCallback(
                  (_) => r.dispose(),
                );
              }),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FieldRow(
                  children: [
                    AppTextField(
                      controller: r.city,
                      label: 'Commune',
                      validator: _required,
                    ),
                    AppTextField(
                      controller: r.zones,
                      label: 'Zones',
                      hint: 'UA, UB',
                      validator: _required,
                    ),
                  ],
                ),
                FieldRow(
                  children: [
                    AppDropdown<ExtraUnitRule>(
                      label: 'Logement supplémentaire',
                      value: r.extraUnit,
                      items: {for (final x in ExtraUnitRule.values) x: x.label},
                      onChanged: (v) => r.extraUnit = v ?? r.extraUnit,
                    ),
                    AppDropdown<bool>(
                      label: 'Statut',
                      value: r.confirmed,
                      items: const {
                        false: 'À confirmer',
                        true: 'Confirmé par écrit',
                      },
                      onChanged: (v) => r.confirmed = v ?? false,
                    ),
                  ],
                ),
                AppTextField(
                  controller: r.parking,
                  label: 'Stationnement',
                  maxLines: 2,
                ),
                AppTextField(
                  controller: r.note,
                  label: 'Précision',
                  maxLines: 2,
                ),
                FieldRow(
                  children: [
                    AppTextField(controller: r.source, label: 'Source'),
                    DateField(
                      label: 'Lue le',
                      value: r.readAt,
                      clearable: true,
                      onChanged: (d) => setState(() => r.readAt = d),
                    ),
                  ],
                ),
              ],
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(
              () => _rows.add(
                _Row(CommuneRule(city: '', readAt: DateTime.now())),
              ),
            ),
            icon: const Icon(AppIcons.add),
            label: const Text('Ajouter une règle'),
          ),
        ),
      ],
    ),
  );
}
