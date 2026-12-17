import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../annuaire/annuaire_providers.dart';
import '../../annuaire/models/contact.dart';
import '../models/work_expense.dart';
import '../models/work_task.dart';
import '../travaux_providers.dart';

/// Devis ou facture d'un chantier. Créée depuis un devis accepté
/// ([fromQuoteId]), la facture en reprend les informations.
class ExpenseFormPage extends ConsumerStatefulWidget {
  const ExpenseFormPage({
    super.key,
    required this.projectId,
    this.expenseId,
    this.kind,
    this.fromQuoteId,
  });
  final String projectId;
  final String? expenseId;
  final ExpenseKind? kind;
  final String? fromQuoteId;

  @override
  ConsumerState<ExpenseFormPage> createState() => _ExpenseFormPageState();
}

class _ExpenseFormPageState extends ConsumerState<ExpenseFormPage> {
  final _form = GlobalKey<FormState>();
  final _label = TextEditingController();
  final _amount = TextEditingController();
  final _reference = TextEditingController();
  final _notes = TextEditingController();
  ExpenseKind _kind = ExpenseKind.devis;
  ExpenseStatus _status = ExpenseStatus.enAttente;
  DateTime _date = DateUtils.dateOnly(DateTime.now());
  DateTime? _due;
  String? _contactId;
  String? _taskId;
  String? _quoteId;
  List<Contact> _contacts = const [];
  List<WorkTask> _tasks = const [];
  WorkExpense? _existing;
  bool _loading = true;

  bool get _isEdit => widget.expenseId != null;

  @override
  void initState() {
    super.initState();
    _kind = widget.kind ?? ExpenseKind.devis;
    _status = ExpenseStatus.of(_kind).first;
    _load();
  }

  Future<void> _load() async {
    _contacts = await ref.read(contactRepositoryProvider).getAll();
    _tasks = (await ref.read(workTaskRepositoryProvider).getAll())
        .where((t) => t.projectId == widget.projectId)
        .toList();
    final repo = ref.read(workExpenseRepositoryProvider);
    final source = _isEdit
        ? await repo.getById(widget.expenseId!)
        : widget.fromQuoteId == null
        ? null
        : await repo.getById(widget.fromQuoteId!);
    if (source != null) {
      _label.text = source.label;
      _amount.text = Money.toInput(source.amountCents);
      _contactId = source.contactId;
      _taskId = source.taskId;
      if (_isEdit) {
        _existing = source;
        _kind = source.kind;
        _status = source.status;
        _date = source.date;
        _due = source.dueDate;
        _quoteId = source.quoteId;
        _reference.text = source.reference;
        _notes.text = source.notes;
      } else {
        // Facture issue d'un devis accepté.
        _kind = ExpenseKind.facture;
        _status = ExpenseStatus.aPayer;
        _quoteId = source.id;
      }
    }
    if (!_contacts.any((c) => c.id == _contactId)) _contactId = null;
    if (!_tasks.any((t) => t.id == _taskId)) _taskId = null;
    if (mounted) setState(() => _loading = false);
  }

