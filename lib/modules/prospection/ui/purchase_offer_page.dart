import 'package:flutter/material.dart' hide Simulation;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../annuaire/annuaire_providers.dart';
import '../../location/lease_document/lease_document.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/models/property.dart';
import '../../societes/models/company.dart';
import '../../societes/societes_providers.dart';
import '../models/opportunity.dart';
import '../models/purchase_offer.dart';
import '../offer/offer_text.dart';
import '../project_service.dart';

enum _Output { view, pdf, rtf }

/// Rédaction d'une offre d'achat pour un projet : quelques champs
/// pré-remplis (prix, financement d'après la dernière simulation,
/// destinataire d'après le contact de la piste), puis PDF.
///
/// Les termes sont enregistrés sur la piste à chaque génération : l'offre
/// se rouvre telle quelle pour être ajustée (contre-proposition…).
class PurchaseOfferPage extends ConsumerStatefulWidget {
  const PurchaseOfferPage({super.key, required this.buildingId});
  final String buildingId;

  @override
  ConsumerState<PurchaseOfferPage> createState() => _PurchaseOfferPageState();
}

class _PurchaseOfferPageState extends ConsumerState<PurchaseOfferPage> {
  final _form = GlobalKey<FormState>();
  final _price = TextEditingController();
  final _fees = TextEditingController();
  final _loan = TextEditingController();
  final _down = TextEditingController();
  final _years = TextEditingController();
  final _rate = TextEditingController();
  final _delay = TextEditingController();
  final _recipient = TextEditingController();
  final _notary = TextEditingController();
  final _place = TextEditingController();
  final _terms = TextEditingController();
  final _newCondition = TextEditingController();

  bool _loading = true;
  Building? _building;
  Opportunity? _opportunity;
  List<Property> _lots = const [];

  String? _buyerId;
  bool _substitution = true;
  AgencyFeesPayer _payer = AgencyFeesPayer.seller;
  OfferFinancing _financing = OfferFinancing.loan;
  List<String> _conditions = [];
  DateTime _date = DateUtils.dateOnly(DateTime.now());
  DateTime? _validUntil;
  DateTime? _compromisBy;
  DateTime? _deedBy;
  bool _advance = true;

