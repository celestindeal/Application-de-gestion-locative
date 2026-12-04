import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../location_providers.dart';
import '../models/lease.dart';
import '../models/rent_payment.dart';
import '../models/tenant.dart';
import '../receipts/payment_tile.dart';

/// Onglet « Location » de la fiche immeuble : baux en cours et quittances
/// de tous ses lots.
class BuildingLocationTab extends ConsumerWidget {
  const BuildingLocationTab({super.key, required this.building});
  final Building building;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lots = ref.watch(lotsOfBuildingProvider(building.id));
    final lotIds = lots.map((l) => l.id).toSet();
    final leases = (ref.watch(leasesProvider).value ?? const <Lease>[])
        .where((l) => lotIds.contains(l.propertyId))
        .toList();
    final tenants = ref.watch(tenantsProvider).value ?? const <Tenant>[];
    final payments =
        (ref.watch(paymentsProvider).value ?? const <RentPayment>[])
            .where((p) => lotIds.contains(p.propertyId))
            .toList();
    final active = leases.where((l) => l.isActive).toList();
    final theme = Theme.of(context);

    String names(Lease l) => l.tenantIds
        .map((id) => tenants.where((t) => t.id == id).firstOrNull?.displayName)
        .whereType<String>()
        .join(', ');

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
      children: [
        SectionCard(
          title: 'Baux en cours (${active.length})',
          padding: const EdgeInsets.only(bottom: 8),
          child: active.isEmpty
              ? const Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text('Aucun bail en cours dans cet immeuble.'),
                )
              : Column(
                  children: [
                    for (final l in active)
                      ListTile(
                        leading: const Icon(Icons.key_outlined),
                        title: Text(
                          lots
                                  .where((p) => p.id == l.propertyId)
                                  .firstOrNull
                                  ?.name ??
                              '?',
                        ),
                        subtitle: Text(
                          '${names(l).isEmpty ? 'Sans locataire' : names(l)}'
                          ' · depuis le ${Dates.day(l.startDate)}',
                        ),
                        trailing: Text(
                          '${Money.format(l.totalCents)}/mois',
                          style: theme.textTheme.labelLarge,
                        ),
                        onTap: () =>
                            context.go('/lots/${l.propertyId}/bail/${l.id}'),
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 12),
        SectionCard(
          title: 'Quittances',
          padding: const EdgeInsets.only(bottom: 8),
          child: payments.isEmpty
              ? const Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text('Aucune quittance pour le moment.'),
                )
              : Column(
                  children: [
                    for (final p in payments.take(24))
                      PaymentTile(
                        payment: p,
                        subtitlePrefix: lots
                            .where((x) => x.id == p.propertyId)
                            .firstOrNull
                            ?.name,
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}
