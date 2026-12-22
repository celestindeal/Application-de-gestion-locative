import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/ui/ui.dart';
import '../../patrimoine/models/building.dart';
import '../models/lease.dart';
import '../models/tenant.dart';
import '../../patrimoine/models/property.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../location_providers.dart';

/// Liste des locataires (Location › Locataires).
class TenantsView extends ConsumerWidget {
  const TenantsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tenants = ref.watch(tenantsProvider);
    final leases = ref.watch(leasesProvider).value ?? const <Lease>[];
    final properties =
        ref.watch(propertiesProvider).value ?? const <Property>[];
    final buildings = ref.watch(buildingsProvider).value ?? const <Building>[];

    return AsyncView(
      value: tenants,
      builder: (list) {
        if (list.isEmpty) {
          return EmptyState(
            icon: AppIcons.contacts,
            title: 'Aucun locataire',
            message:
                'Ajoutez vos locataires, puis rattachez-les à un lot '
                'via un bail.',
            action: FilledButton(
              onPressed: () => context.go('/location/locataires/nouveau'),
              child: const Text('Ajouter un locataire'),
            ),
          );
        }
        String home(Tenant t) {
          final own = leases.where((l) => l.tenantIds.contains(t.id));
          final active = own.where((l) => l.isActive).firstOrNull;
          final last = active ?? own.firstOrNull;
          final property = last == null
              ? null
              : properties.where((p) => p.id == last.propertyId).firstOrNull;
          if (property == null) return 'Sans bail';
          final building = property.buildingId == null
              ? null
              : buildings.where((b) => b.id == property.buildingId).firstOrNull;
          return [
            if (active == null) 'Ancien locataire :',
            property.name,
            if (building != null) '· ${building.name}',
          ].join(' ');
        }

        return PageContent(
          children: [
            AppSection(
              title: '${list.length} locataire${list.length > 1 ? 's' : ''}',
              action: OutlinedButton.icon(
                onPressed: () => context.go('/location/locataires/nouveau'),
                icon: const Icon(AppIcons.addPerson),
                label: const Text('Ajouter un locataire'),
              ),
              child: Column(
                children: [
                  for (final (i, t) in list.indexed)
                    _TenantRow(tenant: t, home: home(t), first: i == 0),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _TenantRow extends StatelessWidget {
  const _TenantRow({
    required this.tenant,
    required this.home,
    required this.first,
  });
  final Tenant tenant;
  final String home;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final t = tenant;
    final wide = MediaQuery.sizeOf(context).width >= AppSize.narrowContent;
    final mail = t.email.isEmpty
        ? const StatusText('Pas d’e-mail', tone: AppTone.warn)
        : Text(
            t.email,
            style: context.text.bodySmall,
            overflow: TextOverflow.ellipsis,
          );
    void open() => context.go('/location/locataires/${t.id}');
    if (!wide) {
      return AppListRow(
        first: first,
        title: t.formalName,
        subtitle: home,
        below: mail,
        trailing: const Icon(AppIcons.chevron),
        onTap: open,
      );
    }
    return AppRow(
      topLine: first,
      onTap: open,
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Text(t.formalName, style: context.text.titleSmall),
          ),
          const SizedBox(width: AppSpace.l),
          Expanded(flex: 3, child: Text(home, style: context.text.bodyMedium)),
          const SizedBox(width: AppSpace.l),
          Expanded(flex: 2, child: mail),
        ],
      ),
    );
  }
}
