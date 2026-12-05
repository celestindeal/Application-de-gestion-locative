import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/platform/file_io.dart';
import '../../../core/ui/widgets.dart';
import '../../../data/providers.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../../societes/societes_providers.dart';
import '../location_providers.dart';
import '../models/lease.dart';
import '../models/tenant.dart';
import '../receipts/receipt_pdf.dart';
import 'lease_pdf.dart';

/// Rassemble les informations du bail, du lot, de l'immeuble, des
/// locataires et du bailleur pour rédiger le contrat.
Future<LeaseDocData> loadLeaseDocData(WidgetRef ref, Lease lease) async {
  final property = await ref
      .read(propertyRepositoryProvider)
      .getById(lease.propertyId);
  if (property == null) throw StateError('Lot introuvable pour ce bail.');
  final building = property.buildingId == null
      ? null
      : await ref
            .read(buildingRepositoryProvider)
            .getById(property.buildingId!);
  final company = building == null
      ? null
      : await ref.read(companyRepositoryProvider).getById(building.companyId);
  final tenantRepo = ref.read(tenantRepositoryProvider);
  final tenants = <Tenant>[
    for (final id in lease.tenantIds) ?await tenantRepo.getById(id),
  ];
  final landlord = await ref.read(settingsRepositoryProvider).get();
  final isCompany = company != null && !company.isPersonal;
  return LeaseDocData(
    lease: lease,
    property: property,
    building: building,
    tenants: tenants,
    issuer: isCompany
        ? ReceiptIssuer.fromCompany(company, landlord)
        : ReceiptIssuer.fromLandlord(landlord),
    companyLandlord: isCompany,
    companyForm: isCompany ? _form(company.kind.name) : '',
    companySiren: isCompany ? company.siren : '',
    landlordEmail: isCompany && company.email.isNotEmpty
        ? company.email
        : landlord.email,
  );
}

String _form(String kind) => switch (kind) {
  'sciIr' || 'sciIs' => 'SCI',
  'sarlFamille' => 'SARL',
  _ => '',
};

Future<Uint8List> _bytes(WidgetRef ref, Lease lease) async =>
    buildLeasePdf(await loadLeaseDocData(ref, lease));

/// Actions sur le contrat de bail (PDF pré-rempli à faire signer).
abstract final class LeaseDocActions {
  /// Télécharge le contrat (partage sur iPhone).
  static Future<void> download(
    BuildContext context,
    WidgetRef ref,
    Lease lease,
  ) async {
    try {
      final data = await loadLeaseDocData(ref, lease);
      final bytes = await buildLeasePdf(data);
      await FileIO.saveOrShare(bytes, data.fileName, 'application/pdf');
    } catch (e) {
      if (context.mounted) showMessage(context, '$e', error: true);
    }
  }

  /// Ouvre le contrat dans un nouvel onglet. Synchrone volontairement :
  /// l'onglet doit s'ouvrir pendant le clic.
  static void view(WidgetRef ref, Lease lease) =>
      FileIO.openInNewTab(_bytes(ref, lease), 'application/pdf');
}

/// Boutons « Voir » / « Télécharger le bail ».
class LeaseDocButtons extends ConsumerWidget {
  const LeaseDocButtons({super.key, required this.lease});
  final Lease lease;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Wrap(
    spacing: 8,
    runSpacing: 4,
    children: [
      OutlinedButton.icon(
        onPressed: () => LeaseDocActions.view(ref, lease),
        icon: const Icon(Icons.visibility_outlined, size: 18),
        label: const Text('Voir le bail'),
      ),
      FilledButton.tonalIcon(
        onPressed: () => LeaseDocActions.download(context, ref, lease),
        icon: const Icon(Icons.download_outlined, size: 18),
        label: const Text('Télécharger le bail'),
      ),
    ],
  );
}
