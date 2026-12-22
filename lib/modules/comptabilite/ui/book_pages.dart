import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../../domain/compta/accounts.dart';
import '../../../domain/compta/lmnp_tax.dart';
import '../../depenses/depenses_providers.dart';
import '../../depenses/models/expense_category.dart';
import '../../depenses/ui/expenses_page.dart' show ReasonDialog;
import '../../financement/financement_providers.dart';
import '../../financement/models/loan.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../../societes/models/company.dart';
import '../../societes/societes_providers.dart';
import '../comptabilite_providers.dart';
import '../logic/opening_import.dart';
import '../models/accounting_book.dart';

List<Crumb> _crumbs(String id) => [('Comptabilité', '/comptabilite/$id')];

/// Réglages de la comptabilité d'une entité.
class BookSettingsPage extends ConsumerStatefulWidget {
  const BookSettingsPage({super.key, required this.companyId});
  final String companyId;

  @override
  ConsumerState<BookSettingsPage> createState() => _BookSettingsPageState();
}

class _BookSettingsPageState extends ConsumerState<BookSettingsPage> {
  final _form = GlobalKey<FormState>();
  final _owner = TextEditingController();
  final _household = TextEditingController();
  List<TaxStock> _deferred = const [];
  List<TaxStock> _deficits = const [];
  List<Partner> _partners = const [];
  bool? _paidUp;
  Map<String, String> _exemptions = const {};
  Company? _company;
  AccountingBook? _book;
  TreasuryMode _treasury = TreasuryMode.exploitant108;
  AcquisitionFees? _fees;
  DateTime _start = DateTime(DateTime.now().year);
  bool _started = false;
  bool _loading = true;

