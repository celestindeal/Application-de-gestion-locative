import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ui/ui.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../../patrimoine/ui/building_style.dart';
import '../../travaux/ui/estimate_tab.dart';
import '../../travaux/works_catalog.dart';
import '../logic/visit_catalog.dart';
import '../models/visit_sheet.dart';
import '../prospection_providers.dart';

/// « 12 points vus sur 27 · 3 à reprendre · 2 documents attendus ».
String visitSheetSummary(VisitSheet? s) {
  if (s == null || s.isEmpty) {
    return 'Points à vérifier et documents à demander';
  }
  final bad = s.count(CheckState.aReprendre);
  final awaited = s.awaitedCount;
  return [
    '${s.checkedCount} points vus sur $visitPointCount',
    if (bad > 0) '$bad à reprendre',
    if (awaited > 0)
      '$awaited document${awaited > 1 ? 's' : ''} attendu${awaited > 1 ? 's' : ''}',
  ].join(' · ');
}

AppTone checkTone(CheckState s) => switch (s) {
  CheckState.bon => AppTone.ok,
  CheckState.moyen => AppTone.warn,
  CheckState.aReprendre => AppTone.bad,
};

/// Grille de visite d'un projet, à remplir sur place : chaque choix est
/// enregistré tout de suite.
class VisitPage extends ConsumerStatefulWidget {
  const VisitPage({super.key, required this.buildingId});
  final String buildingId;

  @override
  ConsumerState<VisitPage> createState() => _VisitPageState();
}

class _VisitPageState extends ConsumerState<VisitPage> {
  VisitSheet? _sheet;

