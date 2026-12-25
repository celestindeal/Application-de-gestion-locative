import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../listing_providers.dart';
import '../listing_service.dart';
import '../logic/listing_catalog.dart';
import '../logic/listing_import.dart';
import '../logic/study.dart';
import '../models/listing.dart';
import '../models/study_settings.dart';

/// Éléments relevés dans l'annonce, avec leurs mots : à confirmer ou retirer
/// en un clic.
class ListingFindings extends ConsumerWidget {
  const ListingFindings(this.listing, {super.key});
  final Listing listing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = listing;
    final settings = ref.watch(studySettingsProvider).value ?? StudySettings();
    final store = ref.read(listingStoreProvider);
    String quote(String s) => s.isEmpty ? '' : '« $s »';

    void editSpace([int? index]) async {
      final changed = await showDialog<ListingSpace>(
        context: context,
        builder: (_) => _SpaceDialog(
          space: index == null ? null : l.spaces[index],
          settings: settings,
        ),
      );
      if (changed == null) return;
      await store.change(
        l.id,
        (l) => {
          'spaces': [
            for (final (i, s) in l.spaces.indexed)
              (i == index ? changed : s).toJson(),
            if (index == null) changed.toJson(),
          ],
        },
        origin: ValueOrigin.utilisateur,
      );
    }

    Future<void> remove(String key, int index, String type) => store.change(
      l.id,
      (l) => {
        key: [
          for (final (i, x) in (l.toJson()[key] as List).indexed)
            if (i != index) x,
        ],
        'removedFindings': {
          ...l.removedFindings,
          '${findingKeys[key]!.name}:$type',
        }.toList(),
      },
    );

    Widget clue(String key, int index, ListingClue c) {
      final family = findingKeys[key]!;
      final alert = family == FindingFamily.alerte;
      final red = alert && alertLevel(c) == FindingLevel.rouge;
      return AppListRow(
        leading: !alert || c.confirmed
            ? null
            : Icon(
                red ? AppIcons.blocked : AppIcons.warning,
                color: red ? context.colors.bad : context.colors.warn,
                semanticLabel: 'Alerte',
              ),
        title: findingLabel(family, c.type),
        subtitle: [
          quote(c.excerpt),
          if (c.confirmed) alert ? 'Traitée' : 'Confirmé',
        ].where((s) => s.isNotEmpty).join('\n'),
        trailing: _RowActions(
          confirmed: c.confirmed,
          confirmLabel: alert ? 'Alerte traitée' : 'Confirmer',
          onConfirm: () => store.change(
            l.id,
            (l) => {
              key: [
                for (final (i, x) in (l.toJson()[key] as List).indexed)
                  i == index ? {...(x as Map), 'confirmed': !c.confirmed} : x,
              ],
            },
          ),
          onRemove: () => remove(key, index, c.type),
        ),
      );
    }

    final attic = l.spaces.any(
      (s) => s.type == 'combles' || s.type == 'sous_sol',
    );
    return AppSection(
      title: 'Relevé dans l’annonce',
      action: TextButton(
        onPressed: editSpace,
        child: const Text('Ajouter un espace'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (l.spaces.isEmpty &&
              l.worksClues.isEmpty &&
              l.divisionClues.isEmpty &&
              l.alerts.isEmpty &&
              l.toCheck.isEmpty)
            AppHint(
              l.hasText
                  ? 'Rien de particulier dans le texte.'
                  : 'Collez le texte de l’annonce pour le lire.',
            ),
          if (l.spaces.isNotEmpty) const SectionTitle('Espaces', first: true),
          for (final (i, s) in l.spaces.indexed)
            AppListRow(
              title: spaceText(s),
              subtitle: [
                quote(s.excerpt),
                spaceUse(s, settings),
              ].where((t) => t.isNotEmpty).join('\n'),
              subtitleTone: s.inLiving == null ? AppTone.warn : AppTone.neutral,
              onTap: () => editSpace(i),
              trailing: _RowActions(
                confirmed: s.confirmed,
                confirmLabel: 'Confirmer',
                onConfirm: () => store.change(
                  l.id,
                  (l) => {
                    'spaces': [
                      for (final (k, x) in l.spaces.indexed)
                        {...x.toJson(), if (k == i) 'confirmed': !s.confirmed},
                    ],
                  },
                ),
                onRemove: () => remove('spaces', i, s.type),
              ),
            ),
          if (attic)
            const AppHint(
              'Combles et sous-sol : vérifier hauteur, lumière naturelle, '
              'aération et accès avant de les compter en logement.',
            ),
          for (final (key, title, list) in [
            ('worksClues', 'Travaux cités', l.worksClues),
            ('divisionClues', divisionOutlook(l).label, l.divisionClues),
            ('alerts', 'Alertes', l.alerts),
          ])
            if (list.isNotEmpty) ...[
              SectionTitle(title),
              for (final (i, c) in list.indexed) clue(key, i, c),
            ],
          if (l.toCheck.isNotEmpty) const SectionTitle('À vérifier'),
          for (final t in l.toCheck) AppListRow(title: t),
        ],
      ),
    );
  }
}