  /// Frais d'achat déjà saisis, pour montrer l'effet du choix.
  int _feesCents = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final expenses = await ref.read(expenseRepositoryProvider).getAll();
    final c = await ref
        .read(companyRepositoryProvider)
        .getById(widget.companyId);
    final b = await ref.read(bookRepositoryProvider).getById(widget.companyId);
    final entries = await ref.read(entryRepositoryProvider).getAll();
    if (!mounted) return;
    setState(() {
      _company = c;
      _book = b;
      _owner.text = b?.ownerName ?? c?.managerName ?? '';
      _household.text = b?.household ?? '';
      _deferred = b?.deferred ?? const [];
      _deficits = b?.deficits ?? const [];
      _partners = b?.partners ?? const [];
      _paidUp = b?.capitalPaidUp;
      _exemptions = b?.rentTaxExemptions ?? const {};
      _treasury = b?.treasury ?? _treasury;
      _fees = b?.acquisitionFees;
      _start = b?.startDate ?? _start;
      _started = entries.any((e) => e.companyId == widget.companyId);
      _feesCents = [
        for (final e in expenses)
          if (e.companyId == widget.companyId &&
              !e.isCancelled &&
              !e.effectiveDate.isBefore(_start))
            for (final l in e.lines)
              if ((l.category?.acquisition ?? false) &&
                  l.category!.nature == ExpenseNature.charge)
                l.amountCents,
      ].fold(0, (t, x) => t + x);
      _loading = false;
    });
  }

  @override
  void dispose() {
    _owner.dispose();
    _household.dispose();
    super.dispose();
  }

  Future<void> _save(BookRegime regime) async {
    if (!_form.currentState!.validate()) return;
    final sci = regime == BookRegime.sciIs;
    await ref
        .read(bookRepositoryProvider)
        .save(
          AccountingBook(
            id: widget.companyId,
            regime: regime,
            treasury: sci ? TreasuryMode.banque512 : _treasury,
            startDate: _start,
            ownerName: sci ? '' : _owner.text.trim(),
            acquisitionFees: _fees,
            openingDone: _book?.openingDone ?? false,
            opening: _book?.opening ?? const [],
            household: sci ? '' : _household.text.trim(),
            deferred: sci ? const [] : _deferred,
            deficits: _deficits,
            partners: sci ? _partners : const [],
            capitalPaidUp: sci ? _paidUp : null,
            rentTaxExemptions: sci ? _exemptions : const {},
            createdAt: _book?.createdAt,
          ),
        );
    if (!mounted) return;
    context.go(
      _book == null
          ? '/comptabilite/${widget.companyId}/ouverture'
          : '/comptabilite/${widget.companyId}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final regime = _company == null
        ? null
        : BookRegime.forCompany(_company!.kind);
    final sci = regime == BookRegime.sciIs;
    return PageScaffold(
      title: 'Réglages de la comptabilité',
      breadcrumbs: _crumbs(widget.companyId),
      primary: regime == null
          ? null
          : FilledButton(
              onPressed: () => _save(regime),
              child: Text(_book == null ? 'Continuer' : 'Enregistrer'),
            ),
      body: _loading
          ? const AppLoading()
          : regime == null
          ? const EmptyState(
              icon: AppIcons.blocked,
              title: 'Régime non géré',
              message:
                  "La comptabilité couvre le LMNP au réel et la SCI à l'IS.",
            )
          : Form(
              key: _form,
              child: PageContent(
                top: AppSpace.s,
                maxWidth: AppTokens.formWidth,
                children: [
                  InfoRow('Entité', _company!.name),
                  InfoRow('Régime', regime.label),
                  const SizedBox(height: AppSpace.m),
                  if (_started)
                    const AppHint(
                      'Des écritures sont validées : la date de début et les '
                      "frais d'achat ne changent plus.",
                    ),
                  DateField(
                    label: "Tenue dans l'application à partir du",
                    value: _start,
                    required: true,
                    onChanged: (d) {
                      if (!_started && d != null) setState(() => _start = d);
                    },
                  ),
                  if (!sci) ...[
                    AppDropdown<TreasuryMode>(
                      label: "L'argent passe par",
                      value: _treasury,
                      items: {for (final t in TreasuryMode.values) t: t.label},
                      onChanged: (v) => setState(() => _treasury = v!),
                    ),
                    AppTextField(
                      controller: _owner,
                      label: "Nom de l'exploitant",
                      required: true,
                      helper:
                          "Une dépense payée par quelqu'un d'autre devient une "
                          'dette envers cette personne.',
                    ),
                  ],
                  AppDropdown<AcquisitionFees?>(
                    label: "Frais d'achat (notaire, agence, enregistrement)",
                    value: _fees,
                    items: {
                      if (!(_started && _book?.acquisitionFees != null))
                        null: 'À décider',
                      for (final f in AcquisitionFees.values)
                        if (!_started ||
                            _book?.acquisitionFees == null ||
                            f == _book!.acquisitionFees)
                          f: f.label,
                    },
                    onChanged: (v) => setState(() => _fees = v),
                  ),
                  const AppHint(
                    'Choix unique pour tous les achats, à faire valider par un '
                    'comptable (point V7). Passés en charges, ils réduisent le '
                    "résultat l'année de l'achat ; intégrés au bien, ils "
                    "s'amortissent sur sa durée.",
                  ),
                  if (_feesCents > 0 && _fees != null)
                    AppNotice(
                      _fees == AcquisitionFees.charges
                          ? '${Money.format(_feesCents)} de frais déjà saisis : '
                                "ils baissent d'autant le résultat de l'année."
                          : '${Money.format(_feesCents)} de frais déjà saisis : '
                                'ils s\'ajoutent au coût du bien et '
                                "n'entrent dans le résultat que par les "
                                'amortissements.',
                    ),
                  if (sci) ...[
                    const SizedBox(height: AppSpace.m),
                    AppDropdown<bool?>(
                      label: 'Capital entièrement versé',
                      value: _paidUp,
                      items: const {
                        null: 'À renseigner',
                        true: 'Oui',
                        false: 'Non',
                      },
                      onChanged: (v) => setState(() => _paidUp = v),
                    ),
                    const AppHint(
                      "Nécessaire pour le taux réduit d'impôt et pour déduire "
                      'les intérêts des comptes courants.',
                    ),
                    _PartnersField(
                      partners: _partners,
                      onChanged: (v) => setState(() => _partners = v),
                    ),
                    _ExemptionsField(
                      companyId: widget.companyId,
                      exemptions: _exemptions,
                      onChanged: (v) => setState(() => _exemptions = v),
                    ),
                    _StocksField(
                      title: 'Déficits au départ',
                      hint:
                          'Déficits des années passées pas encore utilisés. '
                          'Ils ne se perdent pas.',
                      stocks: _deficits,
                      onChanged: (v) => setState(() => _deficits = v),
                    ),
                  ],
                  if (!sci) ...[
                    const SizedBox(height: AppSpace.m),
                    AppTextField(
                      controller: _household,
                      label: 'Foyer fiscal',
                      helper:
                          'Même nom pour les entités déclarées ensemble : elles '
                          'partagent les seuils. Vide si vous êtes seul.',
                    ),
                    _StocksField(
                      title: 'Amortissements différés au départ',
                      hint:
                          "Ce que l'ancienne liasse a mis de côté, année par "
                          'année.',
                      stocks: _deferred,
                      onChanged: (v) => setState(() => _deferred = v),
                    ),
                    _StocksField(
                      title: 'Déficits meublés au départ',
                      hint: 'Déficits des années passées pas encore utilisés.',
                      stocks: _deficits,
                      onChanged: (v) => setState(() => _deficits = v),
                    ),
                  ],
                ],
              ),
            ),
    );
  }
}