  /// Enregistrements l'un après l'autre : deux appuis rapprochés restent dans
  /// l'ordre.
  Future<void> _last = Future.value();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await ref
        .read(visitSheetRepositoryProvider)
        .getById(widget.buildingId);
    if (mounted) {
      setState(() => _sheet = s ?? VisitSheet(id: widget.buildingId));
    }
  }

  void _save(VisitSheet s) {
    setState(() => _sheet = s);
    final repo = ref.read(visitSheetRepositoryProvider);
    _last = _last.then((_) => repo.save(s)).catchError((Object e) {
      if (mounted) {
        showMessage(context, 'Enregistrement impossible : $e', error: true);
      }
    });
  }

  Future<void> _editNote(VisitPoint p, VisitAnswer a) async {
    final note = TextEditingController(text: a.note);
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(p.label),
        scrollable: true,
        content: SizedBox(
          width: AppSize.reading,
          child: AppTextField(
            controller: note,
            label: 'Remarque',
            hint: p.hint,
            maxLines: 6,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    );
    final text = note.text.trim();
    note.dispose();
    if (ok != true || !mounted) return;
    _save(
      _sheet!.withAnswer(
        p.key,
        VisitAnswer(state: _sheet!.answers[p.key]?.state, note: text),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final b = ref.watch(buildingProvider(widget.buildingId));
    final s = _sheet;
    return PageScaffold(
      title: 'Grille de visite',
      breadcrumbs: [
        const ('Prospection', '/prospection'),
        if (b != null) (b.name, buildingPath(b, tab: 'projet')),
      ],
      body: s == null || b == null
          ? s != null && ref.watch(buildingsProvider).hasValue
                ? const EmptyState(
                    icon: AppIcons.notFound,
                    title: 'Projet introuvable',
                  )
                : const AppLoading()
          : PageContent(
              top: 0,
              spacing: context.sectionGap,
              maxWidth: AppTokens.formWidth,
              children: [
                AppHint(
                  '${visitSheetSummary(s)}. Chaque choix est enregistré tout '
                  'de suite ; touchez de nouveau un choix pour l’effacer.',
                ),
                for (final (title, points) in visitSections)
                  AppSection(
                    title: title,
                    child: Column(
                      children: [
                        for (final (i, p) in points.indexed)
                          _PointRow(
                            point: p,
                            first: i == 0,
                            answer: s.answers[p.key] ?? const VisitAnswer(),
                            onState: (state) => _save(
                              s.withAnswer(
                                p.key,
                                VisitAnswer(
                                  state: state,
                                  note: s.answers[p.key]?.note ?? '',
                                ),
                              ),
                            ),
                            onNote: () => _editNote(
                              p,
                              s.answers[p.key] ?? const VisitAnswer(),
                            ),
                            onEstimate: p.trade == null
                                ? null
                                : () => _estimate(b, p),
                          ),
                      ],
                    ),
                  ),
                AppSection(
                  title: 'Documents à demander',
                  child: Column(
                    children: [
                      for (final (i, (key, label)) in visitDocuments.indexed)
                        _Choice<DocumentState>(
                          first: i == 0,
                          title: label,
                          value: s.documents[key],
                          items: {
                            for (final d in DocumentState.values) d: d.label,
                          },
                          onChanged: (d) => _save(s.withDocument(key, d)),
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Future<void> _estimate(Building b, VisitPoint p) async {
    final saved = await estimateFromVisit(
      context,
      ref,
      b,
      suggestion: findWorkItem(p.trade!, p.work!),
      notes: _sheet!.answers[p.key]?.note ?? '',
    );
    if (saved && mounted) {
      showMessage(context, 'Ajouté au chiffrage des travaux');
    }
  }
}

class _PointRow extends StatelessWidget {
  const _PointRow({
    required this.point,
    required this.first,
    required this.answer,
    required this.onState,
    required this.onNote,
    required this.onEstimate,
  });
  final VisitPoint point;
  final bool first;
  final VisitAnswer answer;
  final ValueChanged<CheckState?> onState;
  final VoidCallback onNote;
  final VoidCallback? onEstimate;

  @override
  Widget build(BuildContext context) => _Choice<CheckState>(
    first: first,
    title: point.label,
    subtitle: point.hint,
    note: answer.note,
    value: answer.state,
    items: {for (final s in CheckState.values) s: s.label},
    toneOf: checkTone,
    onChanged: onState,
    actions: [
      if (onEstimate != null &&
          (answer.state == CheckState.moyen ||
              answer.state == CheckState.aReprendre))
        TextButton(onPressed: onEstimate, child: const Text('Chiffrer')),
      IconButton(
        tooltip: 'Remarque : ${point.label}',
        onPressed: onNote,
        icon: const Icon(AppIcons.edit),
      ),
    ],
  );
}

/// Un libellé et quelques réponses, toutes visibles ; aucune au départ.
class _Choice<T extends Enum> extends StatelessWidget {
  const _Choice({
    required this.first,
    required this.title,
    required this.value,
    required this.items,
    required this.onChanged,
    this.subtitle,
    this.note = '',
    this.toneOf,
    this.actions = const [],
  });
  final bool first;
  final String title;
  final String? subtitle;
  final String note;
  final T? value;
  final Map<T, String> items;
  final AppTone Function(T)? toneOf;
  final ValueChanged<T?> onChanged;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final label = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: context.text.titleSmall),
        if (note.isNotEmpty)
          Text(note, style: context.text.bodyMedium)
        else if (subtitle != null)
          Text(subtitle!, style: context.text.bodySmall),
      ],
    );
    final controls = Wrap(
      spacing: AppSpace.s,
      runSpacing: AppSpace.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final e in items.entries)
          ChoiceChip(
            label: value == e.key && toneOf != null
                ? StatusText(e.value, tone: toneOf!(e.key))
                : Text(e.value),
            selected: value == e.key,
            onSelected: (on) => onChanged(on ? e.key : null),
          ),
        ...actions,
      ],
    );
    return AppRow(
      topLine: first,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.s,
        vertical: AppSpace.m,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          label,
          const SizedBox(height: AppSpace.s),
          controls,
        ],
      ),
    );
  }
}
