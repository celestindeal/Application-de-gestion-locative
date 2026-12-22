import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../models/lease.dart';
import '../../patrimoine/models/property.dart';
import '../models/rent_payment.dart';
import '../models/tenant.dart';
import '../receipts/payment_actions.dart';
import '../receipts/payment_tile.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../location_providers.dart';

/// Les loyers d'un mois en tableau, ceux à traiter en premier, avec le
/// bouton « Paiement reçu » en un clic.
/// Affichée sur l'accueil et dans Location › Loyers, filtrée par la société
/// sélectionnée. Renvoie une colonne : à placer dans une zone défilante.
class RentMonthView extends ConsumerStatefulWidget {
  const RentMonthView({super.key});

  @override
  ConsumerState<RentMonthView> createState() => _RentMonthViewState();
}

class _RentMonthViewState extends ConsumerState<RentMonthView> {
  late int _year = DateTime.now().year;
  late int _month = DateTime.now().month;
  final Set<String> _busy = {};

  // Date de paiement choisie avant de cliquer sur "Paiement reçu".
  final Map<String, DateTime> _chosenDates = {};
  String _dateKey(Lease l) => "${l.id}|$_year|$_month";
  DateTime _dateFor(Lease l) =>
      _chosenDates[_dateKey(l)] ?? l.defaultPaymentDate(_year, _month);

  Future<void> _pickDate(Lease lease) async {
    final now = DateTime.now();
    // Mois à venir : la date proposée est dans le futur, le calendrier doit
    // aller au moins jusqu'à la fin de ce mois.
    final monthEnd = Dates.lastDayOfMonth(_year, _month);
    final picked = await showDatePicker(
      context: context,
      helpText: "Date du paiement",
      initialDate: _dateFor(lease),
      firstDate: DateTime(_year - 1),
      lastDate: monthEnd.isAfter(now) ? monthEnd : now,
    );
    if (picked != null) setState(() => _chosenDates[_dateKey(lease)] = picked);
  }

  void _shiftMonth(int delta) {
    final d = DateTime(_year, _month + delta);
    setState(() {
      _year = d.year;
      _month = d.month;
    });
  }