/// Associés et leurs parts.
class _PartnersField extends StatelessWidget {
  const _PartnersField({required this.partners, required this.onChanged});
  final List<Partner> partners;
  final ValueChanged<List<Partner>> onChanged;

  @override
  Widget build(BuildContext context) => AppSection(
    title: 'Associés',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AppHint(
          'Le même nom que dans « payé par » sur les dépenses : il relie '
          "l'associé à son compte courant.",
        ),
        for (final p in partners)
          AppListRow(
            icon: p.isPerson ? AppIcons.person : AppIcons.company,
            title: p.name,
            subtitle: '${p.shares} part${p.shares > 1 ? 's' : ''}',
            trailing: IconButton(
              tooltip: 'Retirer',
              icon: const Icon(AppIcons.delete),
              onPressed: () => onChanged([
                for (final x in partners)
                  if (x != p) x,
              ]),
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            icon: const Icon(AppIcons.add),
            label: const Text('Ajouter un associé'),
            onPressed: () async {
              final p = await showDialog<Partner>(
                context: context,
                builder: (_) => const _PartnerDialog(),
              );
              if (p == null) return;
              onChanged([
                for (final x in partners)
                  if (x.name != p.name) x,
                p,
              ]);
            },
          ),
        ),
      ],
    ),
  );
}

class _PartnerDialog extends StatefulWidget {
  const _PartnerDialog();

  @override
  State<_PartnerDialog> createState() => _PartnerDialogState();
}

class _PartnerDialogState extends State<_PartnerDialog> {
  final _name = TextEditingController();
  final _shares = TextEditingController();
  bool _person = true;

  @override
  void dispose() {
    _name.dispose();
    _shares.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shares = int.tryParse(_shares.text.trim()) ?? 0;
    return AlertDialog(
      title: const Text('Associé'),
      content: SizedBox(
        width: AppSize.reading,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppTextField(
              controller: _name,
              label: 'Nom',
              onChanged: (_) => setState(() {}),
            ),
            AppTextField(
              controller: _shares,
              label: 'Nombre de parts',
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
            ),
            AppCheck(
              title: 'Personne physique',
              subtitle: 'À décocher pour une autre société.',
              value: _person,
              onChanged: (v) => setState(() => _person = v),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: _name.text.trim().isEmpty || shares <= 0
              ? null
              : () => Navigator.pop(
                  context,
                  Partner(
                    name: _name.text.trim(),
                    shares: shares,
                    isPerson: _person,
                  ),
                ),
          child: const Text('Ajouter'),
        ),
      ],
    );
  }
}

