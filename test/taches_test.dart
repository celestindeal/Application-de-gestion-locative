import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/data/providers.dart';
import 'package:gestion_locative/modules/location/models/lease.dart';
import 'package:gestion_locative/modules/location/models/rent_payment.dart';
import 'package:gestion_locative/modules/societes/societes_providers.dart';
import 'package:gestion_locative/modules/taches/follow_up.dart';
import 'package:gestion_locative/modules/taches/logic/task_items.dart';
import 'package:gestion_locative/modules/taches/models/project_note.dart';
import 'package:gestion_locative/modules/taches/taches_providers.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sembast/sembast_memory.dart';

import '../tool/demo_data.dart';

void main() {
  setUpAll(() => initializeDateFormatting('fr_FR'));

  final today = DateTime(2026, 12, 27, 15);

  group('ce que concerne une note', () {
    test('une ancienne note reste sur son projet', () {
      final n = ProjectNote.fromJson({'id': 'n', 'buildingId': 'b'});
      expect(n.target, const NoteTarget.building('b'));
      expect(ProjectNote.fromJson({'id': 'g'}).target.isGeneral, isTrue);
    });

    test('un type inconnu ou incomplet revient à l’immeuble', () {
      final n = ProjectNote.fromJson({
        'id': 'n',
        'buildingId': 'b',
        'subjectType': 'fusée',
        'subjectId': 'x',
      });
      expect(n.target, const NoteTarget.building('b'));
      expect(
        ProjectNote(id: 'n', subject: NoteSubject.lot).target.isGeneral,
        isTrue,
      );
    });

    test('la fiche de l’immeuble montre aussi les notes de ses lots', () {
      final n = ProjectNote(
        id: 'n',
        buildingId: 'b',
        subject: NoteSubject.lot,
        subjectId: 'l',
      );
      expect(const NoteTarget.building('b').covers(n), isTrue);
      expect(const NoteTarget.of(NoteSubject.lot, 'l').covers(n), isTrue);
      expect(const NoteTarget.of(NoteSubject.lot, 'm').covers(n), isFalse);
      expect(const NoteTarget.of(NoteSubject.emprunt, 'l').covers(n), isFalse);
      expect(const NoteTarget.general().covers(n), isFalse);
      // Cochée, elle garde ce qu'elle concerne.
      expect(n.withDone(today).target, n.target);
    });
  });

  test('regroupement par urgence', () {
    expect(TaskGroup.of(DateTime(2026, 12, 26), today), TaskGroup.enRetard);
    expect(TaskGroup.of(DateTime(2026, 12, 27), today), TaskGroup.bientot);
    expect(TaskGroup.of(DateTime(2027, 1, 3), today), TaskGroup.bientot);
    expect(TaskGroup.of(DateTime(2027, 1, 4), today), TaskGroup.plusTard);
    expect(TaskGroup.of(null, today), TaskGroup.sansDate);
    TaskItem item(String title, DateTime? date) => TaskItem(
      title: title,
      subtitle: '',
      domain: TaskDomain.general,
      route: '/',
      date: date,
    );
    final groups = groupTasks([
      item('c', DateTime(2027, 2)),
      item('b', DateTime(2027, 1, 2)),
      item('a', DateTime(2026, 12, 28)),
      item('d', null),
    ], today);
    expect(groups.keys, [
      TaskGroup.bientot,
      TaskGroup.sansDate,
      TaskGroup.plusTard,
    ]);
    expect(groups[TaskGroup.bientot]!.map((t) => t.title), ['a', 'b']);
  });

  group('loyers à encaisser', () {
    Lease lease({int dueDay = 5, DateTime? start}) => Lease(
      id: 'l',
      propertyId: 'p',
      tenantIds: const ['t'],
      startDate: start ?? DateTime(2025),
      rentCents: 50000,
      chargesCents: 5000,
      dueDay: dueDay,
    );
    RentPayment payment(int month, int paid) => RentPayment(
      id: 'r$month',
      leaseId: 'l',
      propertyId: 'p',
      year: 2026,
      month: month,
      rentCents: 50000,
      chargesCents: 5000,
      paidCents: paid,
      paymentDate: DateTime(2026, month, 5),
      receiptNumber: 'Q$month',
    );
    List<LateRent> late(Lease l, [List<RentPayment> payments = const []]) =>
        lateRents(leases: [l], payments: payments, today: today);

    test('seulement après l’échéance', () {
      expect(late(lease()).single.remainingCents, 55000);
      expect(late(lease()).single.dueDate, DateTime(2026, 12, 5));
      expect(late(lease(dueDay: 27)), isEmpty);
      expect(late(lease(dueDay: 31)), isEmpty);
    });

    test('payé ou payé en partie', () {
      expect(late(lease(), [payment(12, 55000)]).map((r) => r.month), [
        // Novembre n'est pas compté : rien n'était encore suivi.
      ]);
      expect(late(lease(), [payment(12, 20000)]).single.remainingCents, 35000);
    });

    test('mois précédent : seulement si le bail était déjà suivi', () {
      expect(late(lease()).map((r) => r.month), [12]);
      expect(late(lease(), [payment(10, 55000)]).map((r) => r.month), [11, 12]);
      expect(late(lease(), [payment(11, 55000)]).map((r) => r.month), [12]);
    });

    test('entrée en cours de mois : pas avant l’entrée', () {
      final r = late(lease(start: DateTime(2026, 12, 20))).single;
      expect(r.dueDate, DateTime(2026, 12, 20));
    });
  });

  test('l’onglet réunit les tâches de toute l’application', () async {
    final db = await newDatabaseFactoryMemory().openDatabase('t');
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);
    await seedDemoData(container);
    final sub = container.listen(allTasksProvider, (_, _) {});
    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }

    await settle();
    Map<String, TaskItem> own() => {
      for (final t in sub.read())
        if (t.note != null) t.note!.id: t,
    };
    final place = container.read(notePlaceProvider);
    expect(own()['note-rappel']!.domain, TaskDomain.prospection);
    expect(own()['note-rappel']!.late, isTrue);
    expect(own()['tache-chantier']!.domain, TaskDomain.travaux);
    expect(own()['tache-chantier']!.route, '/travaux/chantier?onglet=notes');
    expect(own()['tache-immeuble']!.route, '/patrimoine/lilas');
    expect(own()['tache-locataire']!.domain, TaskDomain.location);
    expect(own().containsKey('tache-faite'), isFalse);
    // Élément supprimé : la note retombe sur l'immeuble.
    expect(
      place(
        const NoteTarget.of(NoteSubject.lot, 'supprimé', buildingId: 'lilas'),
      ).route,
      '/patrimoine/lilas',
    );
    // Autre société : ses tâches seulement, plus les pistes.
    container.read(scopeProvider.notifier).select('autre');
    await settle();
    expect(own().keys, containsAll(['note-rappel', 'note-devis']));
    expect(own().containsKey('tache-immeuble'), isFalse);
    expect(own().containsKey('tache-chantier'), isFalse);
    expect(own().containsKey('tache-locataire'), isFalse);
  });
}
