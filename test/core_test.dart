import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/core/format.dart';
import 'package:gestion_locative/data/backup_service.dart';
import 'package:gestion_locative/data/sembast_repository.dart';
import 'package:gestion_locative/data/settings_repository.dart';
import 'package:gestion_locative/modules/location/receipts/receipt_pdf.dart';
import 'package:gestion_locative/modules/location/receipts/receipt_service.dart';
import 'package:gestion_locative/modules/parametres/models/landlord_settings.dart';
import 'package:gestion_locative/modules/location/models/lease.dart';
import 'package:gestion_locative/modules/patrimoine/models/property.dart';
import 'package:gestion_locative/modules/location/models/rent_payment.dart';
import 'package:gestion_locative/modules/location/models/tenant.dart';
import 'package:gestion_locative/services/gmail_service.dart';
import 'package:gestion_locative/services/mime_message.dart';
import 'package:gestion_locative/modules/entities.dart';
import 'package:gestion_locative/modules/societes/models/company.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:sembast/sembast_memory.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    Intl.defaultLocale = 'fr_FR';
    await initializeDateFormatting('fr_FR');
  });

  group('Money', () {
    test('parse les saisies françaises', () {
      expect(Money.parse('650,50'), 65050);
      expect(Money.parse('650.5'), 65050);
      expect(Money.parse('1 200'), 120000);
      expect(Money.parse('80 €'), 8000);
      expect(Money.parse('abc'), isNull);
      expect(Money.parse(''), isNull);
    });
    test('aller-retour saisie', () {
      expect(Money.parse(Money.toInput(123456)), 123456);
    });
  });

  test('Lease.coversMonth', () {
    final l = Lease(
      id: 'l',
      propertyId: 'p',
      tenantIds: const ['t'],
      startDate: DateTime(2026, 3, 15),
      endDate: DateTime(2026, 9, 10),
      rentCents: 60000,
    );
    expect(l.coversMonth(2026, 2), isFalse);
    expect(l.coversMonth(2026, 3), isTrue);
    expect(l.coversMonth(2026, 9), isTrue);
    expect(l.coversMonth(2026, 10), isFalse);
  });

  test('bail terminé en cours de mois : lot libre, loyer du mois dû', () {
    final l = Lease(
      id: 'l',
      propertyId: 'p',
      tenantIds: const ['t'],
      startDate: DateTime(2024, 1, 1),
      endDate: DateTime(2026, 12, 15),
      rentCents: 60000,
    );
    // Occupé jusqu'au jour de fin inclus, libre dès le lendemain.
    expect(l.isActiveOn(DateTime(2026, 12, 15, 18)), isTrue);
    expect(l.isActiveOn(DateTime(2026, 12, 16)), isFalse);
    // Le mois de sortie reste à encaisser, au prorata.
    expect(l.coversMonth(2026, 12), isTrue);
    expect(l.occupiedDays(2026, 12), 15);
    // Bail qui démarre plus tard : pas encore en cours.
    expect(l.isActiveOn(DateTime(2023, 12, 31)), isFalse);
    expect(l.isActiveOn(DateTime(2024, 1, 1)), isTrue);
  });

  group('Prorata et date de paiement', () {
    final lease = Lease(
      id: 'l',
      propertyId: 'p',
      tenantIds: const ['t'],
      startDate: DateTime(2026, 10, 10),
      rentCents: 62000,
      chargesCents: 3100,
    );

    test('entrée le 10 octobre : 22 jours sur 31', () {
      expect(lease.isProrated(2026, 10), isTrue);
      expect(lease.occupiedDays(2026, 10), 22);
      expect(lease.rentForMonth(2026, 10), 44000); // 620 × 22/31
      expect(lease.chargesForMonth(2026, 10), 2200);
      expect(lease.totalForMonth(2026, 10), 46200);
      expect(lease.periodStart(2026, 10), DateTime(2026, 10, 10));
      expect(lease.periodEnd(2026, 10), DateTime(2026, 10, 31));
    });

    test('mois complet ensuite', () {
      expect(lease.isProrated(2026, 11), isFalse);
      expect(lease.totalForMonth(2026, 11), 65100);
    });

    test("mars complet malgré le changement d'heure", () {
      expect(lease.occupiedDays(2027, 3), 31);
      expect(lease.isProrated(2027, 3), isFalse);
      expect(lease.totalForMonth(2027, 3), 65100);
    });

    test('sortie en cours de mois', () {
      final l = lease.copyWith(endDate: DateTime(2027, 2, 14));
      expect(l.occupiedDays(2027, 2), 14);
      expect(l.rentForMonth(2027, 2), 31000); // 620 × 14/28
    });

    test('date par défaut : le 5, sinon entrée, jamais dans le futur', () {
      final today = DateTime(2026, 11, 17);
      expect(
        lease.defaultPaymentDate(2026, 11, today: today),
        DateTime(2026, 11, 5),
      );
      expect(
        lease.defaultPaymentDate(2026, 10, today: today),
        DateTime(2026, 10, 10),
      );
      expect(
        lease.defaultPaymentDate(2026, 12, today: DateTime(2026, 12, 3)),
        DateTime(2026, 12, 3),
      );
    });
  });

  test('MimeMessage : en-têtes et pièce jointe', () {
    final raw = MimeMessage(
      to: const ['locataire@example.com'],
      bcc: const ['moi@example.com'],
      subject: 'Quittance de loyer - novembre 2026 é',
      body: 'Bonjour,\nCi-joint.',
      attachments: [
        MailAttachment(
          filename: 'q.pdf',
          mimeType: 'application/pdf',
          bytes: utf8.encode('%PDF-1.4'),
        ),
      ],
    ).build();
    expect(raw, contains('To: locataire@example.com'));
    expect(raw, contains('Bcc: moi@example.com'));
    expect(raw, contains('Subject: =?UTF-8?B?'));
    expect(raw, contains('filename="q.pdf"'));
  });

  group('Quittance', () {
    late SembastRepository<RentPayment> payments;
    late ReceiptService service;
    late SettingsRepository settingsRepo;
    late Lease lease;

    setUp(() async {
      final db = await newDatabaseFactoryMemory().openDatabase('test');
      final properties = SembastRepository(db, 'properties', Property.fromJson);
      final tenants = SembastRepository(db, 'tenants', Tenant.fromJson);
      final leases = SembastRepository(db, 'leases', Lease.fromJson);
      payments = SembastRepository(db, 'payments', RentPayment.fromJson);
      settingsRepo = SettingsRepository(db);

      await settingsRepo.save(
        const LandlordSettings(
          name: 'Jean Bailleur',
          address: '1 rue du Port',
          postalCode: '44000',
          city: 'Nantes',
        ),
      );
      await properties.save(
        Property(
          id: 'p1',
          name: 'T2 Centre',
          address: '12 rue Victor Hugo',
          postalCode: '44000',
          city: 'Nantes',
        ),
      );
      await tenants.save(
        Tenant(
          id: 't1',
          civility: 'Mme',
          firstName: 'Marie',
          lastName: 'Durand',
          email: 'marie@example.com',
        ),
      );
      lease = Lease(
        id: 'l1',
        propertyId: 'p1',
        tenantIds: const ['t1'],
        startDate: DateTime(2026, 1, 1),
        rentCents: 60000,
        chargesCents: 5000,
      );
      await leases.save(lease);

      service = ReceiptService(
        payments: payments,
        properties: properties,
        tenants: tenants,
        leases: leases,
        settings: settingsRepo,
        gmail: GmailService(settingsRepo),
      );
    });

    test(
      'validation sans Gmail : paiement enregistré, numéro annuel',
      () async {
        final landlord = await settingsRepo.get();
        final o1 = await service.validatePayment(
          lease: lease,
          landlord: landlord,
          year: 2026,
          month: 10,
        );
        final o2 = await service.validatePayment(
          lease: lease,
          landlord: landlord,
          year: 2026,
          month: 11,
        );
        expect(o1.sent, isFalse);
        expect(o1.error, isA<GmailException>());
        expect(o1.payment.receiptNumber, '2026-001');
        expect(o2.payment.receiptNumber, '2026-002');
        expect(o2.payment.paidCents, 65000);
        expect((await payments.getAll()).length, 2);
      },
    );

    test('génère un PDF valide, complet et partiel', () async {
      final landlord = await settingsRepo.get();
      final full = (await service.validatePayment(
        lease: lease,
        landlord: landlord,
        year: 2026,
        month: 11,
        sendEmail: false,
      )).payment;
      final data = await service.loadReceiptData(full);
      expect(data.fileName, 'Quittance_2026-11_Durand.pdf');
      final bytes = await buildReceiptPdf(data);
      expect(ascii.decode(bytes.sublist(0, 5)), '%PDF-');

      final partial = full.copyWith(paidCents: 30000);
      expect(partial.isPartial, isTrue);
      expect(partial.remainingCents, 35000);
      final pdf2 = await service.buildPdf(partial);
      expect(pdf2.length, greaterThan(1000));
    });

    test('sauvegarde : export puis import (toutes les entités)', () async {
      final db = await newDatabaseFactoryMemory().openDatabase('backup');
      final backup = BackupService(
        repositories: {
          propertyType: service.properties,
          tenantType: service.tenants,
          leaseType: service.leases,
          paymentType: payments,
        },
        settings: settingsRepo,
      );
      final json = await backup.exportJson();
      expect(jsonDecode(json)['formatVersion'], 2);

      final targetRepos = {
        for (final t in allEntityTypes)
          t: SembastRepository(db, t.store, t.fromJson),
      };
      final target = BackupService(
        repositories: targetRepos,
        settings: SettingsRepository(db),
      );
      await target.importJson(json);
      expect(
        (await targetRepos[propertyType]!.getAll())
            .cast<Property>()
            .single
            .name,
        'T2 Centre',
      );
      expect((await target.settings.get()).name, 'Jean Bailleur');
      expect(
        (await targetRepos[leaseType]!.getAll())
            .cast<Lease>()
            .single
            .totalCents,
        65000,
      );
      // Entités absentes du fichier : vides, sans erreur.
      expect(await targetRepos[companyType]!.getAll(), isEmpty);
    });
  });
}
