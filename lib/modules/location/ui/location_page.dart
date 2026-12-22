import 'package:flutter/material.dart';

import '../../../core/ui/ui.dart';
import 'receipts_view.dart';
import 'rent_month_view.dart';
import 'tenants_view.dart';

/// Gestion locative : loyers du mois, locataires, quittances.
class LocationPage extends StatelessWidget {
  const LocationPage({super.key, this.initialTab});

  /// « loyers », « locataires » ou « quittances » (paramètre `onglet`).
  final String? initialTab;

  static const _tabs = ['loyers', 'locataires', 'quittances'];

  @override
  Widget build(BuildContext context) {
    final index = _tabs.indexOf(initialTab ?? '');
    return DefaultTabController(
      key: ValueKey(initialTab),
      length: _tabs.length,
      initialIndex: index < 0 ? 0 : index,
      child: PageScaffold(
        title: 'Location',
        maxWidth: double.infinity,
        bottom: const TabBar(
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [
            Tab(icon: Icon(Icons.payments_outlined), text: 'Loyers'),
            Tab(icon: Icon(Icons.people_outline), text: 'Locataires'),
            Tab(icon: Icon(Icons.receipt_long_outlined), text: 'Quittances'),
          ],
        ),
        body: const TabBarView(
          children: [
            SingleChildScrollView(
              padding: EdgeInsets.only(bottom: 48),
              child: PageBody(
                child: Padding(
                  padding: EdgeInsets.all(AppSpace.l),
                  child: AppThemeScope(child: RentMonthView()),
                ),
              ),
            ),
            TenantsView(),
            ReceiptsView(),
          ],
        ),
      ),
    );
  }
}
