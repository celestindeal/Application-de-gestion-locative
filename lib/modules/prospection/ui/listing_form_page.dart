import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../listing_providers.dart';
import '../listing_service.dart';
import '../logic/listing_import.dart';
import '../logic/listing_reader.dart';
import '../logic/listing_text.dart';
import '../logic/zone.dart';
import '../models/listing.dart';
import '../models/travel_table.dart';
import 'listing_actions.dart';

/// Ajout ou modification d'une annonce : coller un lien et le texte, ou
/// importer la réponse de Claude, puis corriger.
class ListingFormPage extends ConsumerStatefulWidget {
  const ListingFormPage({super.key, this.listingId, this.pasted = ''});
  final String? listingId;

  /// Lien ou texte transmis à l'ouverture (`?texte=`).
  final String pasted;

  @override
  ConsumerState<ListingFormPage> createState() => _ListingFormPageState();
}

class _ListingFormPageState extends ConsumerState<ListingFormPage> {
  final _form = GlobalKey<FormState>();
  final _cityFocus = FocusNode();
  final _fields = {
    for (final k in [
      'url',
      'text',
      'reference',
      'city',
      'postalCode',
      'address',
      'notes',
      'heating',
      ..._money,
      ..._decimals,
      ..._integers,
    ])
      k: TextEditingController(),
  };
  static const _money = [
    'priceCents',
    'feesCents',
    'propertyTaxCents',
    'currentRentCents',
  ];
  static const _decimals = ['livingArea', 'landArea'];
  static const _integers = ['rooms', 'levels', 'year', 'existingUnits'];
  static const _classes = {
    '': 'Inconnu',
    'A': 'A',
    'B': 'B',
    'C': 'C',
    'D': 'D',
    'E': 'E',
    'F': 'F',
    'G': 'G',
  };

  /// Fiche de départ : ce qui en diffère a été saisi à la main.
  late Listing _base;
  ListingType _type = ListingType.inconnu;
  ListingCondition _condition = ListingCondition.inconnu;
  String _dpe = '', _ges = '', _feesPaidBy = '';
  bool? _coOwnership;
  bool _loading = true;
  bool _saving = false;

