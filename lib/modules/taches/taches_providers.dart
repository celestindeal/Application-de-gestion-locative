import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../annuaire/annuaire_providers.dart';
import '../annuaire/models/contact.dart';
import '../financement/financement_providers.dart';
import '../financement/models/loan.dart';
import '../location/location_providers.dart';
import '../location/models/lease.dart';
import '../location/models/tenant.dart';
import '../patrimoine/models/building.dart';
import '../patrimoine/models/property.dart';
import '../patrimoine/patrimoine_providers.dart';
import '../patrimoine/ui/building_style.dart';
import '../prospection/prospection_providers.dart';
import '../societes/models/company.dart';
import '../societes/societes_providers.dart';
import '../travaux/models/work_project.dart';
import '../travaux/travaux_providers.dart';
import 'logic/task_items.dart';
import 'models/project_note.dart';

final projectNoteRepositoryProvider = typedRepository(projectNoteType);

/// Notes et tâches, les plus récentes en premier.
final projectNotesProvider = StreamProvider<List<ProjectNote>>(
  (ref) => ref
      .watch(projectNoteRepositoryProvider)
      .watchAll()
      .map((l) => l..sort(ProjectNote.newestFirst)),
);

/// Notes à lister hors d'une fiche : sans celles des projets abandonnés.
final activeNotesProvider = Provider<List<ProjectNote>>((ref) {
  final abandoned = ref.watch(abandonedBuildingIdsProvider);
  return (ref.watch(projectNotesProvider).value ?? const <ProjectNote>[])
      .where((n) => !abandoned.contains(n.buildingId))
      .toList();
});

/// Notes du périmètre choisi dans la navigation (société). Les pistes et les
/// notes générales restent toujours visibles.
final scopedNotesProvider = Provider<List<ProjectNote>>((ref) {
  final place = ref.watch(notePlaceProvider);
  return ref
      .watch(activeNotesProvider)
      .where((n) => place(n.target).inScope)
      .toList();
});

/// Notes d'une fiche. Celles d'un immeuble comprennent celles de ses lots, de
/// ses chantiers et de ses emprunts.
final notesOfProvider = Provider.family<List<ProjectNote>, NoteTarget>(
  (ref, target) =>
      (ref.watch(projectNotesProvider).value ?? const <ProjectNote>[])
          .where(target.covers)
          .toList(),
);

/// Ce que concerne une note, en clair.
class NotePlace {
  const NotePlace({
    required this.label,
    required this.domain,
    String? name,
    this.route,
    this.inScope = true,
  }) : name = name ?? label;
  final String label;

  /// Nom seul, sans l'immeuble : pour la fiche de celui-ci.
  final String name;
  final TaskDomain domain;

  /// Fiche à ouvrir ; null : aucune (note générale).
  final String? route;

  /// Dans la société choisie dans la navigation.
  final bool inScope;

  static const general = NotePlace(
    label: 'Général',
    domain: TaskDomain.general,
  );
}

/// Nom d'un lot ou d'un chantier, avec son immeuble s'il ne le dit pas déjà.
String _within(String name, Building? b) =>
    b == null || b.name == name ? name : '$name · ${b.name}';

/// Retrouve ce que concerne une note. Un élément supprimé depuis : son
/// immeuble, sinon « Général » ; la note n'est jamais perdue.
final notePlaceProvider = Provider<NotePlace Function(NoteTarget)>((ref) {
  final scope = ref.watch(scopeProvider);
  final buildings = {
    for (final b in ref.watch(buildingsProvider).value ?? const <Building>[])
      b.id: b,
  };
  final lots = {
    for (final p in ref.watch(propertiesProvider).value ?? const <Property>[])
      p.id: p,
  };
  final works = {
    for (final w
        in ref.watch(workProjectsProvider).value ?? const <WorkProject>[])
      w.id: w,
  };
  final tenants = {
    for (final t in ref.watch(tenantsProvider).value ?? const <Tenant>[])
      t.id: t,
  };
  final loans = {
    for (final l in ref.watch(loansProvider).value ?? const <Loan>[]) l.id: l,
  };
  final companies = {
    for (final c in ref.watch(companiesProvider).value ?? const <Company>[])
      c.id: c,
  };
  final contacts = {
    for (final c in ref.watch(contactsProvider).value ?? const <Contact>[])
      c.id: c,
  };
  final leases = ref.watch(leasesProvider).value ?? const <Lease>[];

  bool ownsBuilding(Building? b) =>
      scope == null || b == null || b.isProject || b.companyId == scope;
  bool ownsTenant(String id) {
    if (scope == null) return true;
    final own = leases.where((l) => l.tenantIds.contains(id));
    return own.isEmpty ||
        own.any((l) => ownsBuilding(buildings[lots[l.propertyId]?.buildingId]));
  }

  NotePlace ofBuilding(String? id) {
    final b = buildings[id];
    if (b == null) return NotePlace.general;
    return NotePlace(
      label: b.name,
      domain: b.isProject ? TaskDomain.prospection : TaskDomain.patrimoine,
      route: buildingPath(b),
      inScope: ownsBuilding(b),
    );
  }

  return (t) {
    final found = switch (t.subject) {
      null => null,
      NoteSubject.lot => switch (lots[t.id]) {
        null => null,
        final p => () {
          final b = buildings[p.buildingId];
          final project = b?.isProject ?? false;
          return NotePlace(
            label: _within(p.name, b),
            name: p.name,
            domain: project ? TaskDomain.prospection : TaskDomain.location,
            route: project
                ? '/prospection/projets/${b!.id}/lot/${p.id}'
                : '/lots/${p.id}',
            inScope: ownsBuilding(b),
          );
        }(),
      },
      NoteSubject.chantier => switch (works[t.id]) {
        null => null,
        final w => NotePlace(
          label: _within(w.name, buildings[w.buildingId]),
          name: w.name,
          domain: buildings[w.buildingId]?.isProject ?? false
              ? TaskDomain.prospection
              : TaskDomain.travaux,
          route: '/travaux/${w.id}?onglet=notes',
          inScope: ownsBuilding(buildings[w.buildingId]),
        ),
      },
      NoteSubject.locataire => switch (tenants[t.id]) {
        null => null,
        final x => NotePlace(
          label: x.displayName,
          domain: TaskDomain.location,
          route: '/location/locataires/${x.id}',
          inScope: ownsTenant(x.id),
        ),
      },
      NoteSubject.emprunt => switch (loans[t.id]) {
        null => null,
        final l => NotePlace(
          label: _within(l.label, buildings[l.buildingId]),
          name: l.label,
          domain: TaskDomain.finances,
          route: '/emprunts/${l.id}',
          inScope:
              scope == null ||
              (l.companyId ?? Company.personalId) == scope ||
              (buildings[l.buildingId]?.isProject ?? false),
        ),
      },
      NoteSubject.societe => switch (companies[t.id]) {
        null => null,
        final c => NotePlace(
          label: c.name,
          domain: TaskDomain.finances,
          route: '/societes/${c.id}',
          inScope: scope == null || c.id == scope,
        ),
      },
      NoteSubject.contact => switch (contacts[t.id]) {
        null => null,
        final c => NotePlace(
          label: c.displayName,
          domain: TaskDomain.general,
          route: '/annuaire/${c.id}',
        ),
      },
    };
    return found ?? ofBuilding(t.buildingId);
  };
});