  Future<void> _run(String leaseId, Future<void> Function() action) async {
    if (_busy.contains(leaseId)) return;
    setState(() => _busy.add(leaseId));
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy.remove(leaseId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final properties =
        ref.watch(propertiesProvider).value ?? const <Property>[];
    final tenants = ref.watch(tenantsProvider).value ?? const <Tenant>[];
    final payments =
        ref.watch(scopedPaymentsProvider).value ?? const <RentPayment>[];
    final leasesAsync = ref.watch(scopedLeasesProvider);

    return AsyncView(
      value: leasesAsync,
      builder: (allLeases) {
        final leases = allLeases
            .where((l) => l.coversMonth(_year, _month))
            .toList();
        RentPayment? paymentFor(Lease l) => payments
            .where(
              (p) => p.leaseId == l.id && p.year == _year && p.month == _month,
            )
            .firstOrNull;

        final expected = leases.fold(
          0,
          (s, l) =>
              s + (paymentFor(l)?.dueCents ?? l.totalForMonth(_year, _month)),
        );
        final received = leases.fold(
          0,
          (s, l) => s + (paymentFor(l)?.paidCents ?? 0),
        );

        // À traiter d'abord, puis par jour d'échéance.
        leases.sort((a, b) {
          final c = _rank(a, paymentFor(a)).compareTo(_rank(b, paymentFor(b)));
          return c != 0 ? c : a.dueDay.compareTo(b.dueDay);
        });
        final remaining = (expected - received).clamp(0, expected);

        return AppSection(
          title: 'Loyers de ${Dates.monthYear(_year, _month)}',
          controls: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Mois précédent',
                onPressed: () => _shiftMonth(-1),
                icon: const Icon(AppIcons.previous),
              ),
              IconButton(
                tooltip: 'Mois suivant',
                onPressed: () => _shiftMonth(1),
                icon: const Icon(AppIcons.next),
              ),
            ],
          ),
          trailing: leases.isEmpty
              ? null
              : _Summary(
                  expected: expected,
                  received: received,
                  remaining: remaining,
                ),
          child: leases.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpace.l),
                  child: Text(
                    'Aucun bail en cours sur ce mois.',
                    style: context.text.bodySmall,
                  ),
                )
              : LayoutBuilder(
                  builder: (context, box) {
                    final layout = box.maxWidth >= AppSize.wideContent
                        ? _RowLayout.wide
                        : box.maxWidth >= AppSize.narrowContent
                        ? _RowLayout.medium
                        : _RowLayout.narrow;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (layout != _RowLayout.narrow) _Header(layout),
                        for (final lease in leases)
                          _LeaseRentRow(
                            key: ValueKey(lease.id),
                            layout: layout,
                            lease: lease,
                            property: properties
                                .where((p) => p.id == lease.propertyId)
                                .firstOrNull,
                            tenants: tenants
                                .where((t) => lease.tenantIds.contains(t.id))
                                .toList(),
                            payment: paymentFor(lease),
                            busy: _busy.contains(lease.id),
                            year: _year,
                            month: _month,
                            paymentDate: _dateFor(lease),
                            onPickDate: () => _pickDate(lease),
                            onValidate: () => _run(
                              lease.id,
                              () => PaymentActions.validate(
                                context,
                                ref,
                                lease: lease,
                                year: _year,
                                month: _month,
                                paymentDate: _dateFor(lease),
                              ),
                            ),
                            onValidateWithDetails: () => _run(
                              lease.id,
                              () => PaymentActions.validateWithDetails(
                                context,
                                ref,
                                lease: lease,
                                year: _year,
                                month: _month,
                                initialDate: _dateFor(lease),
                              ),
                            ),
                            onSend: () => _run(lease.id, () async {
                              final p = paymentFor(lease);
                              if (p != null) {
                                await PaymentActions.resend(context, ref, p);
                              }
                            }),
                          ),
                      ],
                    );
                  },
                ),
        );
      },
    );
  }
}

/// Ordre d'affichage : en attente, partiel, quittance à envoyer, réglé.
int _rank(Lease l, RentPayment? p) => p == null
    ? 0
    : p.isPartial
    ? 1
    : p.sentAt == null && l.sendReceipts
    ? 2
    : 3;

/// Tableau complet, tableau resserré (locataire sous le lot), ou lignes
/// empilées (iPhone).
enum _RowLayout { wide, medium, narrow }

/// Largeurs communes à l'en-tête et aux lignes du tableau.
abstract final class _Columns {
  static const lot = 30;
  static const tenant = 22;
  static const status = 34;
  static const amount = 96.0;
  static double statusGap(_RowLayout l) =>
      l == _RowLayout.wide ? AppSpace.xl + AppSpace.s : AppSpace.l;

  /// Boutons plus larges au doigt qu'à la souris.
  static double actions(BuildContext context, _RowLayout l) =>
      l == _RowLayout.wide
      ? 286
      : context.isWide
      ? 212
      : 232;
}

class _Header extends StatelessWidget {
  const _Header(this.layout);
  final _RowLayout layout;

  @override
  Widget build(BuildContext context) {
    final style = context.text.labelMedium;
    final wide = layout == _RowLayout.wide;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.s,
        vertical: AppSpace.xs + 2,
      ),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.colors.lineStrong)),
      ),
      child: Row(
        children: [
          Expanded(
            flex: _Columns.lot,
            child: Text(wide ? 'Lot' : 'Lot et locataire', style: style),
          ),
          if (wide)
            Expanded(
              flex: _Columns.tenant,
              child: Text('Locataire', style: style),
            ),
          SizedBox(
            width: _Columns.amount,
            child: Text('Montant', style: style, textAlign: TextAlign.right),
          ),
          SizedBox(width: _Columns.statusGap(layout)),
          Expanded(
            flex: _Columns.status,
            child: Text('Statut', style: style),
          ),
          SizedBox(width: _Columns.actions(context, layout)),
        ],
      ),
    );
  }
}

