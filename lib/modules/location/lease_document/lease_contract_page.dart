import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../location_providers.dart';
import '../models/lease.dart';
import '../models/lease_contract.dart';
import 'irl.dart';
import 'lease_check.dart';
import 'lease_doc_data.dart';
import 'lease_document.dart';
import 'lease_text.dart';

/// Contrat de bail d'un bail : contrôle de conformité, documents à
/// télécharger, pièces à joindre et clauses propres au contrat.
class LeaseContractPage extends ConsumerWidget {
  const LeaseContractPage({
    super.key,
    required this.propertyId,
    required this.leaseId,
  });
  final String propertyId;
  final String leaseId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(leaseDocDataProvider(leaseId));
    if (d == null) {
      final loading = ref.watch(leasesProvider).isLoading;
      return Scaffold(
        appBar: AppBar(),
        body: loading
            ? const Center(child: CircularProgressIndicator())
            : const EmptyState(
                icon: Icons.search_off,
                title: 'Bail introuvable',
              ),
      );
    }
    final issues = checkLease(d);
    return PageScaffold(
      title: 'Contrat de bail',
      maxWidth: AppTokens.formWidth,
      breadcrumbs: [(d.property.name, '/lots/$propertyId')],
      body: ListView(
        padding: const EdgeInsets.only(bottom: 48),
        children: [
          _RegimeCard(d: d),
          _IssuesCard(d: d, issues: issues),
          _DocumentsCard(d: d, issues: issues),
          _AnnexesCard(d: d),
          _ClausesForm(key: ValueKey(d.lease.id), d: d),
        ],
      ),
    );
  }
}

class _RegimeCard extends StatelessWidget {
  const _RegimeCard({required this.d});
  final LeaseDocData d;

  @override
  Widget build(BuildContext context) {
    final landlord = d.personal
        ? 'Bailleur en nom propre'
              '${d.buildingInfo.coLandlords.isEmpty ? '' : ' (${d.landlords.length} bailleurs)'}'
        : d.company!.isSci
        ? (d.familySci ? 'SCI familiale' : 'SCI non familiale')
        : 'Bailleur personne morale';
    return SectionCard(
      title: 'Régime du bail',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InfoRow(
            'Type',
            '${d.furnished ? 'Meublé' : 'Vide'} · $landlord'
                '${d.colocation ? ' · colocation (${d.tenants.length} locataires)' : ''}',
          ),
          InfoRow(
            'Durée',
            '${durationLabel(d.durationMonths)} (minimum légal : '
                '${durationLabel(d.minDurationMonths)}'
                '${d.furnished ? ', 9 mois pour un étudiant' : ''})',
          ),
          InfoRow(
            'Dépôt de garantie',
            '${Money.format(d.lease.depositCents)} (maximum '
                '${Money.format(d.depositCapCents)})',
          ),
          InfoRow(
            'Préavis du locataire',
            d.furnished || d.buildingInfo.tenseZone == true
                ? '1 mois'
                : '3 mois (1 mois dans les cas prévus par la loi)',
          ),
        ],
      ),
    );
  }
}

String _fixUrl(LeaseDocData d, LeaseIssue i) {
  final back = Uri.encodeComponent(
    '/lots/${d.property.id}/bail/${d.lease.id}/contrat',
  );
  return switch (i.target) {
    FixTarget.contract => '',
    FixTarget.lease => '/lots/${d.property.id}/bail/${d.lease.id}?retour=$back',
    FixTarget.lot => '/lots/${d.property.id}/modifier?retour=$back',
    FixTarget.building =>
      d.building == null
          ? '/lots/${d.property.id}/modifier?retour=$back'
          : '/patrimoine/${d.building!.id}/modifier?retour=$back',
    FixTarget.company => '/societes/${d.company?.id}?retour=$back',
    FixTarget.settings => '/parametres',
    FixTarget.tenant =>
      '/location/locataires/${i.targetId}/modifier?retour=$back',
  };
}

