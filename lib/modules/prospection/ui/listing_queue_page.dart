import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/platform/file_io.dart';
import '../../../core/ui/ui.dart';
import '../listing_providers.dart';
import '../listing_service.dart';
import '../logic/listing_text.dart';
import '../models/listing.dart';
import 'listing_actions.dart';

const listingQueuePath = '/prospection/annonces/completer';

/// Annonces sans texte, une après l'autre : ouvrir, copier, coller, suivante.
class ListingQueuePage extends ConsumerStatefulWidget {
  const ListingQueuePage({super.key});

  @override
  ConsumerState<ListingQueuePage> createState() => _ListingQueuePageState();
}

class _ListingQueuePageState extends ConsumerState<ListingQueuePage> {
  final _text = TextEditingController();
  final _skipped = <String>{};

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _next(Listing l) => setState(() {
    _skipped.add(l.id);
    _text.clear();
  });

  Future<void> _save(Listing l) async {
    final text = withoutContacts(_text.text.trim());
    if (text.isEmpty) return;
    final store = ref.read(listingStoreProvider);
    _next(l);
    await store.change(l.id, (l) {
      final now = DateTime.now();
      final first =
          l.sources.firstOrNull ?? ListingSource(firstSeen: now, lastSeen: now);
      return {
        'sources': [
          first.copyWith(text: text, lastSeen: now).toJson(),
          for (final s in l.sources.skip(1)) s.toJson(),
        ],
      };
    });
    unawaited(store.refresh(l.id));
  }

  @override
  Widget build(BuildContext context) {
    final queue = [
      for (final l in ref.watch(incompleteListingsProvider))
        if (!_skipped.contains(l.id)) l,
    ];
    final l = queue.firstOrNull;
    return PageScaffold(
      title: 'À compléter',
      subtitle: queue.isEmpty ? null : '${queue.length}',
      breadcrumbs: const [('Prospection', '/prospection')],
      maxWidth: AppTokens.formWidth,
      primary: l == null
          ? null
          : PrimaryAction(
              label: 'Enregistrer et suivante',
              icon: AppIcons.next,
              onPressed: () => _save(l),
            ),
      children: l == null
          ? [
              EmptyState(
                icon: AppIcons.done,
                title: 'Rien à compléter',
                message: _skipped.isEmpty
                    ? 'Toutes les annonces ont leur texte.'
                    : 'Les autres annonces ont été passées.',
                action: OutlinedButton(
                  onPressed: () => context.go('/prospection'),
                  child: const Text('Voir les annonces'),
                ),
              ),
            ]
          : [
              AppListRow(
                first: true,
                icon: listingIcon(l.type),
                title: l.title,
                subtitle: [
                  if (l.priceCents != null) moneyShort(l.priceCents!),
                  if (l.sources.isNotEmpty) l.sources.first.site,
                ].where((s) => s.isNotEmpty).join(' · '),
                onTap: () => context.go(listingPath(l.id)),
              ),
              Wrap(
                spacing: AppSpace.s,
                runSpacing: AppSpace.s,
                children: [
                  if (webLink(l.url) != null)
                    OutlinedButton.icon(
                      onPressed: () => FileIO.openUrl(l.url),
                      icon: const Icon(AppIcons.external),
                      label: const Text('Ouvrir l’annonce'),
                    ),
                  TextButton(
                    onPressed: () => _next(l),
                    child: const Text('Passer'),
                  ),
                  TextButton(
                    onPressed: () => dismissListing(context, ref, l),
                    child: const Text('Écarter…'),
                  ),
                ],
              ),
              AppTextField(
                controller: _text,
                label: 'Texte de l’annonce',
                hint: 'Copiez la description sur le site, collez-la ici',
                maxLines: 12,
                helper: 'Il est lu à l’enregistrement.',
              ),
            ],
    );
  }
}
