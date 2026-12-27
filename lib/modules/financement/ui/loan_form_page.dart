import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../prospection/prospection_providers.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../../societes/models/company.dart';
import '../../societes/societes_providers.dart';
import '../financement_providers.dart';
import '../models/loan.dart';

/// Création / modification d'un emprunt, avec la mensualité en direct.
class LoanFormPage extends ConsumerStatefulWidget {
  const LoanFormPage({super.key, this.loanId, this.buildingId});
  final String? loanId;

  /// Immeuble pré-sélectionné (création depuis la fiche immeuble).
  final String? buildingId;

  @override
  ConsumerState<LoanFormPage> createState() => _LoanFormPageState();
}

class _LoanFormPageState extends ConsumerState<LoanFormPage> {
  final _form = GlobalKey<FormState>();
  final _label = TextEditingController();
  final _bank = TextEditingController();
  final _principal = TextEditingController();
  final _rate = TextEditingController();
  final _years = TextEditingController(text: '20');
  final _insurance = TextEditingController();
  final _deferral = TextEditingController();
  final _fees = TextEditingController();
  final _notes = TextEditingController();
  DateTime _start = DateTime.now();
  String? _companyId;
  String? _buildingId;
  List<Company> _companies = const [];
  List<Building> _buildings = const [];

  /// Immeubles proposés : sans les projets abandonnés (sauf celui choisi).
  Iterable<Building> get _choices {
    final abandoned = ref.watch(abandonedBuildingIdsProvider);
    return _buildings.where(
      (b) => b.id == _buildingId || !abandoned.contains(b.id),
    );
  }

  Loan? _existing;
  bool _loading = true;

  bool get _isEdit => widget.loanId != null;

  List<TextEditingController> get _controllers => [
    _label,
    _bank,
    _principal,
    _rate,
    _years,
    _insurance,
    _deferral,
    _fees,
    _notes,
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    _companies = await ref.read(companyRepositoryProvider).getAll();
    _buildings = await ref.read(buildingRepositoryProvider).getAll();
    _buildingId = widget.buildingId;
    _companyId = ref.read(scopeProvider);
    if (_isEdit) {
      final l = await ref.read(loanRepositoryProvider).getById(widget.loanId!);
      if (l != null) {
        _existing = l;
        _label.text = l.label;
        _bank.text = l.bank;
        _principal.text = Money.toInput(l.principalCents);
        _rate.text = Pct.toInput(l.annualRatePct);
        _years.text = '${l.years}';
        _insurance.text = l.insuranceRatePct == 0
            ? ''
            : Pct.toInput(l.insuranceRatePct);
        _deferral.text = l.deferralMonths == 0 ? '' : '${l.deferralMonths}';
        _fees.text = l.feesCents == 0 ? '' : Money.toInput(l.feesCents);
        _notes.text = l.notes;
        _start = l.startDate;
        _companyId = l.companyId;
        _buildingId = l.buildingId;
      }
    }
    final b = _buildings.where((b) => b.id == _buildingId).firstOrNull;
    if (b != null) {
      _companyId ??= b.companyId;
      if (_label.text.isEmpty) _label.text = 'Prêt ${b.name}';
    }
    // Nom propre : valeur null dans la liste (pas de société).
    if (_companyId == Company.personalId) _companyId = null;
    if (_companyId != null && !_companies.any((c) => c.id == _companyId)) {
      _companyId = null;
    }
    if (_buildingId != null && b == null) _buildingId = null;
    if (mounted) setState(() => _loading = false);
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  Loan _build() => Loan(
    id: _existing?.id ?? const Uuid().v4(),
    label: _label.text.trim(),
    bank: _bank.text.trim(),
    companyId: _companyId,
    buildingId: _buildingId,
    principalCents: Money.parse(_principal.text) ?? 0,
    annualRatePct: Pct.parse(_rate.text) ?? 0,
    years: int.tryParse(_years.text.trim()) ?? 20,
    insuranceRatePct: Pct.parse(_insurance.text) ?? 0,
    deferralMonths: int.tryParse(_deferral.text.trim()) ?? 0,
    startDate: _start,
    feesCents: Money.parse(_fees.text) ?? 0,
    notes: _notes.text.trim(),
    bankSchedule: _existing?.bankSchedule ?? const [],
    createdAt: _existing?.createdAt,
  );

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final loan = _build();
    await ref.read(loanRepositoryProvider).save(loan);
    if (!mounted) return;
    showMessage(context, _isEdit ? 'Emprunt mis à jour' : 'Emprunt ajouté');
    context.go('/emprunts/${loan.id}');
  }