class _IssuesCard extends StatelessWidget {
  const _IssuesCard({required this.d, required this.issues});
  final LeaseDocData d;
  final List<LeaseIssue> issues;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final blocking = issues.where((i) => i.blocking).toList();
    final warnings = issues.where((i) => !i.blocking).toList();
    Widget tile(LeaseIssue i) {
      final url = _fixUrl(d, i);
      return ListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        leading: Icon(
          i.blocking ? Icons.block : Icons.warning_amber,
          color: i.blocking ? scheme.error : Colors.orange.shade800,
        ),
        title: Text(i.message),
        subtitle: Text(i.target.label),
        trailing: url.isEmpty
            ? null
            : TextButton(
                onPressed: () => context.go(url),
                child: const Text('Compléter'),
              ),
      );
    }

    return SectionCard(
      title: 'Vérification',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (blocking.isEmpty)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.check_circle, color: Colors.green.shade700),
              title: const Text(
                'Toutes les mentions obligatoires sont '
                'renseignées.',
              ),
            )
          else
            Text(
              '${blocking.length} point${blocking.length > 1 ? 's' : ''} '
              'bloquant${blocking.length > 1 ? 's' : ''} : le contrat ne peut '
              'pas être généré tant qu’ils ne sont pas réglés. Les clauses du '
              'contrat se complètent plus bas sur cette page.',
              style: TextStyle(color: scheme.error),
            ),
          for (final i in blocking) tile(i),
          for (final i in warnings) tile(i),
        ],
      ),
    );
  }
}

class _DocumentsCard extends StatelessWidget {
  const _DocumentsCard({required this.d, required this.issues});
  final LeaseDocData d;
  final List<LeaseIssue> issues;

  /// Avec des avertissements, l'action se lance depuis le bouton de la
  /// boîte de dialogue (un clic : l'onglet PDF n'est pas bloqué).
  void _run(BuildContext context, VoidCallback action) {
    final warnings = issues.where((i) => !i.blocking).toList();
    if (warnings.isEmpty) {
      action();
      return;
    }
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Générer malgré les avertissements ?'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final w in warnings)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('• ${w.message}'),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () {
              action();
              Navigator.pop(ctx);
            },
            child: const Text('Générer'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ready = !issues.any((i) => i.blocking);
    final lease = leaseDocFile(d);
    final caution = d.lease.contract.guarantee == GuaranteeType.person;
    return SectionCard(
      title: 'Documents',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: !ready
                    ? null
                    : () => _run(context, () => LeaseDocActions.viewPdf(lease)),
                icon: const Icon(Icons.visibility_outlined),
                label: const Text('Voir le bail'),
              ),
              OutlinedButton.icon(
                onPressed: !ready
                    ? null
                    : () => _run(
                        context,
                        () => LeaseDocActions.downloadPdf(
                          context,
                          lease,
                          d.fileStem,
                        ),
                      ),
                icon: const Icon(Icons.download_outlined),
                label: const Text('Télécharger (PDF)'),
              ),
              OutlinedButton.icon(
                onPressed: !ready
                    ? null
                    : () => _run(
                        context,
                        () => LeaseDocActions.downloadRtf(
                          context,
                          lease,
                          d.fileStem,
                        ),
                      ),
                icon: const Icon(Icons.edit_document),
                label: const Text('Version modifiable (Word)'),
              ),
              if (caution) ...[
                OutlinedButton.icon(
                  onPressed: !ready
                      ? null
                      : () => LeaseDocActions.viewPdf(guaranteeActDocFile(d)),
                  icon: const Icon(Icons.handshake_outlined),
                  label: const Text('Acte de cautionnement'),
                ),
                OutlinedButton.icon(
                  onPressed: !ready
                      ? null
                      : () => LeaseDocActions.downloadRtf(
                          context,
                          guaranteeActDocFile(d),
                          'Caution_${d.fileStem}',
                        ),
                  icon: const Icon(Icons.edit_document),
                  label: const Text('Acte de caution (Word)'),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Faites relire le premier bail généré par l’ADIL de la Loire '
            '(consultation gratuite) avant de le faire signer.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _AnnexesCard extends ConsumerWidget {
  const _AnnexesCard({required this.d});
  final LeaseDocData d;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = annexChecklist(d);
    final provided = d.lease.contract.providedAnnexes.toSet();
    final missing = items.where((a) => !provided.contains(a.key)).length;
    Future<void> toggle(String key, bool on) async {
      final next = {...provided};
      on ? next.add(key) : next.remove(key);
      final l = d.lease;
      await ref
          .read(leaseRepositoryProvider)
          .save(
            l.withDocumentTerms(
              durationMonths: l.durationMonths,
              irlQuarter: l.irlQuarter,
              irlValue: l.irlValue,
              chargesFlat: l.chargesFlat,
              paymentMethod: l.paymentMethod,
              previousRentCents: l.previousRentCents,
              worksDescription: l.worksDescription,
              specialConditions: l.specialConditions,
              contract: l.contract.copyWith(providedAnnexes: next.toList()),
            ),
          );
    }

    return SectionCard(
      title: 'Pièces à joindre',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            missing == 0
                ? 'Toutes les pièces sont fournies.'
                : '$missing pièce${missing > 1 ? 's' : ''} manquante'
                      '${missing > 1 ? 's' : ''}.',
          ),
          for (final a in items)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: provided.contains(a.key),
              onChanged: (v) => toggle(a.key, v ?? false),
              title: Text(a.label),
              subtitle: a.detail.isEmpty ? null : Text(a.detail),
            ),
        ],
      ),
    );
  }
}