  @override
  void dispose() {
    for (final c in [_label, _amount, _reference, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final e = WorkExpense(
      id: _existing?.id ?? const Uuid().v4(),
      projectId: widget.projectId,
      label: _label.text.trim(),
      kind: _kind,
      status: _status,
      taskId: _taskId,
      contactId: _contactId,
      amountCents: Money.parse(_amount.text) ?? 0,
      date: _date,
      dueDate: _due,
      reference: _reference.text.trim(),
      quoteId: _quoteId,
      notes: _notes.text.trim(),
      createdAt: _existing?.createdAt,
    );
    await ref.read(workExpenseRepositoryProvider).save(e);
    if (!mounted) return;
    showMessage(
      context,
      '${_kind.label} enregistré${_kind == ExpenseKind.facture ? 'e' : ''}',
    );
    context.go('/travaux/${widget.projectId}?onglet=devis');
  }

  Future<void> _delete() async {
    final ok = await confirmDialog(
      context,
      title: 'Supprimer ?',
      message: '« ${_existing?.label} » sera supprimé.',
      confirmLabel: 'Supprimer',
      destructive: true,
    );
    if (!ok) return;
    await ref.read(workExpenseRepositoryProvider).delete(widget.expenseId!);
    if (mounted) context.go('/travaux/${widget.projectId}?onglet=devis');
  }

  @override
  Widget build(BuildContext context) {
    final project = ref.watch(workProjectProvider(widget.projectId));
    return PageScaffold(
      title: _isEdit
          ? _kind.label
          : _kind == ExpenseKind.devis
          ? 'Nouveau devis'
          : 'Nouvelle facture',
      breadcrumbs: [
        if (ref.watch(buildingOfProjectProvider(widget.projectId))?.isProject ??
            false)
          ('Prospection', '/prospection')
        else
          ('Travaux', '/travaux'),
        if (project != null)
          (project.name, '/travaux/${project.id}?onglet=devis'),
      ],
      maxWidth: AppTokens.formWidth,
      actions: [
        if (_isEdit)
          IconButton(
            tooltip: 'Supprimer',
            onPressed: _delete,
            icon: const Icon(Icons.delete_outline),
          ),
        FilledButton(
          onPressed: _loading ? null : _save,
          child: const Text('Enregistrer'),
        ),
      ],
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Form(
              key: _form,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (!_isEdit && widget.fromQuoteId == null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: SegmentedButton<ExpenseKind>(
                        segments: [
                          for (final k in ExpenseKind.values)
                            ButtonSegment(value: k, label: Text(k.label)),
                        ],
                        selected: {_kind},
                        onSelectionChanged: (v) => setState(() {
                          _kind = v.first;
                          _status = ExpenseStatus.of(_kind).first;
                        }),
                      ),
                    ),
                  AppTextField(
                    controller: _label,
                    label: 'Objet',
                    hint: 'Ex. Réfection salle de bains',
                    required: true,
                  ),
                  FieldRow(
                    children: [
                      AppDropdown<String?>(
                        label: 'Artisan / fournisseur',
                        value: _contactId,
                        items: {
                          null: '—',
                          for (final c in _contacts) c.id: c.displayName,
                        },
                        onChanged: (v) => setState(() => _contactId = v),
                      ),
                      AppDropdown<String?>(
                        label: 'Tâche du planning',
                        value: _taskId,
                        items: {
                          null: '—',
                          for (final t in _tasks) t.id: t.name,
                        },
                        onChanged: (v) => setState(() => _taskId = v),
                      ),
                    ],
                  ),
                  FieldRow(
                    children: [
                      MoneyField(
                        controller: _amount,
                        label: 'Montant TTC',
                        required: true,
                      ),
                      AppDropdown<ExpenseStatus>(
                        key: ValueKey(_kind),
                        label: 'État',
                        value: _status,
                        items: {
                          for (final s in ExpenseStatus.of(_kind)) s: s.label,
                        },
                        onChanged: (v) => setState(() => _status = v!),
                      ),
                    ],
                  ),
                  FieldRow(
                    children: [
                      DateField(
                        label: 'Date',
                        value: _date,
                        onChanged: (d) => setState(() => _date = d ?? _date),
                      ),
                      DateField(
                        label: _kind == ExpenseKind.devis
                            ? "Validité jusqu'au"
                            : 'À payer avant le',
                        value: _due,
                        clearable: true,
                        onChanged: (d) => setState(() => _due = d),
                      ),
                    ],
                  ),
                  AppTextField(controller: _reference, label: 'Référence / n°'),
                  AppTextField(controller: _notes, label: 'Notes', maxLines: 3),
                ],
              ),
            ),
    );
  }
}