/// Immeubles exonérés de contribution sur les revenus locatifs.
class _ExemptionsField extends ConsumerWidget {
  const _ExemptionsField({
    required this.companyId,
    required this.exemptions,
    required this.onChanged,
  });
  final String companyId;
  final Map<String, String> exemptions;
  final ValueChanged<Map<String, String>> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final buildings = [
      for (final b in ref.watch(buildingsProvider).value ?? const <Building>[])
        if (b.companyId == companyId && !b.isProject) b,
    ];
    return AppSection(
      title: 'Contribution sur les revenus locatifs',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppHint(
            "Due pour les logements anciens, d'après l'année de construction. "
            'Une rénovation proche d’une reconstruction peut en dispenser : à '
            'faire valider (point V8), puis à noter ici.',
          ),
          for (final b in buildings)
            AppListRow(
              icon: AppIcons.building,
              title: b.name,
              subtitle: exemptions[b.id] == null
                  ? b.constructionYear == null
                        ? 'Année de construction inconnue'
                        : 'Construit en ${b.constructionYear}'
                  : 'Exonéré : ${exemptions[b.id]}',
              trailing: TextButton(
                onPressed: () async {
                  final next = {...exemptions};
                  if (next.remove(b.id) == null) {
                    final reason = await showDialog<String>(
                      context: context,
                      builder: (_) => ReasonDialog(
                        title: "Motif de l'exonération",
                        label: 'Motif',
                      ),
                    );
                    if (reason == null || reason.isEmpty) return;
                    next[b.id] = reason;
                  }
                  onChanged(next);
                },
                child: Text(exemptions[b.id] == null ? 'Exonérer…' : 'Annuler'),
              ),
            ),
        ],
      ),
    );
  }
}

/// Reports fiscaux par année, modifiables.
class _StocksField extends StatelessWidget {
  const _StocksField({
    required this.title,
    required this.hint,
    required this.stocks,
    required this.onChanged,
  });
  final String title;
  final String hint;
  final List<TaxStock> stocks;
  final ValueChanged<List<TaxStock>> onChanged;

  @override
  Widget build(BuildContext context) => AppSection(
    title: title,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppHint(hint),
        for (final s in stocks)
          AppListRow(
            title: '${s.year}',
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AmountText(Money.format(s.cents)),
                IconButton(
                  tooltip: 'Supprimer',
                  icon: const Icon(AppIcons.delete),
                  onPressed: () => onChanged([
                    for (final x in stocks)
                      if (x != s) x,
                  ]),
                ),
              ],
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            icon: const Icon(AppIcons.add),
            label: const Text('Ajouter une année'),
            onPressed: () async {
              final s = await showDialog<TaxStock>(
                context: context,
                builder: (_) => _StockDialog(title: title),
              );
              if (s == null) return;
              onChanged(
                [
                  for (final x in stocks)
                    if (x.year != s.year) x,
                  s,
                ]..sort((a, b) => a.year - b.year),
              );
            },
          ),
        ),
      ],
    ),
  );
}

class _StockDialog extends StatefulWidget {
  const _StockDialog({required this.title});
  final String title;

  @override
  State<_StockDialog> createState() => _StockDialogState();
}

class _StockDialogState extends State<_StockDialog> {
  final _year = TextEditingController();
  final _amount = TextEditingController();

  @override
  void dispose() {
    _year.dispose();
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final year = int.tryParse(_year.text.trim()) ?? 0;
    final cents = Money.parse(_amount.text) ?? 0;
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: AppSize.reading,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppTextField(
              controller: _year,
              label: "Année d'origine",
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
            ),
            AppTextField(
              controller: _amount,
              label: 'Montant restant',
              suffixText: '€',
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: year < 1990 || year > DateTime.now().year || cents <= 0
              ? null
              : () =>
                    Navigator.pop(context, TaxStock(year: year, cents: cents)),
          child: const Text('Ajouter'),
        ),
      ],
    );
  }
}

/// Soldes de départ : le bilan de clôture précédent.
class OpeningPage extends ConsumerStatefulWidget {
  const OpeningPage({super.key, required this.companyId});
  final String companyId;

  @override
  ConsumerState<OpeningPage> createState() => _OpeningPageState();
}