/// Clauses propres au contrat (enregistrées sur le bail).
class _ClausesForm extends ConsumerStatefulWidget {
  const _ClausesForm({super.key, required this.d});
  final LeaseDocData d;

  @override
  ConsumerState<_ClausesForm> createState() => _ClausesFormState();
}

class _ClausesFormState extends ConsumerState<_ClausesForm> {
  final _form = GlobalKey<FormState>();
  late final Lease _l = widget.d.lease;
  late final LeaseContract _c = _l.contract;
  late final _duration = TextEditingController(
    text: _l.durationMonths?.toString() ?? '',
  );
  late final _reducedEvent = TextEditingController(
    text: _c.reducedDurationEvent,
  );
  late final _irlQuarter = TextEditingController(
    text: _l.irlQuarter.trim().isNotEmpty
        ? _l.irlQuarter
        : widget.d.suggestedIrlQuarter.label,
  );
  late final _irlValue = TextEditingController(
    text: _l.irlValue == null ? '' : Pct.toInput(_l.irlValue!),
  );
  late final _revisionDate = TextEditingController(text: _c.revisionDate);
  late final _previousRent = TextEditingController(
    text: switch (_l.previousRentCents ??
        (_previousRecent == true ? widget.d.previousLease?.rentCents : null)) {
      null => '',
      final cents => Money.toInput(cents),
    },
  );
  late final _savings = TextEditingController(text: _c.savingsContribution);

