import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/modules/location/lease_document/lease_pdf.dart';
import 'package:gestion_locative/modules/location/models/lease.dart';
import 'package:gestion_locative/modules/location/models/tenant.dart';
import 'package:gestion_locative/modules/location/receipts/receipt_pdf.dart';
import 'package:gestion_locative/modules/patrimoine/models/building.dart';
import 'package:gestion_locative/modules/patrimoine/models/property.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    Intl.defaultLocale = 'fr_FR';
    await initializeDateFormatting('fr_FR');
  });

  const issuer = ReceiptIssuer(
    name: 'SCI Essai',
    address: '1 rue Test',
    postalCity: '75001 Paris',
    signatureCity: 'Paris',
    representative: 'Jean Gérant',
  );

  test('contrat complet : PDF valide, durée société 6 ans', () async {
    final lease = Lease(
      id: 'l',
      propertyId: 'p',
      tenantIds: const ['a', 'b'],
      startDate: DateTime(2026, 3, 15),
      rentCents: 80000,
      chargesCents: 5000,
      depositCents: 80000,
      irlQuarter: '4e trimestre 2025',
      irlValue: 145.47,
      paymentMethod: 'virement',
      tenseZone: true,
      referenceRentCents: 2500,
      worksDescription: 'Peintures refaites',
      specialConditions: 'Animaux acceptés',
    );
    final data = LeaseDocData(
      lease: lease,
      property: Property(
        id: 'p',
        name: 'T2 étage 1',
        address: '1 rue Test',
        postalCode: '75001',
        city: 'Paris',
        surface: 40.5,
        rooms: 2,
        heating: 'individuel',
        energyClass: 'D',
      ),
      building: Building(
        id: 'b',
        name: 'Immeuble',
        companyId: 'c',
        coOwnership: true,
        constructionYear: 1930,
      ),
      tenants: [
        Tenant(
          id: 'a',
          civility: 'M.',
          firstName: 'Paul',
          lastName: 'Durand',
          birthDate: DateTime(1990, 5, 2),
          birthPlace: 'Lyon',
        ),
        Tenant(id: 'b', firstName: 'Léa', lastName: 'Martin'),
      ],
      issuer: issuer,
      companyLandlord: true,
      companyForm: 'SCI',
    );
    expect(data.durationMonths, 72);
    expect(data.landlordName, 'SCI Essai');
    expect(data.fileName, 'Bail_T2tage1_Durand.pdf');
    final bytes = await buildLeasePdf(data);
    expect(ascii.decode(bytes.sublist(0, 5)), '%PDF-');
  });

  test('contrat incomplet (meublé, rien de renseigné) : blancs', () async {
    final data = LeaseDocData(
      lease: Lease(
        id: 'l',
        propertyId: 'p',
        tenantIds: const [],
        startDate: DateTime(2026),
        rentCents: 0,
      ),
      property: Property(id: 'p', name: 'Studio', furnished: true),
      tenants: const [],
      issuer: const ReceiptIssuer(
        name: '',
        address: '',
        postalCity: '',
        signatureCity: '',
      ),
    );
    expect(data.durationMonths, 12);
    final bytes = await buildLeasePdf(data);
    expect(bytes.length, greaterThan(1000));
  });

  test('nouveaux champs : aller-retour JSON et valeurs par défaut', () {
    final l = Lease(
      id: 'l',
      propertyId: 'p',
      tenantIds: const [],
      startDate: DateTime(2026),
      rentCents: 1,
      durationMonths: 36,
      irlValue: 145.47,
      chargesFlat: true,
      previousRentCents: 70000,
    );
    final back = Lease.fromJson(l.toJson());
    expect(back.durationMonths, 36);
    expect(back.irlValue, 145.47);
    expect(back.chargesFlat, isTrue);
    expect(back.previousRentCents, 70000);

    // Ancien bail sans ces clés : valeurs par défaut.
    final old = Lease.fromJson({
      'id': 'x',
      'propertyId': 'p',
      'startDate': '2025-01-01',
      'rentCents': 100,
    });
    expect(old.durationMonths, isNull);
    expect(old.tenseZone, isFalse);
    expect(old.irlQuarter, '');
    expect(
      old.effectiveDurationMonths(furnished: false, companyLandlord: false),
      36,
    );

    final t = Tenant.fromJson(
      Tenant(
        id: 't',
        lastName: 'X',
        birthDate: DateTime(1985, 1, 31),
        birthPlace: 'Nantes',
      ).toJson(),
    );
    expect(t.birthDate, DateTime(1985, 1, 31));
    expect(t.birthPlace, 'Nantes');

    final p = Property.fromJson(
      Property(id: 'p', name: 'L', hotWater: 'collective', door: '12').toJson(),
    );
    expect(p.hotWater, 'collective');
    expect(p.door, '12');
    expect(Property.fromJson({'id': 'q', 'name': 'Q'}).heating, '');
  });
}
