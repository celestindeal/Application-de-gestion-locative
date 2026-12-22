import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../patrimoine/models/property.dart';
import '../receipts/payment_tile.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../location_providers.dart';

/// Historique de toutes les quittances, groupées par année.
class ReceiptsView extends ConsumerWidget {
  const ReceiptsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final payments = ref.watch(scopedPaymentsProvider);
    final properties =
        ref.watch(propertiesProvider).value ?? const <Property>[];

    return AsyncView(
      value: payments,
      builder: (list) {
        if (list.isEmpty) {
          return const EmptyState(
            icon: AppIcons.invoice,
            title: 'Aucune quittance',
            message:
                'Les quittances apparaissent ici dès que vous validez '
                'un paiement dans Location › Loyers.',
          );
        }
        final years = list.map((p) => p.year).toSet().toList()
          ..sort((a, b) => b.compareTo(a));
        return PageContent(
          spacing: context.sectionGap,
          children: [
            for (final y in years)
              AppSection(
                title: '$y',
                trailing: Text(
                  'Encaissé : ${Money.format(list.where((p) => p.year == y).fold(0, (s, p) => s + p.paidCents))}',
                  style: context.text.bodySmall,
                ),
                child: Column(
                  children: [
                    for (final (i, p) in list.where((p) => p.year == y).indexed)
                      PaymentTile(
                        payment: p,
                        first: i == 0,
                        subtitlePrefix: properties
                            .where((x) => x.id == p.propertyId)
                            .firstOrNull
                            ?.name,
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}
