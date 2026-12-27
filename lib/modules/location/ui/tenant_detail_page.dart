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
import '../../taches/models/project_note.dart';
import '../../taches/ui/notes_section.dart';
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
          return const PageScaffold(
            title: 'Locataire',
            breadcrumbs: [('Locataires', '/location?onglet=locataires')],
            body: EmptyState(
              icon: AppIcons.notFound,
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
          breadcrumbs: const [('Locataires', '/location?onglet=locataires')],
          actions: [
            IconButton(
              tooltip: 'Modifier',
              icon: const Icon(AppIcons.edit),
              onPressed: () =>
                  context.go('/location/locataires/${t.id}/modifier'),
            ),
          ],
          children: [
            SideBySide(
              leftFlex: 3,
              rightFlex: 2,
              left: [
                AppSection(
                  title: 'Logement et baux',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (leases.isEmpty)
                        const AppHint(
                          'Aucun bail. Créez-le depuis la fiche du lot '
                          '(Immeubles & lots › lot › Nouveau bail).',
                        ),
                      for (final (i, l) in leases.indexed)
                        _LeaseCard(
                          lease: l,
                          first: i == 0,
                          lot: lots
                              .where((p) => p.id == l.propertyId)
                              .firstOrNull,
                          buildings: buildings,
                        ),
                    ],
                  ),
                ),
                AppSection(
                  title: 'Quittances et reçus (${payments.length})',
                  child: payments.isEmpty
                      ? const AppHint('Aucun paiement enregistré.')
                      : Column(
                          children: [
                            for (final (i, pay) in payments.indexed)
                              PaymentTile(payment: pay, first: i == 0),
                          ],
                        ),
                ),
              ],
              right: [
                AppSection(
                  title: 'Coordonnées',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (t.email.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: AppSpace.xs),
                          child: StatusText(
                            'E-mail non renseigné',
                            tone: AppTone.warn,
                          ),
                        ),
                      InfoRow('E-mail', t.email),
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
                NotesSection(NoteTarget.of(NoteSubject.locataire, t.id)),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _LeaseCard extends StatelessWidget {
  const _LeaseCard({
    required this.lease,
    required this.first,
    required this.lot,
    required this.buildings,
  });
  final Lease lease;
  final bool first;
  final Property? lot;
  final List<Building> buildings;

  @override
  Widget build(BuildContext context) {
    final l = lease;
    final building = lot?.buildingId == null
        ? null
        : buildings.where((b) => b.id == lot!.buildingId).firstOrNull;
    final line = BorderSide(color: context.colors.line);
    return Container(
      decoration: BoxDecoration(
        border: Border(top: first ? line : BorderSide.none, bottom: line),
      ),
      padding: const EdgeInsets.symmetric(vertical: AppSpace.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      [
                        lot?.name ?? 'Lot introuvable',
                        ?building?.name,
                      ].join(' · '),
                      style: context.text.titleSmall,
                    ),
                    if (lot != null && lot!.fullAddress.isNotEmpty)
                      Text(lot!.fullAddress, style: context.text.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: AppSpace.m),
              StatusText(
                l.isActive
                    ? 'En cours'
                    : l.isUpcoming
                    ? 'À venir'
                    : 'Terminé',
                tone: l.isActive ? AppTone.ok : AppTone.neutral,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.s),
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
          const SizedBox(height: AppSpace.s),
          Wrap(
            spacing: AppSpace.s,
            runSpacing: AppSpace.xs,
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
    );
  }
}
