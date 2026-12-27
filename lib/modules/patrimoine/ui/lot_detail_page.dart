import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../charges/ui/annual_analysis_card.dart';
import '../../depenses/ui/expense_links.dart';
import '../../location/lease_document/lease_document.dart';
import '../../location/models/inspection.dart';
import '../../location/models/lease.dart';
import '../models/property.dart';
import '../../location/models/rent_payment.dart';
import '../../location/models/tenant.dart';
import '../../location/receipts/payment_tile.dart';
import '../cost_basis_providers.dart';
import '../patrimoine_providers.dart';
import 'cost_breakdown_card.dart';
import '../../taches/models/project_note.dart';
import '../../taches/ui/notes_section.dart';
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
    await ref.read(inspectionListRepositoryProvider).delete(p.id);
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
          return const PageScaffold(
            title: 'Lot',
            breadcrumbs: [('Immeubles & lots', '/patrimoine')],
            body: EmptyState(icon: AppIcons.notFound, title: 'Lot introuvable'),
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
          breadcrumbs: [
            ('Immeubles & lots', '/patrimoine'),
            if (building != null)
              (building.name, '/patrimoine/${building.id}?onglet=lots'),
          ],
          actions: [
            IconButton(
              tooltip: 'Modifier',
              icon: const Icon(AppIcons.edit),
              onPressed: () => context.go('/lots/${p.id}/modifier'),
            ),
            AppMenuButton<String>(
              onSelected: (v) {
                if (v == 'delete') {
                  _delete(context, ref, p, leases, payments);
                }
              },
              items: [
                AppMenuItem(
                  value: 'delete',
                  icon: AppIcons.delete,
                  label: 'Supprimer',
                ),
              ],
            ),
          ],
          children: [
            SideBySide(
              leftFlex: 3,
              rightFlex: 2,
              left: [
                AppSection(
                  title: 'Baux',
                  action: OutlinedButton.icon(
                    onPressed: () => context.go('/lots/${p.id}/bail/nouveau'),
                    icon: const Icon(AppIcons.add),
                    label: const Text('Nouveau bail'),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (leases.isEmpty)
                        const AppHint(
                          'Aucun bail. Créez-en un pour suivre les loyers et '
                          'envoyer les quittances.',
                        ),
                      for (final (i, l) in leases.indexed)
                        AppListRow(
                          first: i == 0,
                          title: names(l).isEmpty ? 'Sans locataire' : names(l),
                          subtitle:
                              '${Money.format(l.rentCents)} + '
                              '${Money.format(l.chargesCents)} de charges\n'
                              'Depuis le ${Dates.day(l.startDate)}'
                              '${l.endDate != null ? ' jusqu\'au ${Dates.day(l.endDate!)}' : ''}',
                          trailing: StatusText(
                            l.isActive
                                ? 'En cours'
                                : l.isUpcoming
                                ? 'À venir'
                                : 'Terminé',
                            tone: l.isActive ? AppTone.ok : AppTone.neutral,
                          ),
                          onTap: () => context.go('/lots/${p.id}/bail/${l.id}'),
                        ),
                      for (final l in leases.where((l) => !l.isEnded))
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpace.m),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: LeaseDocButtons(lease: l),
                          ),
                        ),
                    ],
                  ),
                ),
                _InspectionSection(lot: p, leases: leases, names: names),
                if (payments.isNotEmpty)
                  AppSection(
                    title: 'Quittances',
                    child: Column(
                      children: [
                        for (final (i, pay) in payments.indexed)
                          PaymentTile(payment: pay, first: i == 0),
                      ],
                    ),
                  ),
              ],
              right: [
                AppSection(
                  title: 'Informations',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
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
                NotesSection(
                  NoteTarget.of(
                    NoteSubject.lot,
                    p.id,
                    buildingId: p.buildingId,
                  ),
                ),
              ],
            ),
            _LotRentability(lot: p, leases: leases),
          ],
        );
      },
    );
  }
}

/// Liste de contrôle du lot, gardée d'un locataire à l'autre, et états des
/// lieux déjà établis.
class _InspectionSection extends ConsumerWidget {
  const _InspectionSection({
    required this.lot,
    required this.leases,
    required this.names,
  });
  final Property lot;
  final List<Lease> leases;
  final String Function(Lease) names;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = (ref.watch(inspectionListsProvider).value ?? const [])
        .where((l) => l.id == lot.id)
        .firstOrNull;
    final done = [
      for (final i in ref.watch(inspectionsProvider).value ?? const [])
        if (leases.where((l) => l.id == i.leaseId).firstOrNull
            case final lease?)
          (i, lease),
    ];
    final furniture = lot.furnished ? lot.leaseInfo.furniture.length : 0;
    final rooms = list?.content.rooms ?? const <InspectionRoom>[];
    final items = rooms.fold<int>(0, (s, r) => s + r.items.length);
    return AppSection(
      title: 'États des lieux',
      action: TextButton.icon(
        onPressed: () => context.go('/patrimoine/import-etats-des-lieux'),
        icon: const Icon(AppIcons.upload),
        label: const Text('Importer'),
      ),
      child: Column(
        children: [
          AppListRow(
            first: true,
            title: 'Liste de contrôle du lot',
            subtitle: list == null
                ? 'À préparer : pièces, éléments, meubles, clés, compteurs'
                : '${rooms.length} pièces, $items éléments'
                      '${furniture == 0 ? '' : ', $furniture meubles'}',
            trailing: const Icon(AppIcons.next),
            onTap: () => context.go('/lots/${lot.id}/controle'),
          ),
          for (final (i, lease) in done)
            AppListRow(
              title: '${i.kind.label} du ${Dates.day(i.date)}',
              subtitle: names(lease),
              trailing: const Icon(AppIcons.next),
              onTap: () => context.go(inspectionUrl(lease, i.kind)),
            ),
        ],
      ),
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
        AppSection(
          title: 'Rentabilité',
          child: MetricsLine([
            Metric(
              'Loyer hors charges',
              rent == 0 ? '—' : '${Money.format(rent)}/mois',
              caption: rent == 0
                  ? 'Pas de bail en cours'
                  : '${moneyShort(rent * 12)} par an',
            ),
            Metric(
              'Rendement brut réel',
              Pct.ratio(y),
              caption: lc.cost.totalCents == 0
                  ? 'Coût inconnu'
                  : 'Sur ${moneyShort(lc.cost.totalCents)}, travaux compris',
            ),
          ]),
        ),
        SizedBox(height: context.sectionGap),
        SideBySide(
          left: [
            AnnualAnalysisCard.lot(
              lotId: lot.id,
              addChargeUrl: lot.buildingId == null
                  ? null
                  : expenseFormUrl(
                      buildingId: lot.buildingId,
                      propertyId: lot.id,
                      returnTo: '/lots/${lot.id}',
                    ),
            ),
          ],
          right: [CostBreakdownCard(cost: lc.cost, note: note)],
        ),
      ],
    );
  }
}