  List<TextEditingController> get _controllers => [
    _price,
    _fees,
    _loan,
    _down,
    _years,
    _rate,
    _delay,
    _recipient,
    _notary,
    _place,
    _terms,
    _newCondition,
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final store = ref.read(projectStoreProvider);
    final b = await store.buildings.getById(widget.buildingId);
    final o = await store.opportunityOf(widget.buildingId);
    final lots = (await store.lots.getAll())
        .where((l) => l.buildingId == widget.buildingId)
        .toList();
    final companies = await ref.read(companyRepositoryProvider).getAll();
    final sims =
        (await store.simulations.getAll())
            .where((s) => s.buildingId == widget.buildingId)
            .toList()
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final acquisition = await store.acquisitionOf(widget.buildingId);
    final contact = o?.contactId == null
        ? null
        : await ref.read(contactRepositoryProvider).getById(o!.contactId!);

    String m(int? c) => c == null ? '' : Money.toInput(c);
    final saved = o?.offer;
    if (saved != null) {
      _price.text = m(saved.priceCents);
      _payer = saved.agencyFeesPayer;
      _fees.text = m(saved.agencyFeesCents);
      _financing = saved.financing;
      _loan.text = m(saved.loanCents);
      _down.text = m(saved.downPaymentCents);
      _years.text = saved.loanYears?.toString() ?? '';
      _rate.text = saved.loanRatePct == null
          ? ''
          : Pct.toInput(saved.loanRatePct!);
      _delay.text = '${saved.loanDelayDays}';
      _conditions = [...saved.conditions];
      _terms.text = saved.otherTerms;
      _validUntil = saved.validUntil;
      _compromisBy = saved.compromisBy;
      _deedBy = saved.deedBy;
      _notary.text = saved.notary;
      _recipient.text = saved.recipient;
      _place.text = saved.place;
      _substitution = saved.substitution;
      _buyerId = saved.buyerCompanyId;
      // Nouvelle version de l'offre : datée du jour, validité décalée
      // d'autant si elle était passée.
      if (_validUntil != null && _validUntil!.isBefore(_date)) {
        _validUntil = DateTime(_date.year, _date.month, _date.day + 7);
      }
    } else {
      final sim = sims.firstOrNull?.inputs;
      _price.text = m(o?.offerPriceCents ?? o?.askingPriceCents);
      _delay.text = '60';
      if (sim != null) {
        _loan.text = m(sim.loanCents == 0 ? null : sim.loanCents);
        _down.text = m(sim.downPaymentCents == 0 ? null : sim.downPaymentCents);
        _years.text = sim.loanYears == 0 ? '' : '${sim.loanYears}';
        _rate.text = sim.loanRatePct == 0 ? '' : Pct.toInput(sim.loanRatePct);
        if (sim.loanCents == 0) _financing = OfferFinancing.cash;
      }
      _validUntil = DateTime(_date.year, _date.month, _date.day + 7);
      _notary.text = acquisition?.notary ?? '';
      _recipient.text = [
        if (contact != null) ...[
          contact.displayName,
          if (contact.address.isNotEmpty) contact.address,
        ] else if (o != null && o.contactName.isNotEmpty)
          o.contactName,
      ].join('\n');
    }
    _buyerId ??= (b?.hasCompany ?? false) ? b!.companyId : null;
    if (_buyerId != null && !companies.any((c) => c.id == _buyerId)) {
      _buyerId = null;
    }
    final buyer = companies.where((c) => c.id == _buyerId).firstOrNull;
    if (_place.text.isEmpty) _place.text = buyer?.city ?? '';
    for (final c in _controllers) {
      c.addListener(_changed);
    }
    if (!mounted) return;
    setState(() {
      _building = b;
      _opportunity = o;
      _lots = lots;
      _advance = o != null && o.status.index < OpportunityStatus.offre.index;
      _loading = false;
    });
  }

  void _changed() => setState(() {});

  /// Sociétés, à jour (une société créée depuis la page y apparaît).
  List<Company> get _companies =>
      ref.read(companiesProvider).value ?? const <Company>[];

  Company? get _buyer => _companies.where((c) => c.id == _buyerId).firstOrNull;

  PurchaseOffer _offer() => PurchaseOffer(
    date: _date,
    priceCents: Money.parse(_price.text) ?? 0,
    agencyFeesPayer: _payer,
    agencyFeesCents: _payer == AgencyFeesPayer.none
        ? null
        : Money.parse(_fees.text),
    financing: _financing,
    loanCents: Money.parse(_loan.text),
    loanYears: int.tryParse(_years.text.trim()),
    loanRatePct: Pct.parse(_rate.text),
    downPaymentCents: Money.parse(_down.text),
    loanDelayDays: int.tryParse(_delay.text.trim()) ?? 60,
    conditions: _conditions,
    otherTerms: _terms.text.trim(),
    validUntil: _validUntil,
    compromisBy: _compromisBy,
    deedBy: _deedBy,
    notary: _notary.text.trim(),
    recipient: _recipient.text.trim(),
    place: _place.text.trim(),
    substitution: _substitution,
    buyerCompanyId: _buyerId,
  );

  OfferDocData? _data() {
    final b = _building, o = _opportunity;
    if (b == null || o == null) return null;
    return OfferDocData(
      offer: _offer(),
      opportunity: o,
      building: b,
      lots: _lots,
      buyer: _buyer,
    );
  }

