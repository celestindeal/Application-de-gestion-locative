import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../prospection/prospection_providers.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/models/property.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../models/work_project.dart';
import '../travaux_providers.dart';

/// Création / modification d'un chantier.
class WorkProjectFormPage extends ConsumerStatefulWidget {
  const WorkProjectFormPage({super.key, this.projectId, this.buildingId});
  final String? projectId;
  final String? buildingId;

  @override
  ConsumerState<WorkProjectFormPage> createState() =>
      _WorkProjectFormPageState();
}

class _WorkProjectFormPageState extends ConsumerState<WorkProjectFormPage> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _budget = TextEditingController();
  final _description = TextEditingController();
  WorkProjectStatus _status = WorkProjectStatus.preparation;
  DateTime? _start;
  DateTime? _end;
  String? _buildingId;
  String? _propertyId;
  List<Building> _buildings = const [];

  /// Immeubles proposés : sans les projets abandonnés (sauf celui choisi).
  Iterable<Building> get _choices {
    final abandoned = ref.watch(abandonedBuildingIdsProvider);
    return _buildings.where(
      (b) => b.id == _buildingId || !abandoned.contains(b.id),
    );
  }

  List<Property> _lots = const [];
  WorkProject? _existing;
  bool _loading = true;

  bool get _isEdit => widget.projectId != null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    _buildings = await ref.read(buildingRepositoryProvider).getAll();
    _lots = await ref.read(propertyRepositoryProvider).getAll();
    _buildingId = widget.buildingId;
    if (_isEdit) {
      final p = await ref
          .read(workProjectRepositoryProvider)
          .getById(widget.projectId!);
      if (p != null) {
        _existing = p;
        _name.text = p.name;
        _budget.text = p.budgetCents == null
            ? ''
            : Money.toInput(p.budgetCents!);
        _description.text = p.description;
        _status = p.status;
        _start = p.startDate;
        _end = p.endDate;
        _buildingId = p.buildingId;
        _propertyId = p.propertyId;
      }
    }
    if (!_buildings.any((b) => b.id == _buildingId)) {
      _buildingId = _buildings.length == 1 ? _buildings.first.id : null;
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  void dispose() {
    _name.dispose();
    _budget.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_buildingId == null) {
      showMessage(context, "Choisissez l'immeuble", error: true);
      return;
    }
    final p = WorkProject(
      id: _existing?.id ?? const Uuid().v4(),
      buildingId: _buildingId!,
      propertyId: _propertyId,
      name: _name.text.trim(),
      status: _status,
      budgetCents: Money.parse(_budget.text),
      contingencyPct: _existing?.contingencyPct ?? 0,
      startDate: _start,
      endDate: _end,
      description: _description.text.trim(),
      createdAt: _existing?.createdAt,
    );
    await ref.read(workProjectRepositoryProvider).save(p);
    if (!mounted) return;
    showMessage(context, _isEdit ? 'Chantier mis à jour' : 'Chantier créé');
    context.go('/travaux/${p.id}');
  }

  @override
  Widget build(BuildContext context) {
    final lots = _lots.where((l) => l.buildingId == _buildingId).toList();
    final building = _buildings.where((b) => b.id == _buildingId).firstOrNull;
    return PageScaffold(
      title: _isEdit ? 'Modifier le chantier' : 'Nouveau chantier',
      breadcrumbs: [
        if (building?.isProject ?? false) ...[
          ('Prospection', '/prospection'),
          (
            building!.name,
            '/prospection/projets/${building.id}?onglet=travaux',
          ),
        ] else
          ('Travaux', '/travaux'),
      ],
      actions: [
        FilledButton(
          onPressed: _loading ? null : _save,
          child: const Text('Enregistrer'),
        ),
      ],
      body: _loading
          ? const AppLoading()
          : _buildings.isEmpty
          ? EmptyState(
              icon: AppIcons.building,
              title: "Aucun immeuble",
              message:
                  "Un chantier se rattache à un immeuble : créez-le d'abord.",
              action: FilledButton(
                onPressed: () => context.go('/patrimoine/nouveau'),
                child: const Text('Nouvel immeuble'),
              ),
            )
          : Form(
              key: _form,
              child: PageContent(
                top: AppSpace.s,
                maxWidth: AppTokens.formWidth,
                children: [
                  AppTextField(
                    controller: _name,
                    label: 'Nom du chantier',
                    hint: 'Ex. Rénovation complète T2 1er étage',
                    required: true,
                  ),
                  FieldRow(
                    children: [
                      AppDropdown<String?>(
                        label: 'Immeuble',
                        value: _buildingId,
                        items: {
                          for (final b in _choices)
                            b.id: b.isProject ? '${b.name} (projet)' : b.name,
                        },
                        onChanged: (v) => setState(() {
                          _buildingId = v;
                          _propertyId = null;
                        }),
                      ),
                      AppDropdown<String?>(
                        key: ValueKey(_buildingId),
                        label: 'Lot concerné',
                        value: lots.any((l) => l.id == _propertyId)
                            ? _propertyId
                            : null,
                        items: {
                          null: "Tout l'immeuble",
                          for (final l in lots) l.id: l.name,
                        },
                        onChanged: (v) => setState(() => _propertyId = v),
                      ),
                    ],
                  ),
                  FieldRow(
                    children: [
                      AppDropdown<WorkProjectStatus>(
                        label: 'Étape',
                        value: _status,
                        items: {
                          for (final s in WorkProjectStatus.values) s: s.label,
                        },
                        onChanged: (v) => setState(() => _status = v!),
                      ),
                      MoneyField(
                        controller: _budget,
                        // Vide : la somme des postes chiffrés.
                        label: 'Budget prévu TTC (vide = chiffrage)',
                      ),
                    ],
                  ),
                  FieldRow(
                    children: [
                      DateField(
                        label: 'Début',
                        value: _start,
                        clearable: true,
                        onChanged: (d) => setState(() => _start = d),
                      ),
                      DateField(
                        label: 'Fin prévue',
                        value: _end,
                        clearable: true,
                        onChanged: (d) => setState(() => _end = d),
                      ),
                    ],
                  ),
                  AppTextField(
                    controller: _description,
                    label: 'Description, objectifs',
                    maxLines: 4,
                  ),
                ],
              ),
            ),
    );
  }
}