/// « Encaissé 3 445 € sur 4 890 €, reste 1 445 € ».
class _Summary extends StatelessWidget {
  const _Summary({
    required this.expected,
    required this.received,
    required this.remaining,
  });
  final int expected;
  final int received;
  final int remaining;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      text:
          'Encaissé ${Money.format(received)} sur ${Money.format(expected)}, ',
      children: [
        TextSpan(
          text: 'reste ${Money.format(remaining)}',
          style: TextStyle(
            color: context.colors.ink,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
    style: context.text.bodySmall?.copyWith(fontFeatures: AppTheme.tabular),
  );
}

class _LeaseRentRow extends ConsumerWidget {
  const _LeaseRentRow({
    super.key,
    required this.layout,
    required this.lease,
    required this.property,
    required this.tenants,
    required this.payment,
    required this.busy,
    required this.year,
    required this.month,
    required this.paymentDate,
    required this.onPickDate,
    required this.onValidate,
    required this.onValidateWithDetails,
    required this.onSend,
  });

  final _RowLayout layout;
  final Lease lease;
  final Property? property;
  final List<Tenant> tenants;
  final RentPayment? payment;
  final bool busy;
  final int year;
  final int month;
  final DateTime paymentDate;
  final VoidCallback onPickDate;
  final VoidCallback onValidate;
  final VoidCallback onValidateWithDetails;
  final VoidCallback onSend;

  bool get _missingEmail =>
      lease.sendReceipts && tenants.every((t) => t.email.trim().isEmpty);

  /// Ce que fera « Paiement reçu » : à qui part la quittance.
  String get _sendInfo => !lease.sendReceipts
      ? 'Pas d\'envoi de quittance (réglé dans le bail)'
      : _missingEmail
      ? 'Aucun e-mail locataire : la quittance ne pourra pas être envoyée'
      : 'Quittance envoyée au clic à '
            '${tenants.map((t) => t.email).where((e) => e.isNotEmpty).join(', ')}';

  (AppTone, String, String) get _status {
    final p = payment;
    if (p == null) {
      return (
        AppTone.warn,
        'En attente',
        _missingEmail
            ? 'aucun e-mail locataire'
            : 'échéance le ${lease.dueDay}',
      );
    }
    if (p.isPartial) {
      return (
        AppTone.bad,
        'Partiel',
        [
          // Sans la place, « reste » suffit : le montant dû est à côté.
          if (layout == _RowLayout.wide) 'reçu ${Money.format(p.paidCents)}',
          'reste ${Money.format(p.remainingCents)}',
        ].join(', '),
      );
    }
    final paid = Dates.dayMonth(p.paymentDate);
    if (p.sentAt != null) {
      return (AppTone.ok, 'Payé', 'le $paid, quittance envoyée');
    }
    return lease.sendReceipts
        ? (AppTone.bad, 'Quittance à envoyer', 'payé le $paid')
        : (AppTone.ok, 'Payé', 'le $paid, sans envoi');
  }

  /// Bouton principal de la ligne, ou null si rien n'est attendu.
  Widget? _mainButton() {
    final p = payment;
    if (p == null) {
      return Tooltip(
        message: _sendInfo,
        child: OutlinedButton(
          onPressed: onValidate,
          child: Text(
            lease.sendReceipts ? 'Paiement reçu + envoi' : 'Paiement reçu',
          ),
        ),
      );
    }
    if (p.sentAt == null && lease.sendReceipts) {
      return OutlinedButton(
        onPressed: onSend,
        child: Text(p.isPartial ? 'Envoyer le reçu' : 'Envoyer la quittance'),
      );
    }
    return null;
  }

  Widget _menu() {
    final p = payment;
    if (p != null) return PaymentMenu(payment: p);
    return AppMenuButton<VoidCallback>(
      tooltip: 'Date, autre montant…',
      onSelected: (action) => action(),
      items: [
        PopupMenuItem(enabled: false, child: AppHint(_sendInfo)),
        const PopupMenuDivider(),
        AppMenuItem(
          value: onPickDate,
          icon: AppIcons.date,
          label: 'Changer la date (${Dates.day(paymentDate)})',
        ),
        AppMenuItem(
          value: onValidateWithDetails,
          icon: AppIcons.options,
          label: 'Autre montant (paiement partiel…)',
        ),
      ],
    );
  }

  Widget _date() => Tooltip(
    message: 'Changer la date du paiement',
    child: TextButton.icon(
      onPressed: onPickDate,
      icon: const Icon(AppIcons.date),
      label: Text(Dates.dayMonth(paymentDate)),
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final muted = context.text.bodySmall;
    final name = property?.name ?? 'Bien supprimé';
    final building = ref
        .watch(buildingsProvider)
        .value
        ?.where((b) => b.id == property?.buildingId)
        .firstOrNull
        ?.name;
    final place = building == null || building == name ? null : building;
    final who = [
      tenants.map((t) => t.displayName).join(', '),
      if (lease.isProrated(year, month))
        'prorata ${lease.occupiedDays(year, month)} j',
    ].join(' · ');
    final amount = AmountText(Money.format(lease.totalForMonth(year, month)));
    final (tone, label, detail) = _status;
    final button = _mainButton();
    final onTap = property == null
        ? null
        : () => context.go('/lots/${property!.id}');

    const spinner = Padding(
      padding: EdgeInsets.all(AppSpace.s),
      child: SizedBox.square(
        dimension: AppSize.icon,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
    );

    if (layout == _RowLayout.narrow) {
      return AppRow(
        onTap: onTap,
        padding: const EdgeInsets.symmetric(vertical: AppSpace.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Text(name, style: context.text.titleSmall)),
                const SizedBox(width: AppSpace.s),
                amount,
              ],
            ),
            Text([who, ?place].join(' · '), style: muted),
            const SizedBox(height: AppSpace.xs),
            Row(
              children: [
                Expanded(
                  child: StatusText(
                    label,
                    tone: tone,
                    detail: detail,
                    stacked: true,
                  ),
                ),
                if (busy) spinner else ...[?button, _menu()],
              ],
            ),
          ],
        ),
      );
    }

    final wide = layout == _RowLayout.wide;
    return AppRow(
      onTap: onTap,
      child: Row(
        children: [
          Expanded(
            flex: _Columns.lot,
            child: wide
                ? Text.rich(
                    TextSpan(
                      text: name,
                      style: context.text.titleSmall,
                      children: [
                        if (place != null)
                          TextSpan(text: '  $place', style: muted),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: context.text.titleSmall),
                      Text(
                        [who, ?place].join(' · '),
                        style: muted,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
          ),
          if (wide)
            Expanded(
              flex: _Columns.tenant,
              child: Text(who, style: context.text.bodyMedium),
            ),
          SizedBox(width: _Columns.amount, child: amount),
          SizedBox(width: _Columns.statusGap(layout)),
          Expanded(
            flex: _Columns.status,
            child: StatusText(
              label,
              tone: tone,
              detail: detail,
              stacked: !wide,
            ),
          ),
          SizedBox(
            width: _Columns.actions(context, layout),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: busy
                  ? const [spinner]
                  : [
                      if (wide && payment == null) _date(),
                      if (button != null) ...[
                        const SizedBox(width: AppSpace.s),
                        button,
                      ],
                      const SizedBox(width: AppSpace.xs),
                      _menu(),
                    ],
            ),
          ),
        ],
      ),
    );
  }
}