  /// Ouvre ou télécharge le document, puis enregistre l'offre sur la piste.
  /// Synchrone jusqu'à l'ouverture de l'onglet (bloqueur de popups).
  void _generate(_Output output) {
    final d = _data();
    if (d == null || !_form.currentState!.validate()) return;
    final blockers = offerBlockers(d);
    if (blockers.isNotEmpty) {
      showMessage(context, blockers.first, error: true);
      return;
    }
    final doc = purchaseOfferDocFile(d);
    switch (output) {
      case _Output.view:
        LeaseDocActions.viewPdf(doc);
      case _Output.pdf:
        LeaseDocActions.downloadPdf(context, doc, d.fileStem);
      case _Output.rtf:
        LeaseDocActions.downloadRtf(context, doc, d.fileStem);
    }
    _record(d.offer);
  }

  Future<void> _record(
    PurchaseOffer offer, {
    bool notify = false,
    bool? advance,
  }) async {
    final o = _opportunity;
    if (o == null) return;
    final moved = advance ?? _advance;
    final saved = await ref
        .read(projectStoreProvider)
        .recordOffer(o, offer, advance: moved);
    if (!mounted) return;
    setState(() {
      _opportunity = saved;
      if (moved) _advance = false;
    });
    if (notify) showMessage(context, 'Offre enregistrée sur la piste');
  }

  /// Ouvre la fiche société de l'acquéreur (ou en crée une), après avoir
  /// gardé la saisie en brouillon sur la piste.
  Future<void> _openCompany(String path) async {
    await _record(_offer(), advance: false);
    if (mounted) context.go(path);
  }

  void _addCondition() {
    final t = _newCondition.text.trim();
    if (t.isEmpty) return;
    setState(() {
      if (!_conditions.contains(t)) _conditions = [..._conditions, t];
      _newCondition.clear();
    });
  }

  void _toggleCondition(String c, bool on) => setState(
    () => _conditions = on
        ? [..._conditions, c]
        : _conditions.where((x) => x != c).toList(),
  );

  void _addTerm(String t) {
    final current = _terms.text.trim();
    if (current.contains(t)) return;
    _terms.text = current.isEmpty ? t : '$current\n$t';
  }

  void _setValidity(int days) => setState(
    () => _validUntil = DateTime(_date.year, _date.month, _date.day + days),
  );

  @override
  Widget build(BuildContext context) {
    ref.watch(companiesProvider);
    final b = _building;
    final o = _opportunity;
    return PageScaffold(
      title: 'Offre d’achat',
      breadcrumbs: [
        ('Prospection', '/prospection'),
        if (b != null) (b.name, '/prospection/projets/${b.id}'),
      ],
      maxWidth: AppTokens.formWidth,
      actions: [
        if (o != null)
          TextButton(
            onPressed: () {
              if (_form.currentState!.validate()) {
                _record(_offer(), notify: true);
              }
            },
            child: const Text('Enregistrer'),
          ),
      ],
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : b == null || o == null
          ? const EmptyState(
              icon: Icons.search_off,
              title: 'Projet introuvable',
              message: 'Il a peut-être été supprimé.',
            )
          : Form(key: _form, child: _body(context, b, o)),
    );
  }

