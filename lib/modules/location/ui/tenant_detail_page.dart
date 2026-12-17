import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/models/property.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../lease_document/lease_document.dart';
import '../location_providers.dart';
import '../models/lease.dart';
import '../models/rent_payment.dart';
import '../receipts/payment_tile.dart';

/// Fiche d'un locataire : coordonnées, logement(s) et baux (avec le
/// contrat à télécharger), quittances.
class TenantDetailPage extends ConsumerWidget {
  const TenantDetailPage({super.key, required this.tenantId});
  final String tenantId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tenants = ref.watch(tenantsProvider);
    final allLeases = ref.watch(leasesProvider).value ?? const <Lease>[];
    final allPayments =
        ref.watch(paymentsProvider).value ?? const <RentPayment>[];
    final lots = ref.watch(propertiesProvider).value ?? const <Property>[];
    final buildings = ref.watch(buildingsProvider).value ?? const <Building>[];

    return AsyncView(
      value: tenants,
      builder: (list) {
        final t = list.where((x) => x.id == tenantId).firstOrNull;
        if (t == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const EmptyState(
              icon: Icons.search_off,
              title: 'Locataire introuvable',
            ),
          );
        }
        final leases =
            allLeases.where((l) => l.tenantIds.contains(t.id)).toList()
              ..sort((a, b) {
                if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
                return b.startDate.compareTo(a.startDate);
              });
        final leaseIds = leases.map((l) => l.id).toSet();
        final payments = allPayments
            .where((p) => leaseIds.contains(p.leaseId))
            .toList();

        return PageScaffold(
          title: t.formalName,
          maxWidth: AppTokens.formWidth,
          breadcrumbs: const [('Locataires', '/location?onglet=locataires')],
          actions: [
            IconButton(
              tooltip: 'Modifier',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () =>
                  context.go('/location/locataires/${t.id}/modifier'),
            ),
          ],
          body: ListView(
            padding: const EdgeInsets.only(bottom: 48),
            children: [
              const SectionTitle('Coordonnées'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    children: [
                      InfoRow(
                        'E-mail',
                        t.email.isEmpty ? '⚠ Non renseigné' : t.email,
                      ),
                      InfoRow('Téléphone', t.phone),
                      InfoRow(
                        'Naissance',
                        [
                          if (t.birthDate != null)
                            'le ${Dates.day(t.birthDate!)}',
                          if (t.birthPlace.isNotEmpty) 'à ${t.birthPlace}',
                        ].join(' '),
                      ),
                      InfoRow('Notes', t.notes),
                    ],
                  ),
                ),
              ),
              const SectionTitle('Logement et baux'),
              if (leases.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    "Aucun bail. Créez-le depuis la fiche du lot "
                    '(Patrimoine › lot › Nouveau bail).',
                  ),
                ),
              for (final l in leases)
                _LeaseCard(
                  lease: l,
                  lot: lots.where((p) => p.id == l.propertyId).firstOrNull,
                  buildings: buildings,
                ),
              SectionTitle('Quittances et reçus (${payments.length})'),
              if (payments.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Text('Aucun paiement enregistré.'),
                ),
              for (final pay in payments) PaymentTile(payment: pay),
            ],
          ),
        );
      },
    );
  }
}

class _LeaseCard extends StatelessWidget {
  const _LeaseCard({
    required this.lease,
    required this.lot,
    required this.buildings,
  });
  final Lease lease;
  final Property? lot;
  final List<Building> buildings;

  @override
  Widget build(BuildContext context) {
    final l = lease;
    final theme = Theme.of(context);
    final building = lot?.buildingId == null
        ? null
        : buildings.where((b) => b.id == lot!.buildingId).firstOrNull;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  l.isActive ? Icons.key : Icons.history,
                  color: l.isActive ? theme.colorScheme.primary : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        [
                          lot?.name ?? 'Lot introuvable',
                          ?building?.name,
                        ].join(' · '),
                        style: theme.textTheme.titleMedium,
                      ),
                      if (lot != null && lot!.fullAddress.isNotEmpty)
                        Text(
                          lot!.fullAddress,
                          style: theme.textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
                StatusChip(
                  l.isActive
                      ? 'En cours'
                      : l.isUpcoming
                      ? 'À venir'
                      : 'Terminé',
                  color: l.isActive ? AppTokens.location : null,
                ),
              ],
            ),
            const SizedBox(height: 8),
            InfoRow(
              'Période',
              'du ${Dates.day(l.startDate)}'
                  '${l.endDate == null ? '' : ' au ${Dates.day(l.endDate!)}'}',
            ),
            InfoRow(
              'Loyer',
              '${Money.format(l.rentCents)} + '
                  '${Money.format(l.chargesCents)} de charges',
            ),
            InfoRow(
              'Dépôt de garantie',
              l.depositCents == 0 ? '' : Money.format(l.depositCents),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                LeaseDocButtons(lease: l),
                TextButton(
                  onPressed: () =>
                      context.go('/lots/${l.propertyId}/bail/${l.id}'),
                  child: const Text('Modifier le bail'),
                ),
                if (lot != null)
                  TextButton(
                    onPressed: () => context.go('/lots/${lot!.id}'),
                    child: const Text('Voir le lot'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
