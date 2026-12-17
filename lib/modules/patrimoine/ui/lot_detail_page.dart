import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../charges/ui/annual_analysis_card.dart';
import '../../charges/ui/charges_page.dart';
import '../../location/lease_document/lease_document.dart';
import '../../location/models/lease.dart';
import '../models/property.dart';
import '../../location/models/rent_payment.dart';
import '../../location/models/tenant.dart';
import '../../location/receipts/payment_tile.dart';
import '../cost_basis_providers.dart';
import '../patrimoine_providers.dart';
import 'cost_breakdown_card.dart';
import '../../location/location_providers.dart';

/// Fiche d'un lot : caractéristiques, baux, quittances.
class LotDetailPage extends ConsumerWidget {
  const LotDetailPage({super.key, required this.propertyId});
  final String propertyId;

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    Property p,
    List<Lease> leases,
    List<RentPayment> payments,
  ) async {
    if (leases.isNotEmpty || payments.isNotEmpty) {
      showMessage(
        context,
        'Ce lot a des baux ou des quittances : supprimez-les d\'abord '
        'pour conserver un historique cohérent.',
        error: true,
      );
      return;
    }
    final ok = await confirmDialog(
      context,
      title: 'Supprimer « ${p.name} » ?',
      message: 'Cette action est définitive.',
      confirmLabel: 'Supprimer',
      destructive: true,
    );
    if (!ok) return;
    await ref.read(propertyRepositoryProvider).delete(p.id);
    if (context.mounted) {
      context.go(
        p.buildingId == null
            ? '/patrimoine'
            : '/patrimoine/${p.buildingId}?onglet=lots',
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final properties = ref.watch(propertiesProvider);
    final allLeases = ref.watch(leasesProvider).value ?? const <Lease>[];
    final tenants = ref.watch(tenantsProvider).value ?? const <Tenant>[];
    final allPayments =
        ref.watch(paymentsProvider).value ?? const <RentPayment>[];

    return AsyncView(
      value: properties,
      builder: (list) {
        final p = list.where((e) => e.id == propertyId).firstOrNull;
        if (p == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const EmptyState(
              icon: Icons.search_off,
              title: 'Lot introuvable',
            ),
          );
        }
        final leases = allLeases.where((l) => l.propertyId == p.id).toList();
        final payments = allPayments
            .where((x) => x.propertyId == p.id)
            .toList();
        String names(Lease l) => l.tenantIds
            .map(
              (id) =>
                  tenants.where((t) => t.id == id).firstOrNull?.displayName ??
                  '?',
            )
            .join(', ');

        final building = p.buildingId == null
            ? null
            : ref.watch(buildingProvider(p.buildingId!));
        return PageScaffold(
          title: p.name,
          maxWidth: AppTokens.formWidth,
          breadcrumbs: [
            ('Patrimoine', '/patrimoine'),
            if (building != null)
              (building.name, '/patrimoine/${building.id}?onglet=lots'),
          ],
          actions: [
            IconButton(
              tooltip: 'Modifier',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => context.go('/lots/${p.id}/modifier'),
            ),
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'delete') {
                  _delete(context, ref, p, leases, payments);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'delete', child: Text('Supprimer')),
              ],
            ),
          ],
          body: ListView(
            padding: const EdgeInsets.only(bottom: 48),
            children: [
              const SectionTitle('Informations'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    children: [
                      InfoRow('Type', p.type.label),
                      InfoRow('Adresse', p.fullAddress),
                      InfoRow(
                        'Surface',
                        p.surface == null
                            ? ''
                            : '${p.surface.toString().replaceAll('.', ',')} m²',
                      ),
                      InfoRow('Pièces', p.rooms?.toString() ?? ''),
                      InfoRow('Étage', p.floor),
                      InfoRow('Meublé', p.furnished ? 'Oui' : 'Non'),
                      InfoRow(
                        "Date d'achat",
                        p.purchaseDate == null
                            ? ''
                            : Dates.day(p.purchaseDate!),
                      ),
                      InfoRow(
                        "Prix d'achat",
                        p.purchasePriceCents == null
                            ? ''
                            : Money.format(p.purchasePriceCents!),
                      ),
                      InfoRow('Notes', p.notes),
                    ],
                  ),
                ),
              ),
              _LotRentability(lot: p, leases: leases),
              SectionTitle(
                'Baux',
                trailing: TextButton.icon(
                  onPressed: () => context.go('/lots/${p.id}/bail/nouveau'),
                  icon: const Icon(Icons.add),
                  label: const Text('Nouveau bail'),
                ),
              ),
              if (leases.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    'Aucun bail. Créez-en un pour suivre les loyers et '
                    'envoyer les quittances.',
                  ),
                ),
              for (final l in leases)
                Card(
                  child: ListTile(
                    leading: Icon(
                      l.isActive
                          ? Icons.key
                          : l.isUpcoming
                          ? Icons.schedule
                          : Icons.history,
                      color: l.isActive
                          ? Theme.of(context).colorScheme.primary
                          : null,
                    ),
                    title: Text(
                      '${names(l).isEmpty ? 'Sans locataire' : names(l)}'
                      '${l.isEnded
                          ? ' · terminé'
                          : l.isUpcoming
                          ? ' · à venir'
                          : ''}',
                    ),
                    subtitle: Text(
                      '${Money.format(l.rentCents)} + ${Money.format(l.chargesCents)} de charges\n'
                      'Depuis le ${Dates.day(l.startDate)}'
                      '${l.endDate != null ? ' jusqu\'au ${Dates.day(l.endDate!)}' : ''}',
                    ),
                    isThreeLine: true,
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.go('/lots/${p.id}/bail/${l.id}'),
                  ),
                ),
              for (final l in leases.where((l) => l.isActive))
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: LeaseDocButtons(lease: l),
                ),
              if (payments.isNotEmpty) ...[
                const SectionTitle('Quittances'),
                for (final pay in payments) PaymentTile(payment: pay),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// Rendement réel du lot : loyer du bail en cours sur son coût de revient
/// (achat, frais et travaux, communs répartis entre les lots).
class _LotRentability extends ConsumerWidget {
  const _LotRentability({required this.lot, required this.leases});
  final Property lot;
  final List<Lease> leases;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lc = ref.watch(lotCostProvider(lot.id));
    if (lc == null) return const SizedBox.shrink();
    final rent = leases
        .where((l) => l.isActive)
        .fold<int>(0, (s, l) => s + l.rentCents);
    final y = lc.cost.grossYield(rent);
    final pct = (lc.share * 100).toStringAsFixed(
      lc.share * 100 % 1 == 0 ? 0 : 1,
    );
    final note = lot.buildingId == null
        ? null
        : lc.ownPurchase
        ? "Prix d'achat propre au lot ; frais et travaux communs de "
              "l'immeuble répartis : $pct % pour ce lot"
              "${lc.bySurface ? ' (au prorata des surfaces).' : ' (parts égales).'}"
        : "Quote-part de l'immeuble (achat, frais, travaux communs) : "
              "$pct % ${lc.bySurface ? 'au prorata des surfaces' : 'à parts égales (surfaces des lots incomplètes)'}, "
              'plus les travaux propres au lot.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Rentabilité'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: StatGrid(
            children: [
              StatCard(
                label: 'Loyer hors charges',
                value: rent == 0 ? '—' : '${Money.format(rent)}/mois',
                icon: Icons.payments_outlined,
                color: AppTokens.location,
                caption: rent == 0
                    ? 'Pas de bail en cours'
                    : '${moneyShort(rent * 12)} par an',
              ),
              StatCard(
                label: 'Rendement brut réel',
                value: Pct.ratio(y),
                icon: Icons.percent,
                color: AppTokens.acquisition,
                caption: lc.cost.totalCents == 0
                    ? 'Coût inconnu'
                    : 'Sur ${moneyShort(lc.cost.totalCents)}, travaux compris',
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        CostBreakdownCard(cost: lc.cost, note: note),
        AnnualAnalysisCard.lot(
          lotId: lot.id,
          addChargeUrl: lot.buildingId == null
              ? null
              : chargeFormUrl(
                  buildingId: lot.buildingId,
                  propertyId: lot.id,
                  returnTo: '/lots/${lot.id}',
                ),
        ),
      ],
    );
  }
}