class _OpeningPageState extends ConsumerState<OpeningPage> {
  AccountingBook? _book;
  List<OpeningLine> _lines = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final b = await ref.read(bookRepositoryProvider).getById(widget.companyId);
    if (!mounted) return;
    setState(() {
      _book = b;
      _lines = b?.opening ?? const [];
      _loading = false;
    });
  }

  Future<void> _edit([OpeningLine? line]) async {
    final result = await showDialog<OpeningLine>(
      context: context,
      builder: (_) => _OpeningLineDialog(
        companyId: widget.companyId,
        sci: _book!.isSci,
        line: line,
      ),
    );
    if (result == null) return;
    setState(
      () => _lines = [
        for (final l in _lines)
          if (l.id == result.id) result else l,
        if (line == null) result,
      ],
    );
  }

  Future<void> _paste() async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => const PasteDialog(
        title: 'Coller le bilan de départ',
        hint:
            'Depuis un tableur : compte, libellé, débit, crédit. Les lignes '
            "s'ajoutent à celles déjà saisies.",
      ),
    );
    if (text == null || !mounted) return;
    final r = parseOpening(text);
    setState(() => _lines = [..._lines, ...r.lines]);
    showMessage(
      context,
      r.unread.isEmpty
          ? '${r.lines.length} ligne(s) ajoutée(s)'
          : 'Non comprises : ${r.unread.join(' / ')}',
      error: r.unread.isNotEmpty,
    );
  }

  Future<void> _save() async {
    if (_lines.isEmpty) {
      final ok = await confirmDialog(
        context,
        title: 'Aucun solde de départ ?',
        message:
            "À choisir seulement si l'activité commence : pas de bien, de prêt "
            'ni de dette avant cette date.',
        confirmLabel: 'Activité nouvelle',
      );
      if (!ok) return;
    }
    final next = _book!.copyWith(opening: _lines);
    final exact = next.openingGap == 0;
    await ref
        .read(bookRepositoryProvider)
        .save(next.copyWith(openingDone: exact));
    if (!mounted) return;
    showMessage(
      context,
      exact
          ? 'Soldes de départ enregistrés'
          : "Enregistrés, mais pas repris tant que l'écart n'est pas nul",
      error: !exact,
    );
    if (exact) context.go('/comptabilite/${widget.companyId}');
  }

  @override
  Widget build(BuildContext context) {
    final book = _book?.copyWith(opening: _lines);
    final loans = ref.watch(loansProvider).value ?? const <Loan>[];
    final buildings = ref.watch(buildingsProvider).value ?? const <Building>[];
    return PageScaffold(
      title: 'Soldes de départ',
      breadcrumbs: _crumbs(widget.companyId),
      primary: book == null
          ? null
          : FilledButton(onPressed: _save, child: const Text('Enregistrer')),
      body: _loading
          ? const AppLoading()
          : book == null
          ? const EmptyState(
              icon: AppIcons.settings,
              title: "Faites d'abord les réglages",
            )
          : PageContent(
              top: AppSpace.s,
              children: [
                AppHint(
                  'Le bilan de clôture au '
                  '${Dates.day(DateTime(book.startDate.year, book.startDate.month, book.startDate.day - 1))} '
                  ': ce que vous possédez au débit, vos dettes et '
                  'amortissements au crédit. Le résultat de l’an passé est '
                  'déjà compris dans le capital.',
                ),
                const SizedBox(height: AppSpace.s),
                Wrap(
                  spacing: AppSpace.s,
                  runSpacing: AppSpace.s,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _edit,
                      icon: const Icon(AppIcons.add),
                      label: const Text('Ajouter une ligne'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _paste,
                      icon: const Icon(AppIcons.upload),
                      label: const Text('Coller un tableau'),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.m),
                for (final (i, l) in _lines.indexed)
                  AppListRow(
                    first: i == 0,
                    title: '${l.account} ${Accounts.label(l.account)}',
                    subtitle: [
                      l.label,
                      for (final b in buildings)
                        if (b.id == l.buildingId) b.name,
                      if (l.account == Accounts.loan)
                        loans
                                .where((x) => x.id == l.loanId)
                                .firstOrNull
                                ?.label ??
                            'prêt à relier',
                    ].where((s) => s.isNotEmpty).join(' · '),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AmountText(
                          l.debitCents > 0
                              ? '${Money.format(l.debitCents)} D'
                              : '${Money.format(l.creditCents)} C',
                        ),
                        IconButton(
                          tooltip: 'Retirer',
                          onPressed: () => setState(
                            () => _lines = [
                              for (final x in _lines)
                                if (x.id != l.id) x,
                            ],
                          ),
                          icon: const Icon(AppIcons.close),
                        ),
                      ],
                    ),
                    onTap: () => _edit(l),
                  ),
                if (_lines.isNotEmpty) ...[
                  const SizedBox(height: AppSpace.m),
                  AppNotice(
                    'Débit ${Money.format(book.openingDebit)}, crédit '
                    '${Money.format(book.openingCredit)} : '
                    '${book.openingGap == 0 ? 'équilibrés.' : 'écart de ${Money.format(book.openingGap.abs())}.'}',
                    tone: book.openingGap == 0 ? AppTone.ok : AppTone.warn,
                  ),
                ],
              ],
            ),
    );
  }
}