  @override
  Widget build(BuildContext context) {
    final preview = _loading ? null : _build();
    final digits = [FilteringTextInputFormatter.digitsOnly];
    const decimal = TextInputType.numberWithOptions(decimal: true);
    return PageScaffold(
      title: _isEdit ? "Modifier l'emprunt" : 'Nouvel emprunt',
      breadcrumbs: const [('Emprunts', '/emprunts')],
      actions: [
        FilledButton(
          onPressed: _loading ? null : _save,
          child: const Text('Enregistrer'),
        ),
      ],
      body: _loading
          ? const AppLoading()
          : Form(
              key: _form,
              onChanged: () => setState(() {}),
              child: PageContent(
                top: AppSpace.s,
                maxWidth: AppTokens.formWidth,
                children: [
                  FieldRow(
                    children: [
                      AppTextField(
                        controller: _label,
                        label: 'Libellé',
                        required: true,
                      ),
                      AppTextField(controller: _bank, label: 'Banque'),
                    ],
                  ),
                  FieldRow(
                    children: [
                      AppDropdown<String?>(
                        label: 'Emprunteur',
                        value: _companyId,
                        items: {
                          null: 'Nom propre',
                          for (final c in _companies.where(
                            (c) => !c.isPersonal,
                          ))
                            c.id: c.name,
                        },
                        onChanged: (v) => setState(() => _companyId = v),
                      ),
                      AppDropdown<String?>(
                        label: 'Immeuble financé',
                        value: _buildingId,
                        items: {
                          null: 'Aucun',
                          for (final b in _choices) b.id: b.name,
                        },
                        onChanged: (v) => setState(() => _buildingId = v),
                      ),
                    ],
                  ),
                  const SectionTitle('Conditions'),
                  FieldRow(
                    children: [
                      MoneyField(
                        controller: _principal,
                        label: 'Capital emprunté',
                        required: true,
                      ),
                      AppTextField(
                        controller: _rate,
                        label: 'Taux nominal',
                        suffixText: '%',
                        keyboardType: decimal,
                        required: true,
                      ),
                      AppTextField(
                        controller: _years,
                        label: 'Durée',
                        suffixText: 'ans',
                        keyboardType: TextInputType.number,
                        inputFormatters: digits,
                        required: true,
                      ),
                    ],
                  ),
                  FieldRow(
                    children: [
                      AppTextField(
                        controller: _insurance,
                        label: 'Assurance (taux annuel)',
                        suffixText: '%',
                        keyboardType: decimal,
                      ),
                      AppTextField(
                        controller: _deferral,
                        label: 'Différé',
                        suffixText: 'mois',
                        keyboardType: TextInputType.number,
                        inputFormatters: digits,
                      ),
                      MoneyField(controller: _fees, label: 'Frais de dossier'),
                    ],
                  ),
                  DateField(
                    label: 'Première échéance',
                    value: _start,
                    onChanged: (d) => setState(() => _start = d ?? _start),
                  ),
                  if (preview != null && preview.principalCents > 0) ...[
                    const SizedBox(height: AppSpace.m),
                    AppNotice(
                      'Mensualité ${Money.format(preview.math.monthlyPaymentCents)}'
                      ' + assurance ${Money.format(preview.math.monthlyInsuranceCents)}'
                      ' = ${Money.format(preview.math.monthlyTotalCents)}\n'
                      'Coût du crédit ${Money.format(preview.math.totalCostCents)}'
                      ' · dernière échéance ${Dates.day(preview.endDate)}',
                    ),
                  ],
                  const SectionTitle('Remarques'),
                  AppTextField(
                    controller: _notes,
                    label: 'Garantie, conditions, contact…',
                    maxLines: 3,
                  ),
                ],
              ),
            ),
    );
  }
}
