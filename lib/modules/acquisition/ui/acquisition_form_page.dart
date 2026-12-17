import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../../patrimoine/ui/building_style.dart';
import '../acquisition_providers.dart';
import '../models/acquisition.dart';

/// Prix, frais et intervenants d'un achat.
class AcquisitionFormPage extends ConsumerStatefulWidget {
  const AcquisitionFormPage({super.key, required this.acquisitionId});
  final String acquisitionId;

  @override
  ConsumerState<AcquisitionFormPage> createState() =>
      _AcquisitionFormPageState();
}

class _AcquisitionFormPageState extends ConsumerState<AcquisitionFormPage> {
  final _form = GlobalKey<FormState>();
  final _price = TextEditingController();
  final _agency = TextEditingController();
  final _notary = TextEditingController();
  final _deposit = TextEditingController();
  final _loan = TextEditingController();
  final _notaryName = TextEditingController();
  final _agent = TextEditingController();
  final _bank = TextEditingController();
  final _notes = TextEditingController();
  Acquisition? _existing;
  bool _loading = true;

  /// Achat d'un projet (piste en cours) ou d'un immeuble du patrimoine.
  bool _project = false;
  String? _buildingName;

  List<TextEditingController> get _controllers => [
    _price,
    _agency,
    _notary,
    _deposit,
    _loan,
    _notaryName,
    _agent,
    _bank,
    _notes,
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final a = await ref
        .read(acquisitionRepositoryProvider)
        .getById(widget.acquisitionId);
    if (a != null) {
      _existing = a;
      final b = await ref
          .read(buildingRepositoryProvider)
          .getById(a.buildingId);
      _project = b?.isProject ?? false;
      _buildingName = b?.name;
      String m(int? c) => c == null ? '' : Money.toInput(c);
      _price.text = m(a.priceCents);
      _agency.text = m(a.agencyFeesCents);
      _notary.text = m(a.notaryFeesCents);
      _deposit.text = m(a.depositCents);
      _loan.text = m(a.loanAmountCents);
      _notaryName.text = a.notary;
      _agent.text = a.agent;
      _bank.text = a.bank;
      _notes.text = a.notes;
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  /// Estimation des frais de notaire dans l'ancien (~7,5 % du prix).
  void _estimateNotary() {
    final p = Money.parse(_price.text);
    if (p == null) return;
    setState(() => _notary.text = Money.toInput((p * 0.075).round()));
  }

  Future<void> _save() async {
    final e = _existing;
    if (e == null || !_form.currentState!.validate()) return;
    final a = Acquisition(
      id: e.id,
      buildingId: e.buildingId,
      opportunityId: e.opportunityId,
      steps: e.steps,
      priceCents: Money.parse(_price.text),
      agencyFeesCents: Money.parse(_agency.text),
      notaryFeesCents: Money.parse(_notary.text),
      depositCents: Money.parse(_deposit.text),
      loanAmountCents: Money.parse(_loan.text),
      notary: _notaryName.text.trim(),
      agent: _agent.text.trim(),
      bank: _bank.text.trim(),
      notes: _notes.text.trim(),
      createdAt: e.createdAt,
    );
    await ref.read(acquisitionRepositoryProvider).save(a);
    if (!mounted) return;
    showMessage(context, 'Achat mis à jour');
    context.go(buildingPathOf(a.buildingId, project: _project, tab: 'achat'));
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      title: "Prix et intervenants de l'achat",
      breadcrumbs: [
        if (_project)
          ('Prospection', '/prospection')
        else
          ('Patrimoine', '/patrimoine'),
        if (_existing != null)
          (
            _buildingName ?? 'Immeuble',
            buildingPathOf(
              _existing!.buildingId,
              project: _project,
              tab: 'achat',
            ),
          ),
      ],
      maxWidth: AppTokens.formWidth,
      actions: [
        FilledButton(
          onPressed: _existing == null ? null : _save,
          child: const Text('Enregistrer'),
        ),
      ],
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _existing == null
          ? const EmptyState(icon: Icons.search_off, title: 'Achat introuvable')
          : Form(
              key: _form,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const SectionTitle('Prix et frais'),
                  FieldRow(
                    children: [
                      MoneyField(controller: _price, label: 'Prix net vendeur'),
                      MoneyField(controller: _agency, label: "Frais d'agence"),
                    ],
                  ),
                  FieldRow(
                    children: [
                      MoneyField(
                        controller: _notary,
                        label: 'Frais de notaire',
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: _estimateNotary,
                          icon: const Icon(Icons.auto_fix_high),
                          label: const Text('Estimer (7,5 % dans l\'ancien)'),
                        ),
                      ),
                    ],
                  ),
                  FieldRow(
                    children: [
                      MoneyField(
                        controller: _deposit,
                        label: 'Dépôt de garantie (séquestre)',
                      ),
                      MoneyField(
                        controller: _loan,
                        label: 'Prêt demandé (condition suspensive)',
                      ),
                    ],
                  ),
                  const SectionTitle('Intervenants'),
                  FieldRow(
                    children: [
                      AppTextField(controller: _notaryName, label: 'Notaire'),
                      AppTextField(controller: _agent, label: 'Agence'),
                      AppTextField(
                        controller: _bank,
                        label: 'Banque / courtier',
                      ),
                    ],
                  ),
                  AppTextField(controller: _notes, label: 'Notes', maxLines: 4),
                ],
              ),
            ),
    );
  }
}