  Widget _body(BuildContext context, Building b, Opportunity o) {
    final theme = Theme.of(context);
    final d = _data()!;
    final blockers = offerBlockers(d);
    final warnings = offerWarnings(d);
    final price = Money.parse(_price.text);
    final asking = o.askingPriceCents;
    final intField = [FilteringTextInputFormatter.digitsOnly];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
      children: [
        Text(
          d.address.isEmpty ? b.name : d.address,
          style: theme.textTheme.titleMedium,
        ),
        if (o.offer != null)
          Text(
            'Dernière offre enregistrée : ${Money.format(o.offer!.priceCents)}'
            ' le ${Dates.day(o.offer!.date)}',
            style: theme.textTheme.bodySmall,
          ),

        const SectionTitle('Acquéreur'),
        AppDropdown<String?>(
          label: 'Acquéreur *',
          value: _buyerId,
          items: {
            null: 'À choisir',
            for (final c in _companies)
              c.id: c.isPersonal
                  ? 'En nom propre${c.managerName.isEmpty ? '' : ' (${c.managerName})'}'
                  : c.name,
          },
          onChanged: (v) => setState(() {
            _buyerId = v;
            final c = _buyer;
            if (_place.text.trim().isEmpty && c != null) _place.text = c.city;
          }),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: _companies.isEmpty
              ? TextButton.icon(
                  onPressed: () => _openCompany('/societes/nouvelle'),
                  icon: const Icon(Icons.add_business_outlined),
                  label: const Text(
                    'Aucune société enregistrée : en créer une',
                  ),
                )
              : _buyer != null && warnings.any(_isBuyerIssue)
              ? TextButton.icon(
                  onPressed: () => _openCompany('/societes/${_buyer!.id}'),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Compléter la fiche de l’acquéreur'),
                )
              : const SizedBox.shrink(),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _substitution,
          onChanged: (v) => setState(() => _substitution = v),
          title: const Text('Faculté de substitution'),
          subtitle: const Text(
            'Permet de faire signer le compromis par une autre structure '
            '(SCI à créer…).',
          ),
        ),
        AppTextField(
          controller: _recipient,
          label: 'Destinataire (vendeur ou agence)',
          hint: 'Nom, adresse',
          maxLines: 3,
        ),

        const SectionTitle('Prix'),
        MoneyField(controller: _price, label: 'Prix proposé', required: true),
        if (asking != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              'Prix affiché : ${Money.format(asking)}'
              '${price == null || asking == 0 ? '' : ' · négociation ${Pct.ratio(price / asking - 1)}'}',
              style: theme.textTheme.bodySmall,
            ),
          ),
        FieldRow(
          children: [
            AppDropdown<AgencyFeesPayer>(
              label: 'Honoraires d’agence à la charge du',
              value: _payer,
              items: {for (final p in AgencyFeesPayer.values) p: p.label},
              onChanged: (v) => setState(() => _payer = v ?? _payer),
            ),
            if (_payer != AgencyFeesPayer.none)
              MoneyField(controller: _fees, label: 'Montant des honoraires'),
          ],
        ),

        const SectionTitle('Financement'),
        AppDropdown<OfferFinancing>(
          label: 'Financement',
          value: _financing,
          items: {for (final f in OfferFinancing.values) f: f.label},
          onChanged: (v) => setState(() => _financing = v ?? _financing),
        ),
        if (_financing == OfferFinancing.loan) ...[
          FieldRow(
            children: [
              MoneyField(controller: _loan, label: 'Montant maximal du prêt'),
              MoneyField(controller: _down, label: 'Apport personnel'),
            ],
          ),
          FieldRow(
            children: [
              AppTextField(
                controller: _years,
                label: 'Durée maximale',
                suffixText: 'ans',
                keyboardType: TextInputType.number,
                inputFormatters: intField,
              ),
              AppTextField(
                controller: _rate,
                label: 'Taux maximal (hors assurance)',
                suffixText: '%',
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
              ),
              AppTextField(
                controller: _delay,
                label: 'Délai pour obtenir le prêt',
                suffixText: 'jours',
                keyboardType: TextInputType.number,
                inputFormatters: intField,
              ),
            ],
          ),
        ],

        const SectionTitle('Conditions suspensives'),
        Text(
          '${_financing == OfferFinancing.loan ? 'L’obtention du prêt et l' : 'L'}'
          'es conditions d’usage (préemption, hypothèques, urbanisme) sont '
          'toujours incluses.',
          style: theme.textTheme.bodySmall,
        ),
        for (final c in {...offerConditionSuggestions, ..._conditions})
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            dense: true,
            value: _conditions.contains(c),
            onChanged: (v) => _toggleCondition(c, v ?? false),
            title: Text(c),
          ),
        Row(
          children: [
            Expanded(
              child: AppTextField(
                controller: _newCondition,
                label: 'Autre condition suspensive',
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              tooltip: 'Ajouter',
              onPressed: _newCondition.text.trim().isEmpty
                  ? null
                  : _addCondition,
              icon: const Icon(Icons.add),
            ),
          ],
        ),

        const SectionTitle('Clauses particulières'),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final (label, text) in [
              ('Vendu libre', offerTermSuggestions[0]),
              ('Vendu loué', offerTermSuggestions[1]),
              ('Mobilier inclus', offerTermSuggestions[2]),
            ])
              ActionChip(
                avatar: const Icon(Icons.add, size: 16),
                label: Text(label),
                onPressed: () => _addTerm(text),
              ),
          ],
        ),
        AppTextField(
          controller: _terms,
          label: 'Clauses (une par ligne)',
          maxLines: 4,
        ),

        const SectionTitle('Délais'),
        FieldRow(
          children: [
            DateField(
              label: 'Offre valable jusqu’au',
              value: _validUntil,
              required: true,
              onChanged: (v) => setState(() => _validUntil = v),
            ),
            Wrap(
              spacing: 8,
              children: [
                for (final days in [3, 7, 10])
                  ChoiceChip(
                    label: Text('$days jours'),
                    selected:
                        _validUntil ==
                        DateTime(_date.year, _date.month, _date.day + days),
                    onSelected: (_) => _setValidity(days),
                  ),
              ],
            ),
          ],
        ),
        FieldRow(
          children: [
            DateField(
              label: 'Compromis signé au plus tard le',
              value: _compromisBy,
              clearable: true,
              onChanged: (v) => setState(() => _compromisBy = v),
            ),
            DateField(
              label: 'Acte authentique au plus tard le',
              value: _deedBy,
              clearable: true,
              onChanged: (v) => setState(() => _deedBy = v),
            ),
          ],
        ),
        AppTextField(
          controller: _notary,
          label: 'Notaire de l’acquéreur',
          hint: 'Maître …, notaire à …',
        ),

        const SectionTitle('Signature'),
        FieldRow(
          children: [
            AppTextField(controller: _place, label: 'Fait à'),
            DateField(
              label: 'Le',
              value: _date,
              onChanged: (v) => setState(() => _date = v ?? _date),
            ),
          ],
        ),
        if (o.status.index < OpportunityStatus.offre.index)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _advance,
            onChanged: (v) => setState(() => _advance = v ?? false),
            title: const Text('Passer la piste à l’étape « Offre »'),
          ),

        const SizedBox(height: 12),
        for (final t in blockers) _Issue(t, blocking: true),
        for (final t in warnings) _Issue(t),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: blockers.isEmpty
                  ? () => _generate(_Output.view)
                  : null,
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('Générer l’offre (PDF)'),
            ),
            OutlinedButton.icon(
              onPressed: blockers.isEmpty ? () => _generate(_Output.pdf) : null,
              icon: const Icon(Icons.download_outlined),
              label: const Text('Télécharger'),
            ),
            OutlinedButton.icon(
              onPressed: blockers.isEmpty ? () => _generate(_Output.rtf) : null,
              icon: const Icon(Icons.edit_document),
              label: const Text('Version modifiable (Word)'),
            ),
          ],
        ),
      ],
    );
  }
}

/// Avertissement portant sur la fiche de l'acquéreur.
bool _isBuyerIssue(String w) =>
    w.contains('adresse') || w.contains('siège') || w.contains('gérant');

class _Issue extends StatelessWidget {
  const _Issue(this.text, {this.blocking = false});
  final String text;
  final bool blocking;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            blocking ? Icons.block : Icons.warning_amber_rounded,
            size: 18,
            color: blocking ? scheme.error : Colors.orange.shade800,
          ),
          const SizedBox(width: 6),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}
