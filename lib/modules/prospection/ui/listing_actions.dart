import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/ui/ui.dart';
import '../listing_providers.dart';
import '../listing_service.dart';
import '../logic/listing_import.dart';
import '../logic/listing_text.dart';
import '../logic/visit_prep.dart';
import '../models/listing.dart';
import '../models/project_note.dart';

String listingPath(String id) => '/prospection/annonces/$id';

IconData listingIcon(ListingType t) => switch (t) {
  ListingType.maison || ListingType.grange => AppIcons.house,
  ListingType.immeuble => AppIcons.building,
  ListingType.appartement => AppIcons.lot,
  ListingType.local => AppIcons.shop,
  ListingType.terrain => AppIcons.map,
  ListingType.inconnu => AppIcons.quote,
};

AppTone stageTone(ListingStage s) => switch (s) {
  ListingStage.aVisiter => AppTone.ok,
  ListingStage.aCreuser => AppTone.warn,
  _ => AppTone.neutral,
};

/// Copie la consigne et le modèle à coller dans Claude.
Future<void> copyClaudeRequest(
  BuildContext context, {
  String url = '',
  String text = '',
}) async {
  await Clipboard.setData(
    ClipboardData(
      text: claudeRequest(url: url, text: withoutContacts(text)),
    ),
  );
  if (!context.mounted) return;
  showMessage(
    context,
    'Demande copiée : collez-la dans Claude, puis importez sa réponse.',
  );
}

/// Demande le JSON `annonce-v1`, montre ce qu'il change, et renvoie la fiche
/// complétée (non enregistrée). Null si annulé.
Future<Listing?> importListingJson(
  BuildContext context,
  Listing current,
) async {
  final draft = await showDialog<ListingDraft>(
    context: context,
    builder: (_) => const _PasteJsonDialog(),
  );
  if (draft == null || !context.mounted) return null;
  final changes = draft.changesFor(current);
  final accepted = await showDialog<Set<String>>(
    context: context,
    builder: (_) => _ChangesDialog(changes: changes, warnings: draft.warnings),
  );
  if (accepted == null) return null;
  return applyDraft(current, draft, accepted);
}

class _PasteJsonDialog extends StatefulWidget {
  const _PasteJsonDialog();

  @override
  State<_PasteJsonDialog> createState() => _PasteJsonDialogState();
}

class _PasteJsonDialogState extends State<_PasteJsonDialog> {
  final _text = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _read() {
    try {
      Navigator.pop(context, parseListingJson(_text.text));
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Importer la réponse de Claude'),
    content: SizedBox(
      width: AppSize.reading,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppTextField(
            controller: _text,
            label: 'Réponse au format annonce-v1',
            hint: 'Collez ici le JSON',
            maxLines: 8,
          ),
          if (_error != null) AppIssue(_error!, blocking: true),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(onPressed: _read, child: const Text('Lire')),
    ],
  );
}

class _ChangesDialog extends StatefulWidget {
  const _ChangesDialog({required this.changes, required this.warnings});
  final List<ListingChange> changes;
  final List<String> warnings;

  @override
  State<_ChangesDialog> createState() => _ChangesDialogState();
}

class _ChangesDialogState extends State<_ChangesDialog> {
  late final _accepted = {
    for (final c in widget.changes)
      if (c.acceptedByDefault) c.key,
  };

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.changes.isEmpty ? 'Rien de nouveau' : 'Ce que l’import apporte',
    ),
    content: SizedBox(
      width: AppSize.reading,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.changes.isEmpty)
              const Text('La fiche contient déjà ces informations.'),
            for (final c in widget.changes)
              AppCheck(
                title: '${c.label} : ${c.after}',
                subtitle: c.before == null
                    ? null
                    : 'Remplace ${c.before}${c.typedByUser ? ', saisi à la main' : ''}',
                value: _accepted.contains(c.key),
                onChanged: (v) => setState(
                  () => v ? _accepted.add(c.key) : _accepted.remove(c.key),
                ),
              ),
            for (final w in widget.warnings) AppIssue(w),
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
        onPressed: () => Navigator.pop(context, _accepted),
        child: Text(widget.changes.isEmpty ? 'Fermer' : 'Reprendre'),
      ),
    ],
  );
}

/// Écarte une annonce, avec sa raison en un clic. Elle reste consultable.
Future<void> dismissListing(
  BuildContext context,
  WidgetRef ref,
  Listing l,
) async {
  final reason = await showDialog<DismissalReason>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('Pourquoi écarter cette annonce ?'),
      content: SizedBox(
        width: AppSize.reading,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, r) in DismissalReason.values.indexed)
                AppListRow(
                  first: i == 0,
                  title: r.label,
                  onTap: () => Navigator.pop(dialog, r),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Annuler'),
        ),
      ],
    ),
  );
  if (reason == null) return;
  await ref
      .read(listingStoreProvider)
      .setStage(l, ListingStage.ecartee, reason: reason);
  if (context.mounted) showMessage(context, 'Annonce écartée');
}

/// Fait de l'annonce une piste et ouvre son projet.
Future<void> promoteListing(
  BuildContext context,
  WidgetRef ref,
  Listing l,
) async {
  final now = DateTime.now();
  final a = ref.read(analysesProvider)[l.id];
  final o = await ref
      .read(listingStoreProvider)
      .promote(
        l,
        notes: a == null
            ? null
            : (buildingId) => [
                ProjectNote(
                  id: const Uuid().v4(),
                  buildingId: buildingId,
                  text: studySummary(a, now),
                  date: now,
                ),
                ProjectNote(
                  id: const Uuid().v4(),
                  buildingId: buildingId,
                  kind: NoteKind.aFaire,
                  text: [
                    'Questions à l’agent',
                    for (final q in agentQuestions(a)) '- $q',
                  ].join('\n'),
                  date: now,
                ),
              ],
      );
  if (!context.mounted) return;
  showMessage(context, 'Piste créée à partir de l’annonce');
  context.go('/prospection/projets/${o.buildingId}');
}
