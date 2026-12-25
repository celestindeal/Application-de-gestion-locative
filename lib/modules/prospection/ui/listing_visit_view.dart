import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/ui/ui.dart';
import '../listing_providers.dart';
import '../logic/visit_prep.dart';
import '../models/listing.dart';

/// Questions à l'agent, grille de visite et dossier à créer.
class ListingVisitView extends ConsumerWidget {
  const ListingVisitView(this.listing, {super.key});
  final Listing listing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = ref.watch(analysesProvider)[listing.id];
    if (a == null) return const SizedBox.shrink();
    final questions = agentQuestions(a);
    final folder = driveFolder(listing, DateTime.now());
    final piste = ref.watch(opportunityOfListingProvider(listing.id));

    Future<void> copy(String text, String message) async {
      await Clipboard.setData(ClipboardData(text: text));
      if (context.mounted) showMessage(context, message);
    }

    return AppSection(
      title: 'Préparer la visite',
      action: TextButton.icon(
        onPressed: () =>
            copy(questions.map((q) => '- $q').join('\n'), 'Questions copiées'),
        icon: const Icon(AppIcons.copy),
        label: const Text('Copier'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle('Questions à l’agent'),
          for (final (i, q) in questions.indexed)
            AppListRow(first: i == 0, title: q),
          const SectionTitle('Sur place'),
          if (piste == null)
            const AppHint(
              '« À visiter » crée la piste, avec la grille à cocher sur place '
              'et ces questions dans son carnet.',
            )
          else
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => context.go(
                  '/prospection/projets/${piste.buildingId}/visite',
                ),
                icon: const Icon(AppIcons.visit),
                label: const Text('Ouvrir la grille de visite'),
              ),
            ),
          AppListRow(
            icon: AppIcons.copy,
            title: 'Dossier Drive proposé',
            subtitle: folder,
            onTap: () => copy(folder, 'Nom du dossier copié'),
          ),
        ],
      ),
    );
  }
}