  /// Mode de paiement : choix de la liste, ou [_otherPayment] (texte libre).
  late String _paymentChoice = _l.paymentMethod.trim().isEmpty
      ? paymentMethodOptions.first
      : paymentMethodOptions.contains(_l.paymentMethod.trim())
      ? _l.paymentMethod.trim()
      : _otherPayment;
  static const _otherPayment = 'autre';
  late final _paymentMethod = TextEditingController(
    text: _paymentChoice == _otherPayment ? _l.paymentMethod : '',
  );
  late final _paymentPlace = TextEditingController(text: _c.paymentPlace);
  late final _works = TextEditingController(
    text: _l.worksDescription.trim().isEmpty ? 'Néant' : _l.worksDescription,
  );
  late final _worksAmount = TextEditingController(
    text: _c.worksAmountCents == null
        ? ''
        : Money.toInput(_c.worksAmountCents!),
  );
  late final _landlordWorks = TextEditingController(
    text: _c.landlordWorksIncrease,
  );
  late final _tenantWorks = TextEditingController(text: _c.tenantWorksDecrease);
  late final _guarantorName = TextEditingController(text: _c.guarantorName);
  late final _guarantorAddress = TextEditingController(
    text: _c.guarantorAddress,
  );
  late final _guarantorDuration = TextEditingController(
    text: _c.guarantorDuration,
  );
  late final _guarantorMax = TextEditingController(
    text: _c.guarantorMaxCents == null
        ? ''
        : Money.toInput(_c.guarantorMaxCents!),
  );
  late final _organization = TextEditingController(
    text: _c.guaranteeOrganization,
  );
  late final _special = TextEditingController(text: _l.specialConditions);
  late final _agent = TextEditingController(text: _c.agent);
  late final _signPlace = TextEditingController(
    text: _c.signPlace.isNotEmpty
        ? _c.signPlace
        : [
            widget.d.company?.city.trim() ?? '',
            widget.d.property.city.trim(),
          ].firstWhere((c) => c.isNotEmpty, orElse: () => ''),
  );
  late bool _mixedUse = _c.mixedUse;
  late bool _rentRevision = _c.rentRevision;
  late bool? _previousRecent =
      _c.previousTenantRecent ?? widget.d.previousTenantRecentSuggestion;
  late DateTime? _previousPaid = _c.previousRentPaidDate;
  late DateTime? _previousRevision = _c.previousRentRevisionDate;
  late bool _chargesFlat = _l.chargesFlat;
  late bool _arrears = _c.paidInArrears;
  late GuaranteeType _guarantee = _c.guarantee;
  late bool _openEnded = _c.guarantorOpenEnded;
  late bool _gli = _c.gli;
  late bool _clauseInsurance = _c.clauseInsurance;
  late bool _clauseNuisance = _c.clauseNuisance;
  late bool _clauseResidence = _c.clauseMainResidence;

  /// Proposée : aujourd'hui, ou l'entrée du locataire si elle est passée.
  late DateTime? _signDate = _c.signDate ?? _defaultSignDate();