/// Ce que l'espace apporte au projet, en clair.
String spaceUse(ListingSpace s, StudySettings settings) {
  if (s.inLiving == true) return 'Déjà dans la surface habitable';
  if (s.inLiving == null) {
    return 'Déjà compté dans la surface habitable ? À préciser';
  }
  if (s.height != null && s.height! < 1.8) {
    return 'Hauteur sous 1,80 m : non transformable';
  }
  final pct = usablePct(s, settings);
  if (pct == 0) return 'Non compté en logement';
  final share = 'utilisable à ${Pct.toInput(pct)} %';
  return s.surface == null
      ? 'Aucun m² compté : surface à demander'
      : '${areaText(usableArea(s, settings))} retenus, $share';
}

class _RowActions extends StatelessWidget {
  const _RowActions({
    required this.confirmed,
    required this.confirmLabel,
    required this.onConfirm,
    required this.onRemove,
  });
  final bool confirmed;
  final String confirmLabel;
  final VoidCallback onConfirm;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: confirmed ? 'Annuler' : confirmLabel,
        onPressed: onConfirm,
        icon: Icon(confirmed ? AppIcons.done : AppIcons.check),
      ),
      IconButton(
        tooltip: 'Retirer',
        onPressed: onRemove,
        icon: const Icon(AppIcons.close),
      ),
    ],
  );
}

class _SpaceDialog extends StatefulWidget {
  const _SpaceDialog({required this.space, required this.settings});
  final ListingSpace? space;
  final StudySettings settings;

  @override
  State<_SpaceDialog> createState() => _SpaceDialogState();
}

class _SpaceDialogState extends State<_SpaceDialog> {
  late String _type = widget.space?.type ?? 'dependance';
  late String _source = switch (widget.space?.surfaceSource) {
    null || 'inconnue' => 'estimee',
    final s => s,
  };
  late String _inLiving = switch (widget.space) {
    final s? when s.inLiving == null => '',
    final s? when s.inLiving! => 'oui',
    _ => 'non',
  };
  late final _surface = _decimal(widget.space?.surface);
  late final _height = _decimal(widget.space?.height);
  late final _pct = _decimal(widget.space?.usablePct);

  static TextEditingController _decimal(double? v) =>
      TextEditingController(text: v == null ? '' : Pct.toInput(v));

  @override
  void dispose() {
    for (final c in [_surface, _height, _pct]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    double? positive(TextEditingController c) => switch (Pct.parse(c.text)) {
      final v? when v > 0 => v,
      _ => null,
    };
    final surface = positive(_surface);
    Navigator.pop(
      context,
      ListingSpace(
        type: _type,
        surface: surface,
        surfaceSource: surface == null ? 'inconnue' : _source,
        height: positive(_height),
        excerpt: widget.space?.excerpt ?? '',
        usablePct: Pct.parse(_pct.text)?.clamp(0, 100).toDouble(),
        inLiving: switch (_inLiving) {
          'oui' => true,
          'non' => false,
          _ => null,
        },
        confirmed: true,
      ),
    );
  }

  Widget _field(
    TextEditingController c,
    String label,
    String unit, {
    String? hint,
    String? helper,
  }) => AppTextField(
    controller: c,
    label: label,
    suffixText: unit,
    hint: hint,
    helper: helper,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
  );

  @override
  Widget build(BuildContext context) {
    final byDefault = usablePct(ListingSpace(type: _type), widget.settings);
    return AlertDialog(
      title: Text(widget.space == null ? 'Ajouter un espace' : 'Espace'),
      content: SizedBox(
        width: AppSize.reading,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppDropdown<String>(
                label: 'Type',
                value: _type,
                items: {
                  for (final t in findingCatalog)
                    if (t.family == FindingFamily.espace) t.code: t.label,
                  if (findingType(FindingFamily.espace, _type)?.code != _type)
                    _type: findingLabel(FindingFamily.espace, _type),
                },
                onChanged: (v) => setState(() => _type = v ?? _type),
              ),
              FieldRow(
                children: [
                  _field(_surface, 'Surface', 'm²', hint: 'Inconnue'),
                  AppDropdown<String>(
                    label: 'D’où vient-elle ?',
                    value: _source,
                    items: const {
                      'annonce': 'De l’annonce',
                      'estimee': 'Estimée',
                      'mesuree': 'Mesurée',
                    },
                    onChanged: (v) => _source = v ?? _source,
                  ),
                ],
              ),
              FieldRow(
                children: [
                  _field(
                    _height,
                    'Hauteur',
                    'm',
                    hint: 'Inconnue',
                    helper: 'Sous 1,80 m, rien n’est compté.',
                  ),
                  _field(
                    _pct,
                    'Part utilisable',
                    '%',
                    hint: Pct.toInput(byDefault),
                  ),
                ],
              ),
              AppDropdown<String>(
                label: 'Déjà compté dans la surface habitable',
                value: _inLiving,
                items: const {'': 'À préciser', 'non': 'Non', 'oui': 'Oui'},
                onChanged: (v) => _inLiving = v ?? _inLiving,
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
        FilledButton(onPressed: _save, child: const Text('Enregistrer')),
      ],
    );
  }
}