class _OpeningLineDialog extends ConsumerStatefulWidget {
  const _OpeningLineDialog({
    required this.companyId,
    required this.sci,
    this.line,
  });
  final String companyId;
  final bool sci;
  final OpeningLine? line;

  @override
  ConsumerState<_OpeningLineDialog> createState() => _OpeningLineDialogState();
}

class _OpeningLineDialogState extends ConsumerState<_OpeningLineDialog> {
  late String _account = widget.line?.account ?? Accounts.capital;
  late final _label = TextEditingController(text: widget.line?.label ?? '');
  late final _amount = TextEditingController(
    text: widget.line == null
        ? ''
        : Money.toInput(widget.line!.debitCents + widget.line!.creditCents),
  );
  late bool _debit = (widget.line?.debitCents ?? 1) > 0;
  late String? _building = widget.line?.buildingId;
  late String? _loan = widget.line?.loanId;
  String? _error;

  @override
  void dispose() {
    _label.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _done() {
    final cents = Money.parse(_amount.text) ?? 0;
    if (cents == 0) {
      setState(() => _error = 'Indiquez le montant.');
      return;
    }
    Navigator.pop(
      context,
      OpeningLine(
        id: widget.line?.id ?? const Uuid().v4(),
        account: _account,
        label: _label.text.trim(),
        debitCents: _debit ? cents : 0,
        creditCents: _debit ? 0 : cents,
        buildingId: _building,
        loanId: _loan,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final buildings = (ref.watch(buildingsProvider).value ?? const <Building>[])
        .where((b) => b.companyId == widget.companyId && !b.isProject)
        .toList();
    final loans = ref.watch(loansProvider).value ?? const <Loan>[];
    final loanAccount =
        _account == Accounts.loan || _account == Accounts.accruedInterest;
    return AlertDialog(
      title: const Text('Solde de départ'),
      content: SizedBox(
        width: AppSize.reading,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppDropdown<String>(
                label: 'Compte',
                value: _account,
                items: {
                  for (final a in Accounts.all)
                    if (!Accounts.isResult(a.number) &&
                        Accounts.isAllowed(a.number, sci: widget.sci))
                      a.number: '${a.number} ${a.label}',
                },
                onChanged: (v) => setState(() => _account = v!),
              ),
              AppTextField(controller: _label, label: 'Précision'),
              MoneyField(controller: _amount, label: 'Montant'),
              AppField(
                label: 'Sens',
                child: AppSegments<bool>(
                  value: _debit,
                  items: const {true: 'Débit', false: 'Crédit'},
                  onChanged: (v) => setState(() => _debit = v),
                ),
              ),
              AppDropdown<String?>(
                label: 'Bien',
                value: buildings.any((b) => b.id == _building)
                    ? _building
                    : null,
                items: {
                  null: 'Aucun en particulier',
                  for (final b in buildings) b.id: b.name,
                },
                onChanged: (v) => setState(() => _building = v),
              ),
              if (loanAccount)
                AppDropdown<String?>(
                  label: 'Emprunt',
                  value: loans.any((l) => l.id == _loan) ? _loan : null,
                  items: {
                    null: 'À relier',
                    for (final l in loans) l.id: l.label,
                  },
                  onChanged: (v) => setState(() => _loan = v),
                ),
              if (_error != null) AppIssue(_error!, blocking: true),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        FilledButton(onPressed: _done, child: const Text('Garder')),
      ],
    );
  }
}

/// Zone où coller un tableau ; rend le texte collé.
class PasteDialog extends StatefulWidget {
  const PasteDialog({super.key, required this.title, required this.hint});
  final String title;
  final String hint;

  @override
  State<PasteDialog> createState() => _PasteDialogState();
}

class _PasteDialogState extends State<PasteDialog> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: AppSize.reading,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppHint(widget.hint),
            AppTextField(controller: _text, label: 'Tableau', maxLines: 8),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _text.text),
        child: const Text('Lire'),
      ),
    ],
  );
}