  bool get _isEdit => widget.listingId != null;
  TextEditingController _c(String key) => _fields[key]!;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final existing = _isEdit
        ? await ref.read(listingRepositoryProvider).getById(widget.listingId!)
        : null;
    if (!mounted) return;
    _fill(existing ?? Listing(id: const Uuid().v4()));
    if (widget.pasted.isNotEmpty) {
      _paste(widget.pasted);
      _fill(_read());
    }
    setState(() => _loading = false);
  }

  /// Remplit les champs à partir d'une fiche.
  void _fill(Listing l) {
    _base = l;
    final s = l.sources.firstOrNull;
    _c('url').text = s?.url ?? '';
    _c('text').text = s?.text ?? '';
    _c('reference').text = s?.reference ?? '';
    for (final k in ['city', 'postalCode', 'address', 'notes', 'heating']) {
      _c(k).text = l.toJson()[k] as String;
    }
    for (final k in _money) {
      final v = l.valueOf(k) as int?;
      _c(k).text = v == null ? '' : Money.toInput(v);
    }
    for (final k in _decimals) {
      final v = l.valueOf(k) as double?;
      _c(k).text = v == null ? '' : Pct.toInput(v);
    }
    for (final k in _integers) {
      _c(k).text = '${l.valueOf(k) ?? ''}';
    }
    _type = l.type;
    _condition = l.condition;
    _dpe = l.dpe;
    _ges = l.ges;
    _feesPaidBy = l.feesPaidBy;
    _coOwnership = l.coOwnership;
  }

  /// Fiche telle que saisie. Un champ vide est inconnu, jamais 0.
  Listing _collect() {
    int? positive(int? v) => v == null || v <= 0 ? null : v;
    final now = DateTime.now();
    final values = <String, Object?>{
      'type': _type.name,
      'condition': _condition.code,
      'dpe': _dpe,
      'ges': _ges,
      'feesPaidBy': _feesPaidBy,
      'coOwnership': _coOwnership,
      for (final k in ['city', 'postalCode', 'address', 'notes', 'heating'])
        k: _c(k).text.trim(),
      for (final k in _money) k: positive(Money.parse(_c(k).text)),
      for (final k in _decimals)
        k: switch (Pct.parse(_c(k).text)) {
          final v? when v > 0 => v,
          _ => null,
        },
      for (final k in _integers)
        k: k == 'existingUnits'
            ? int.tryParse(_c(k).text.trim())
            : positive(int.tryParse(_c(k).text.trim())),
    };
    final before = _base.toJson()..['priceCents'] = _base.priceCents;
    final changed = {
      for (final e in values.entries)
        if (before[e.key] != e.value) e.key: e.value,
    };
    final url = _c('url').text.trim();
    final text = withoutContacts(_c('text').text.trim());
    final reference = _c('reference').text.trim();
    final sources = List.of(_base.sources);
    if (url.isNotEmpty || text.isNotEmpty || reference.isNotEmpty) {
      final s =
          sources.firstOrNull ?? ListingSource(firstSeen: now, lastSeen: now);
      final updated = s.copyWith(
        url: url,
        site: siteOf(url),
        text: text,
        reference: reference,
        lastSeen: now,
      );
      sources.isEmpty ? sources.add(updated) : sources[0] = updated;
    } else if (sources.isNotEmpty) {
      sources.removeAt(0);
    }
    return _base
        .withValues(changed, origin: ValueOrigin.utilisateur, now: now)
        .withValues({
          'sources': [for (final s in sources) s.toJson()],
        }, now: now);
  }

  /// Répartit un texte collé entre le lien et l'annonce.
  void _paste(String pasted) {
    final p = splitPasted(pasted);
    if (p.url.isNotEmpty) _c('url').text = p.url;
    if (p.text.isNotEmpty) _c('text').text = p.text;
  }

  Future<void> _pasteClipboard() async {
    String? text;
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    } catch (_) {
      // Lecture refusée par le navigateur.
    }
    if (!mounted) return;
    if ((text ?? '').trim().isEmpty) {
      showMessage(
        context,
        'Rien à coller, ou accès refusé : collez dans les champs.',
      );
      return;
    }
    _paste(text!);
    await _refill(_read());
  }

  /// Fiche saisie, complétée par ce que dit son texte.
  Listing _read() => withReading(
    _collect(),
    dictionary: ref.read(studySettingsProvider).value?.dictionary ?? const {},
    communes: ref.read(zoneProvider).table?.communes ?? const [],
  );

  Future<void> _readText() async {
    final before = _collect(), after = _read();
    final found = after
        .toJson()
        .entries
        .where(
          (e) =>
              e.key != 'updatedAt' &&
              e.key != 'origins' &&
              '${e.value}' != '${before.toJson()[e.key]}',
        )
        .map((e) => listingFieldLabels[e.key]?.toLowerCase())
        .nonNulls;
    await _refill(after);
    if (!mounted) return;
    showMessage(
      context,
      found.isEmpty
          ? 'Rien de nouveau dans le texte'
          : 'Lu : ${found.join(', ')}',
    );
  }

  Future<void> _refill(Listing l) async {
    setState(() {
      _loading = true;
      _fill(l);
    });
    // Les listes déroulantes ne relisent leur valeur qu'à la création.
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _import() async {
    final updated = await importListingJson(context, _collect());
    if (updated == null || !mounted) return;
    await _refill(updated);
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final store = ref.read(listingStoreProvider);
      final l = _collect();
      final twin = l.url.isEmpty
          ? null
          : await store.withLink(l.url, except: l.id);
      if (!mounted) return;
      if (twin != null) {
        final open = await confirmDialog(
          context,
          title: 'Annonce déjà enregistrée',
          message: '« ${twin.title} » a le même lien. L’ouvrir ?',
          confirmLabel: 'Ouvrir la fiche',
        );
        if (open && mounted) context.go(listingPath(twin.id));
        return;
      }
      await store.save(l);
      // Le trajet exact arrive ensuite : une panne ne bloque pas l'ajout.
      unawaited(store.refresh(l.id));
      if (!mounted) return;
      showMessage(context, _isEdit ? 'Annonce mise à jour' : 'Annonce ajoutée');
      context.go(listingPath(l.id));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _cityFocus.dispose();
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _number(String key, String label, {String? unit}) => AppTextField(
    controller: _c(key),
    label: label,
    suffixText: unit,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9,. ]'))],
    validator: (v) => (v ?? '').trim().isEmpty || Pct.parse(v) != null
        ? null
        : 'Nombre invalide',
  );

  Widget _integer(String key, String label) => AppTextField(
    controller: _c(key),
    label: label,
    keyboardType: TextInputType.number,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
  );

  Widget _city(Zone zone) => RawAutocomplete<CommuneTravel>(
    textEditingController: _c('city'),
    focusNode: _cityFocus,
    displayStringForOption: (c) => c.name,
    optionsBuilder: (v) {
      final q = normalizeCity(v.text);
      if (q.length < 2) return const [];
      return (zone.table?.communes ?? const <CommuneTravel>[])
          .where((c) => normalizeCity(c.name).contains(q))
          .take(6);
    },
    onSelected: (c) {
      if (!c.postalCodes.contains(_c('postalCode').text.trim())) {
        _c('postalCode').text = c.postalCodes.length == 1
            ? c.postalCodes.first
            : '';
      }
    },
    fieldViewBuilder: (_, controller, focus, submit) => AppField(
      label: 'Commune',
      child: TextFormField(
        controller: controller,
        focusNode: focus,
        onFieldSubmitted: (_) => submit(),
      ),
    ),
    optionsViewBuilder: (context, select, options) => Align(
      alignment: Alignment.topLeft,
      child: Material(
        elevation: 8,
        shadowColor: context.colors.shadow,
        borderRadius: BorderRadius.circular(AppSize.radiusLarge),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: AppSize.reading - AppSpace.section * 3,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final c in options)
                AppListRow(
                  title: c.name,
                  subtitle: [
                    if (c.postalCodes.length == 1) c.postalCodes.first,
                    if (zone.correctedMinutes(c) case final m?)
                      '${m.ceil()} min',
                  ].join(' · '),
                  onTap: () => select(c),
                ),
            ],
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => PageScaffold(
    title: _isEdit ? 'Modifier l’annonce' : 'Nouvelle annonce',
    breadcrumbs: const [('Prospection', '/prospection')],
    actions: [
      FilledButton(
        onPressed: _loading || _saving ? null : _save,
        child: const Text('Enregistrer'),
      ),
    ],
    body: _loading
        ? const AppLoading()
        : Form(
            key: _form,
            child: PageContent(
              top: AppSpace.s,
              maxWidth: AppTokens.formWidth,
              children: _children(ref.watch(zoneProvider)),
            ),
          ),
  );

  List<Widget> _children(Zone zone) => [
    Wrap(
      spacing: AppSpace.s,
      runSpacing: AppSpace.s,
      children: [
        OutlinedButton.icon(
          onPressed: _pasteClipboard,
          icon: const Icon(AppIcons.paste),
          label: const Text('Coller'),
        ),
        OutlinedButton.icon(
          onPressed: () => copyClaudeRequest(
            context,
            url: _c('url').text.trim(),
            text: _c('text').text.trim(),
          ),
          icon: const Icon(AppIcons.copy),
          label: const Text('Copier la demande pour Claude'),
        ),
        OutlinedButton.icon(
          onPressed: _import,
          icon: const Icon(AppIcons.upload),
          label: const Text('Importer sa réponse'),
        ),
      ],
    ),
    const SizedBox(height: AppSpace.s),
    AppTextField(
      controller: _c('url'),
      label: 'Lien de l’annonce',
      hint: 'https://',
      keyboardType: TextInputType.url,
      validator: (v) => (v ?? '').trim().isEmpty || webLink(v!) != null
          ? null
          : 'Lien invalide',
    ),
    AppTextField(
      controller: _c('text'),
      label: 'Texte de l’annonce',
      hint: 'Collez ici toute la description',
      maxLines: 8,
      helper:
          'L’application n’ouvre jamais le site. Les téléphones et e-mails '
          'sont retirés à l’enregistrement.',
    ),
    Align(
      alignment: Alignment.centerLeft,
      child: OutlinedButton.icon(
        onPressed: _readText,
        icon: const Icon(AppIcons.search),
        label: const Text('Lire le texte'),
      ),
    ),
    const SectionTitle('Le bien'),
    FieldRow(
      children: [
        AppDropdown<ListingType>(
          label: 'Type',
          value: _type,
          items: {for (final t in ListingType.values) t: t.label},
          onChanged: (v) => _type = v!,
        ),
        AppDropdown<ListingCondition>(
          label: 'État',
          value: _condition,
          items: {for (final c in ListingCondition.values) c: c.label},
          onChanged: (v) => _condition = v!,
        ),
      ],
    ),
    FieldRow(
      children: [
        _city(zone),
        AppTextField(
          controller: _c('postalCode'),
          label: 'Code postal',
          keyboardType: TextInputType.number,
        ),
      ],
    ),
    AppTextField(
      controller: _c('address'),
      label: 'Adresse, si elle est connue',
      helper: 'Avec une adresse, le trajet est calculé jusqu’au bien.',
    ),
    FieldRow(
      children: [
        MoneyField(controller: _c('priceCents'), label: 'Prix affiché'),
        _number('livingArea', 'Surface habitable', unit: 'm²'),
        _number('landArea', 'Terrain', unit: 'm²'),
      ],
    ),
    FieldRow(
      children: [
        _integer('rooms', 'Pièces'),
        _integer('levels', 'Niveaux'),
        _integer('year', 'Année de construction'),
      ],
    ),
    FieldRow(
      children: [
        AppDropdown<String>(
          label: 'DPE',
          value: _dpe,
          items: {..._classes, if (!_classes.containsKey(_dpe)) _dpe: _dpe},
          onChanged: (v) => _dpe = v!,
        ),
        AppDropdown<String>(
          label: 'GES',
          value: _ges,
          items: {..._classes, if (!_classes.containsKey(_ges)) _ges: _ges},
          onChanged: (v) => _ges = v!,
        ),
        AppTextField(controller: _c('heating'), label: 'Chauffage'),
      ],
    ),
    const SectionTitle('Location et frais'),
    FieldRow(
      children: [
        _integer('existingUnits', 'Logements existants'),
        MoneyField(
          controller: _c('currentRentCents'),
          label: 'Loyers actuels par mois',
        ),
      ],
    ),
    FieldRow(
      children: [
        MoneyField(
          controller: _c('propertyTaxCents'),
          label: 'Taxe foncière par an',
        ),
        AppDropdown<bool?>(
          label: 'Copropriété',
          value: _coOwnership,
          items: const {null: 'Inconnu', true: 'Oui', false: 'Non'},
          onChanged: (v) => _coOwnership = v,
        ),
      ],
    ),
    FieldRow(
      children: [
        MoneyField(controller: _c('feesCents'), label: 'Honoraires d’agence'),
        AppDropdown<String>(
          label: 'À la charge',
          value: _feesPaidBy,
          items: const {
            '': 'Inconnu',
            'vendeur': 'Du vendeur',
            'acquereur': 'De l’acquéreur',
          },
          onChanged: (v) => _feesPaidBy = v!,
        ),
      ],
    ),
    AppTextField(controller: _c('reference'), label: 'Référence de l’annonce'),
    AppTextField(controller: _c('notes'), label: 'Notes', maxLines: 4),
  ];
}
