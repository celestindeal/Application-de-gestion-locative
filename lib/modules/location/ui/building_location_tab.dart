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

    String names(Lease l) => l.tenantIds
        .map((id) => tenants.where((t) => t.id == id).firstOrNull?.displayName)
        .whereType<String>()
        .join(', ');

    return PageContent(
      spacing: context.sectionGap,
      children: [
        AppSection(
          title: 'Baux en cours (${active.length})',
          child: active.isEmpty
              ? const AppHint('Aucun bail en cours dans cet immeuble.')
              : Column(
                  children: [
                    for (final (i, l) in active.indexed)
                      AppListRow(
                        first: i == 0,
                        title:
                            lots
                                .where((p) => p.id == l.propertyId)
                                .firstOrNull
                                ?.name ??
                            '?',
                        subtitle:
                            '${names(l).isEmpty ? 'Sans locataire' : names(l)}'
                            ' · depuis le ${Dates.day(l.startDate)}',
                        trailing: AmountStack(
                          Money.format(l.totalCents),
                          detail: 'par mois',
                        ),
                        onTap: () =>
                            context.go('/lots/${l.propertyId}/bail/${l.id}'),
                      ),
                  ],
                ),
        ),
        AppSection(
          title: 'Quittances',
          child: payments.isEmpty
              ? const AppHint('Aucune quittance pour le moment.')
              : Column(
                  children: [
                    for (final (i, p) in payments.take(24).indexed)
                      PaymentTile(
                        payment: p,
                        first: i == 0,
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
