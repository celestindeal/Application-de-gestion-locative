import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/platform/file_io.dart';
import '../../../core/ui/ui.dart';
import '../../../data/providers.dart';
import '../../parametres/models/landlord_settings.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../../societes/models/company.dart';
import '../../societes/societes_providers.dart';
import '../location_providers.dart';
import '../models/inspection.dart';
import '../models/lease.dart';
import '../models/tenant.dart';
import 'doc_model.dart';
import 'lease_doc_data.dart';

/// Fichier versionné du texte officiel de la notice d'information.
const leaseNoticeAsset = 'assets/lease/notice_information.txt';

/// Notice d'information (arrêté du 29 mai 2015), jointe à la fin du bail.
final leaseNoticeProvider = FutureProvider<String>(
  (ref) => rootBundle.loadString(leaseNoticeAsset),
);

/// Données du contrat d'un bail, tenues à jour (null tant que chargement
/// ou si le bail / le lot est introuvable).
final leaseDocDataProvider = Provider.family<LeaseDocData?, String>((
  ref,
  leaseId,
) {
  final lease = ref
      .watch(leasesProvider)
      .value
      ?.where((l) => l.id == leaseId)
      .firstOrNull;
  if (lease == null) return null;
  final property = ref
      .watch(propertiesProvider)
      .value
      ?.where((p) => p.id == lease.propertyId)
      .firstOrNull;
  if (property == null) return null;
  final building = property.buildingId == null
      ? null
      : ref
            .watch(buildingsProvider)
            .value
            ?.where((b) => b.id == property.buildingId)
            .firstOrNull;
  final companies = ref.watch(companiesProvider).value ?? const [];
  // Propriétaire de l'immeuble ; à défaut, la fiche « Nom propre ».
  final company =
      (building == null
          ? null
          : companies.where((c) => c.id == building.companyId).firstOrNull) ??
      companies.where((c) => c.id == Company.personalId).firstOrNull;
  final allTenants = ref.watch(tenantsProvider).value ?? const <Tenant>[];
  final earlier =
      (ref.watch(leasesProvider).value ?? const <Lease>[])
          .where(
            (l) =>
                l.id != lease.id &&
                l.propertyId == lease.propertyId &&
                l.startDate.isBefore(lease.startDate),
          )
          .toList()
        ..sort((a, b) => b.startDate.compareTo(a.startDate));
  return LeaseDocData(
    lease: lease,
    property: property,
    building: building,
    company: company,
    tenants: [
      for (final id in lease.tenantIds)
        ?allTenants.where((t) => t.id == id).firstOrNull,
    ],
    landlord: ref.watch(settingsProvider).value ?? const LandlordSettings(),
    notice: ref.watch(leaseNoticeProvider).value ?? '',
    previousLease: earlier.firstOrNull,
  );
});

String inspectionUrl(Lease lease, InspectionKind kind) =>
    '/lots/${lease.propertyId}/bail/${lease.id}/etat-des-lieux'
    '?type=${kind.name}';

/// Ouverture / téléchargement des documents du contrat.
abstract final class LeaseDocActions {
  /// Ouvre le PDF dans un nouvel onglet. Synchrone volontairement :
  /// l'onglet doit s'ouvrir pendant le clic.
  static void viewPdf(DocFile f) =>
      FileIO.openInNewTab(renderPdf(f), 'application/pdf');

  static Future<void> downloadPdf(
    BuildContext context,
    DocFile f,
    String stem,
  ) async {
    try {
      await FileIO.saveOrShare(
        await renderPdf(f),
        '$stem.pdf',
        'application/pdf',
      );
    } catch (e) {
      if (context.mounted) showMessage(context, '$e', error: true);
    }
  }

  /// Version modifiable (RTF : Word, LibreOffice, Pages).
  static Future<void> downloadRtf(
    BuildContext context,
    DocFile f,
    String stem,
  ) async {
    try {
      await FileIO.saveOrShare(renderRtf(f), '$stem.rtf', 'application/rtf');
    } catch (e) {
      if (context.mounted) showMessage(context, '$e', error: true);
    }
  }
}

/// Accès aux deux documents d'un bail : contrat et état des lieux.
class LeaseDocButtons extends StatelessWidget {
  const LeaseDocButtons({super.key, required this.lease});
  final Lease lease;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: AppSpace.s,
    runSpacing: AppSpace.xs,
    children: [
      OutlinedButton.icon(
        onPressed: () =>
            context.go('/lots/${lease.propertyId}/bail/${lease.id}/contrat'),
        icon: const Icon(AppIcons.document),
        label: const Text('Contrat de bail'),
      ),
      OutlinedButton.icon(
        // Départ prévu : c'est la sortie qu'on prépare.
        onPressed: () => context.go(
          inspectionUrl(
            lease,
            lease.endDate == null
                ? InspectionKind.entree
                : InspectionKind.sortie,
          ),
        ),
        icon: const Icon(AppIcons.inspection),
        label: const Text('État des lieux'),
      ),
    ],
  );
}