  DateTime _defaultSignDate() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final start = widget.d.lease.startDate;
    return start.isBefore(today) ? start : today;
  }

  /// Valeurs proposées (non encore enregistrées) affichées dans le
  /// formulaire.
  late final bool _proposed =
      _l.paymentMethod.trim().isEmpty ||
      _l.worksDescription.trim().isEmpty ||
      _c.signPlace.trim().isEmpty ||
      _c.signDate == null ||
      (_c.previousTenantRecent == null &&
          widget.d.previousTenantRecentSuggestion != null) ||
      _l.irlQuarter.trim().isEmpty;
  late bool _backdated = _c.backdatedConfirmed;
  late bool _electronic = _c.electronicSignature;

  List<TextEditingController> get _controllers => [
    _duration,
    _reducedEvent,
    _irlQuarter,
    _irlValue,
    _revisionDate,
    _previousRent,
    _savings,
    _paymentMethod,
    _paymentPlace,
    _works,
    _worksAmount,
    _landlordWorks,
    _tenantWorks,
    _guarantorName,
    _guarantorAddress,
    _guarantorDuration,
    _guarantorMax,
    _organization,
    _special,
    _agent,
    _signPlace,
  ];

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final lease = widget.d.lease.withDocumentTerms(
      durationMonths: int.tryParse(_duration.text.trim()),
      irlQuarter: _irlQuarter.text.trim(),
      irlValue: Pct.parse(_irlValue.text),
      chargesFlat: _chargesFlat,
      paymentMethod: _paymentChoice == _otherPayment
          ? _paymentMethod.text.trim()
          : _paymentChoice,
      previousRentCents: Money.parse(_previousRent.text),
      worksDescription: _works.text.trim(),
      specialConditions: _special.text.trim(),
      contract: LeaseContract(
        mixedUse: _mixedUse,
        agent: _agent.text.trim(),
        reducedDurationEvent: _reducedEvent.text.trim(),
        rentRevision: _rentRevision,
        revisionDate: _revisionDate.text.trim(),
        previousTenantRecent: _previousRecent,
        previousRentPaidDate: _previousPaid,
        previousRentRevisionDate: _previousRevision,
        savingsContribution: _savings.text.trim(),
        paidInArrears: _arrears,
        paymentPlace: _paymentPlace.text.trim(),
        worksAmountCents: Money.parse(_worksAmount.text),
        landlordWorksIncrease: _landlordWorks.text.trim(),
        tenantWorksDecrease: _tenantWorks.text.trim(),
        guarantee: _guarantee,
        guarantorName: _guarantorName.text.trim(),
        guarantorAddress: _guarantorAddress.text.trim(),
        guarantorOpenEnded: _openEnded,
        guarantorDuration: _guarantorDuration.text.trim(),
        guarantorMaxCents: Money.parse(_guarantorMax.text),
        guaranteeOrganization: _organization.text.trim(),
        gli: _gli,
        clauseInsurance: _clauseInsurance,
        clauseNuisance: _clauseNuisance,
        clauseMainResidence: _clauseResidence,
        signPlace: _signPlace.text.trim(),
        signDate: _signDate,
        backdatedConfirmed: _backdated,
        electronicSignature: _electronic,
        providedAnnexes: widget.d.lease.contract.providedAnnexes,
      ),
    );
    await ref.read(leaseRepositoryProvider).save(lease);
    if (mounted) showMessage(context, 'Clauses du contrat enregistrées');
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final small = Theme.of(context).textTheme.bodySmall;
    Widget help(String t) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(t, style: small),
    );
    final forbidden = forbiddenClausesIn(_special.text);
    return SectionCard(
      title: 'Clauses du contrat',
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_proposed)
              help(
                'Certaines rubriques vides sont préremplies avec une valeur '
                'proposée (mode de paiement, « Néant », lieu et date de '
                'signature…) : vérifiez-les, puis enregistrez les clauses.',
              ),
            const SectionTitle('Durée et destination'),
            AppTextField(
              controller: _duration,
              label: 'Durée du bail (mois)',
              hint:
                  'Vide = minimum légal (${d.minDurationMonths} mois)'
                  '${d.furnished ? ' ; 9 = bail étudiant' : ''}',
              keyboardType: TextInputType.number,
            ),
            if (!d.furnished && d.personal)
              AppTextField(
                controller: _reducedEvent,
                label: 'Durée réduite : événement précis la justifiant',
                hint:
                    'Raison professionnelle ou familiale de reprise du '
                    'logement (sinon laisser vide)',
                maxLines: 2,
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Usage mixte professionnel et d’habitation'),
              value: _mixedUse,
              onChanged: (v) => setState(() => _mixedUse = v),
            ),
            const SectionTitle('Loyer'),
            if (d.revisionForbidden)
              help(
                'Logement classé F ou G : le loyer ne peut pas être révisé ; '
                'le contrat le mentionne.',
              )
            else ...[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Révision annuelle selon l’IRL'),
                value: _rentRevision,
                onChanged: (v) => setState(() => _rentRevision = v),
              ),
              if (_rentRevision) ...[
                help(
                  'Dernier IRL publié par l’INSEE à la date de signature : '
                  '${IrlQuarter.latestPublished(_signDate ?? DateTime.now()).label} '
                  '(valeur sur insee.fr).',
                ),
                FieldRow(
                  children: [
                    AppTextField(
                      controller: _irlQuarter,
                      label: 'IRL : trimestre de référence',
                      hint: 'Ex. 3e trimestre 2026',
                    ),
                    AppTextField(
                      controller: _irlValue,
                      label: 'IRL : valeur',
                      hint: 'Ex. 146,68',
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                    ),
                  ],
                ),
                AppTextField(
                  controller: _revisionDate,
                  label: 'Date de révision',
                  hint: 'Vide = date anniversaire du contrat',
                ),
              ],
            ],
            AppDropdown<bool?>(
              label: 'Précédent locataire parti il y a moins de 18 mois',
              value: _previousRecent,
              items: const {
                null: 'Non renseigné',
                true: 'Oui',
                false: 'Non (ou première location)',
              },
              onChanged: (v) => setState(() => _previousRecent = v),
            ),
            help(switch (d.previousLease) {
              null =>
                'Aucun bail précédent enregistré pour ce lot : « Non » s’il '
                    's’agit d’une première location ou si le logement est '
                    'vide depuis plus de 18 mois.',
              final prev =>
                'Bail précédent enregistré : loyer de '
                    '${Money.format(prev.rentCents)} hors charges, terminé le '
                    '${Dates.day(d.previousLeaseEnd!)}.',
            }),
            if (_previousRecent == true)
              FieldRow(
                children: [
                  MoneyField(
                    controller: _previousRent,
                    label: 'Son dernier loyer (hors charges)',
                  ),
                  DateField(
                    label: 'Versé le',
                    value: _previousPaid,
                    clearable: true,
                    onChanged: (v) => setState(() => _previousPaid = v),
                  ),
                  DateField(
                    label: 'Dernière révision le',
                    value: _previousRevision,
                    clearable: true,
                    onChanged: (v) => setState(() => _previousRevision = v),
                  ),
                ],
              ),
            const SectionTitle('Charges et paiement'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Charges au forfait'),
              subtitle: Text(
                d.furnished
                    ? 'Sinon : provisions avec régularisation annuelle.'
                    : 'Bail vide : forfait permis seulement en colocation.',
              ),
              value: _chargesFlat,
              onChanged: (v) => setState(() => _chargesFlat = v),
            ),
            if (!d.furnished)
              AppTextField(
                controller: _savings,
                label: 'Contribution pour le partage des économies de charges',
                hint: 'Montant, durée, travaux concernés — vide = Néant',
              ),
            FieldRow(
              children: [
                AppDropdown<String>(
                  label: 'Mode de paiement',
                  value: _paymentChoice,
                  items: {
                    '': '—',
                    for (final o in paymentMethodOptions)
                      o: o.startsWith('espèces')
                          ? 'espèces (dans la limite légale)'
                          : o,
                    _otherPayment: 'autre (préciser)',
                  },
                  onChanged: (v) => setState(() => _paymentChoice = v ?? ''),
                ),
                AppTextField(
                  controller: _paymentPlace,
                  label: 'Lieu de paiement (facultatif)',
                ),
              ],
            ),
            if (_paymentChoice == _otherPayment)
              AppTextField(
                controller: _paymentMethod,
                label: 'Mode de paiement (autre)',
                hint: 'Ex. prélèvement automatique choisi par le locataire',
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Précisez le mode' : null,
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Paiement à terme échu'),
              subtitle: const Text('Sinon : à échoir, d’avance (usuel).'),
              value: _arrears,
              onChanged: (v) => setState(() => _arrears = v),
            ),
            const SectionTitle('Travaux'),
            FieldRow(
              children: [
                AppTextField(
                  controller: _works,
                  label: 'Travaux depuis le dernier contrat',
                  hint: 'Nature des travaux — ou Néant',
                  maxLines: 2,
                ),
                MoneyField(controller: _worksAmount, label: 'Montant'),
              ],
            ),
            AppTextField(
              controller: _landlordWorks,
              label: 'Majoration de loyer pour travaux du bailleur',
              hint: 'Vide = Néant',
            ),
            AppTextField(
              controller: _tenantWorks,
              label: 'Diminution de loyer pour travaux du locataire',
              hint: 'Vide = Néant',
            ),
            const SectionTitle('Garanties'),
            AppDropdown<GuaranteeType>(
              label: 'Garantie',
              value: _guarantee,
              items: {for (final g in GuaranteeType.values) g: g.label},
              onChanged: (v) =>
                  setState(() => _guarantee = v ?? GuaranteeType.none),
            ),
            if (_guarantee == GuaranteeType.person) ...[
              if (!d.threeYearLandlord)
                help(
                  'SCI non familiale : caution personne physique interdite, '
                  'sauf locataire étudiant non boursier.',
                ),
              FieldRow(
                children: [
                  AppTextField(
                    controller: _guarantorName,
                    label: 'Caution : civilité, prénom, nom',
                  ),
                  AppTextField(
                    controller: _guarantorAddress,
                    label: 'Domicile de la caution',
                  ),
                ],
              ),
              FieldRow(
                children: [
                  MoneyField(
                    controller: _guarantorMax,
                    label: 'Montant maximal garanti',
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Durée indéterminée'),
                    value: _openEnded,
                    onChanged: (v) => setState(() => _openEnded = v),
                  ),
                ],
              ),
              if (!_openEnded)
                AppTextField(
                  controller: _guarantorDuration,
                  label: 'Durée de l’engagement',
                  hint: 'Ex. 6 ans, jusqu’au 30/06/2032',
                ),
            ],
            if (_guarantee == GuaranteeType.visale ||
                _guarantee == GuaranteeType.organization)
              AppTextField(
                controller: _organization,
                label: _guarantee == GuaranteeType.visale
                    ? 'N° du visa Visale'
                    : 'Organisme et référence',
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Assurance loyers impayés (GLI) souscrite'),
              value: _gli,
              onChanged: (v) => setState(() => _gli = v),
            ),
            const SectionTitle('Clause résolutoire'),
            help(
              'Le défaut de paiement (loyer, charges, dépôt de garantie) est '
              'toujours une cause de résiliation. Clauses facultatives :',
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Défaut d’assurance des risques locatifs'),
              value: _clauseInsurance,
              onChanged: (v) => setState(() => _clauseInsurance = v ?? true),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Troubles de voisinage constatés par une décision de justice',
              ),
              value: _clauseNuisance,
              onChanged: (v) => setState(() => _clauseNuisance = v ?? true),
            ),
            if (d.buildingInfo.mainResidenceEasement)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Non-respect de la servitude de résidence principale',
                ),
                value: _clauseResidence,
                onChanged: (v) => setState(() => _clauseResidence = v ?? true),
              ),
            const SectionTitle('Autres conditions'),
            AppTextField(
              controller: _special,
              label: 'Conditions particulières',
              hint: 'Vide = Néant',
              maxLines: 4,
              onChanged: (_) => setState(() {}),
            ),
            for (final f in forbidden)
              help('⚠ Clause peut-être interdite : $f.'),
            AppTextField(
              controller: _agent,
              label: 'Mandataire (agence)',
              hint: 'Vide = bail conclu directement entre les parties',
            ),
            const SectionTitle('Signature'),
            FieldRow(
              children: [
                AppTextField(controller: _signPlace, label: 'Fait à'),
                DateField(
                  label: 'Le',
                  value: _signDate,
                  clearable: true,
                  onChanged: (v) => setState(() => _signDate = v),
                ),
              ],
            ),
            if (_signDate != null &&
                d.lease.startDate.isBefore(_signDate!)) ...[
              help(
                '⚠ La prise d’effet (${Dates.day(d.lease.startDate)}) précède '
                'la signature : corrigez les dates, ou confirmez qu’il s’agit '
                'd’un bail régularisé a posteriori.',
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Bail régularisé a posteriori'),
                subtitle: const Text(
                  'Je confirme une prise d’effet antérieure à la signature.',
                ),
                value: _backdated,
                onChanged: (v) => setState(() => _backdated = v ?? false),
              ),
            ],
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Signature électronique'),
              value: _electronic,
              onChanged: (v) => setState(() => _electronic = v),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.check),
              label: const Text('Enregistrer les clauses'),
            ),
          ],
        ),
      ),
    );
  }
}
