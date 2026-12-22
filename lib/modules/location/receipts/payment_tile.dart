import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../location_providers.dart';
import '../models/lease.dart';
import '../models/rent_payment.dart';
import 'payment_actions.dart';

/// Une quittance dans une liste, avec ses actions.
class PaymentTile extends ConsumerWidget {
  const PaymentTile({
    super.key,
    required this.payment,
    this.subtitlePrefix,
    this.first = false,
  });
  final RentPayment payment;
  final String? subtitlePrefix;
  final bool first;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = payment;
    final sent = p.sentAt != null;
    // Bail sans envoi de quittance : ne pas signaler un oubli.
    final noSending =
        !sent &&
        (ref.watch(leasesProvider).value ?? const <Lease>[]).any(
          (l) => l.id == p.leaseId && !l.sendReceipts,
        );
    final wide = MediaQuery.sizeOf(context).width >= AppSize.narrowContent;
    final status = StatusText(
      sent
          ? 'Envoyée le ${Dates.day(p.sentAt!)}'
          : noSending
          ? 'Sans envoi'
          : 'Quittance non envoyée',
      tone: sent
          ? AppTone.ok
          : noSending
          ? AppTone.neutral
          : AppTone.warn,
    );
    return AppListRow(
      first: first,
      title: [
        Dates.monthYearCapitalized(p.year, p.month),
        ?subtitlePrefix,
      ].join(' · '),
      subtitle: [
        // Loyer repris d'avant l'application : pas de numéro de quittance.
        if (p.receiptNumber.isNotEmpty) 'N° ${p.receiptNumber}',
        'payé le ${Dates.day(p.paymentDate)}',
        if (sent && p.sentTo.isNotEmpty) 'à ${p.sentTo.join(', ')}',
      ].join(' · '),
      below: wide ? null : status,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (wide) SizedBox(width: AppSize.statusColumn, child: status),
          SizedBox(
            width: wide ? AppSize.amountColumn : null,
            child: AmountStack(
              Money.format(p.paidCents),
              detail: p.isPartial ? 'partiel' : null,
            ),
          ),
          const SizedBox(width: AppSpace.s),
          PaymentMenu(payment: p),
        ],
      ),
    );
  }
}

class PaymentMenu extends ConsumerWidget {
  const PaymentMenu({super.key, required this.payment});
  final RentPayment payment;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AppMenuButton<String>(
    onSelected: (v) {
      switch (v) {
        case 'view':
          PaymentActions.view(ref, payment);
        case 'download':
          PaymentActions.download(context, ref, payment);
        case 'send':
          PaymentActions.resend(context, ref, payment);
        case 'cancel':
          PaymentActions.cancel(context, ref, payment);
      }
    },
    items: [
      AppMenuItem(
        value: 'view',
        icon: AppIcons.view,
        label: 'Voir la quittance',
      ),
      AppMenuItem(
        value: 'download',
        icon: AppIcons.download,
        label: 'Télécharger / partager',
      ),
      AppMenuItem(
        value: 'send',
        icon: AppIcons.send,
        label: payment.sentAt == null
            ? 'Envoyer par e-mail'
            : 'Renvoyer par e-mail',
      ),
      AppMenuItem(
        value: 'cancel',
        icon: AppIcons.undo,
        label: 'Annuler le paiement',
      ),
    ],
  );
}
