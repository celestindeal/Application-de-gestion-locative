import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/modules/location/lease_document/doc_model.dart';
import 'package:gestion_locative/modules/location/lease_document/lease_check.dart';
import 'package:gestion_locative/modules/location/lease_document/lease_doc_data.dart';
import 'package:gestion_locative/modules/location/lease_document/lease_text.dart';
import 'package:gestion_locative/modules/location/models/lease.dart';
import 'package:gestion_locative/modules/location/models/lease_contract.dart';
import 'package:gestion_locative/modules/location/models/tenant.dart';
import 'package:gestion_locative/modules/parametres/models/landlord_settings.dart';
import 'package:gestion_locative/modules/patrimoine/models/building.dart';
import 'package:gestion_locative/modules/patrimoine/models/lease_info.dart';
import 'package:gestion_locative/modules/patrimoine/models/property.dart';
import 'package:gestion_locative/modules/societes/models/company.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

// Données fictives. Cas de la spécification du générateur de bail (§9).

/// Paramètres : seule l'adresse Gmail sert encore (contrôle des e-mails).
const _landlord = LandlordSettings(email: 'bailleur@example.fr');

/// Fiche « Nom propre » : le bailleur personne physique.
final _me = Company(
  id: Company.personalId,
  name: 'Nom propre',
  kind: CompanyKind.personal,
  managerName: 'M. Paul Exemple',
  address: '1 rue des Essais',
  postalCode: '42000',
  city: 'Saint-Étienne',
  email: 'bailleur@example.fr',
  phone: '06 00 00 00 01',
);

final _fullFurniture = [
  for (final m in MinimalFurniture.values)
    FurnitureItem(minimal: m, label: m.label, condition: 'bon état'),
  const FurnitureItem(label: 'Canapé deux places', condition: 'neuf'),
  const FurnitureItem(label: 'Armoire', condition: 'bon état'),
];

Tenant _tenant(
  String id,
  String first,
  String last, {
  String civility = 'Mme',
  String email = '',
  bool student = false,
  bool scholarship = false,
}) => Tenant(
  id: id,
  civility: civility,
  firstName: first,
  lastName: last,
  email: email,
  phone: '06 00 00 00 99',
  birthDate: DateTime(1995, 4, 12),
  birthPlace: 'Lyon',
  student: student,
  scholarship: scholarship,
);

Building _building({
  String companyId = Company.personalId,
  int? year = 1970,
  bool tense = false,
  List<CoLandlord> co = const [],
  bool easement = false,
}) => Building(
  id: 'b',
  name: 'Résidence Exemple',
  companyId: companyId,
  address: '10 rue de l’Exemple',
  postalCode: '42100',
  city: 'Saint-Étienne',
  constructionYear: year,
  coOwnership: true,
  leaseInfo: BuildingLeaseInfo(
    collective: true,
    tenseZone: tense,
    rentControl: false,
    rentalPermit: RentalPermit.none,
    erpDate: DateTime(2026, 11, 20),
    coLandlords: co,
    mainResidenceEasement: easement,
  ),
);

Property _lot({
  bool furnished = true,
  String dpe = 'D',
  List<FurnitureItem>? furniture,
}) => Property(
  id: 'p',
  name: 'T2 étage 10',
  buildingId: 'b',
  address: '10 rue de l’Exemple',
  postalCode: '42100',
  city: 'Saint-Étienne',
  surface: 60,
  rooms: 2,
  floor: '10',
  door: '102',
  furnished: furnished,
  heating: 'individuel',
  hotWater: 'individuelle',
  energyClass: dpe,
  otherParts: 'balcon',
  equipment:
      'cuisine équipée (plaques, four, hotte), salle d’eau avec '
      'douche, WC séparé',
  privateAnnexes: 'cave n° 12',
  commonAreas: 'ascenseur, local vélos, local poubelles',
  itAccess: 'raccordement à la fibre optique, prise TV',
  leaseInfo: DwellingInfo(
    fiscalId: '421000000001',
    dpeDate: DateTime(2024, 3, 15),
    dpeNumber: '2442E0000000X',
    energyCostMinEuros: 900,
    energyCostMaxEuros: 1250,
    energyPriceYear: 2023,
    ceilingHeight: 2.5,
    electricityOver15Years: true,
    gas: GasInstallation.none,
    furniture: furniture ?? (furnished ? _fullFurniture : const []),
  ),
);

Lease _lease({
  List<String> tenants = const ['t1'],
  int rent = 77000,
  int charges = 10000,
  int deposit = 154000,
  int? duration,
  DateTime? start,
  String special = '',
  LeaseContract? contract,
}) => Lease(
  id: 'l',
  propertyId: 'p',
  tenantIds: tenants,
  startDate: start ?? DateTime(2027, 1, 1),
  rentCents: rent,
  chargesCents: charges,
  depositCents: deposit,
  durationMonths: duration,
  irlQuarter: '2e trimestre 2026',
  irlValue: 146.68,
  paymentMethod: 'virement bancaire',
  worksDescription: 'Néant',
  specialConditions: special,
  contract:
      contract ??
      LeaseContract(
        previousTenantRecent: false,
        signPlace: 'Saint-Étienne',
        signDate: DateTime(2026, 12, 10),
      ),
);

LeaseDocData _data({
  Lease? lease,
  Property? lot,
  Building? building,
  Company? company,
  List<Tenant>? tenants,
}) => LeaseDocData(
  lease: lease ?? _lease(),
  property: lot ?? _lot(),
  building: building ?? _building(),
  company: company ?? _me,
  tenants: tenants ?? [_tenant('t1', 'Anaïs', 'Exemple')],
  landlord: _landlord,
);

Company _sci({required bool family, CompanyKind kind = CompanyKind.sciIr}) =>
    Company(
      id: 'sci',
      name: 'SCI Les Essais',
      kind: kind,
      siren: '123456789',
      address: '5 place du Test',
      postalCode: '42000',
      city: 'Saint-Étienne',
      managerName: 'Paul Exemple',
      email: 'sci@example.fr',
      capitalCents: 100000,
      rcsCity: 'Saint-Étienne',
      managerAuthority: 'l’article 15 des statuts',
      familyCompany: family,
    );

List<LeaseIssue> _blocking(LeaseDocData d) =>
    checkLease(d).where((i) => i.blocking).toList();
List<LeaseIssue> _warnings(LeaseDocData d) =>
    checkLease(d).where((i) => !i.blocking).toList();

String _text(DocFile f) => [
  for (final b in f.blocks)
    switch (b) {
      DocTitle(:final text) => text,
      DocCentered(:final text) => text,
      DocSection(:final text) => text,
      DocSub(:final text) => text,
      DocField(:final label, :final value) => '$label : $value',
      DocPara(:final text) => text,
      DocBullet(:final text) => text,
      DocSignatures(:final signers, :final intro) =>
        '$intro\n${signers.map((s) => '${s.title} ${s.name}').join(' | ')}',
      DocTable(:final rows) => rows.map((r) => r.join(' ; ')).join('\n'),
      DocPageBreak() => '',
    },
].join('\n').replaceAll(RegExp('[  ]'), ' ');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    Intl.defaultLocale = 'fr_FR';
    await initializeDateFormatting('fr_FR');
  });

  group('cas 1 : meublé, nom propre, 1 bailleur', () {
    test('données incomplètes (comme le PDF de test) : génération bloquée', () {
      final d = _data(
        lot: Property(
          id: 'p',
          name: 'T2',
          buildingId: 'b',
          address: '10 rue de l’Exemple',
          postalCode: '42100',
          city: 'Saint-Étienne',
          surface: 60,
          rooms: 2,
          floor: '10',
          furnished: true,
        ),
        lease: Lease(
          id: 'l',
          propertyId: 'p',
          tenantIds: const ['t1'],
          startDate: DateTime(2027, 1, 1),
          rentCents: 77000,
          chargesCents: 10000,
          depositCents: 154000,
        ),
        tenants: [
          _tenant('t1', 'Anaïs', 'Exemple', email: 'bailleur@example.fr'),
        ],
      );
      final msgs = _blocking(d).map((i) => i.message).join('\n');
      for (final expected in [
        'Identifiant fiscal',
        'Classe énergie',
        "dépenses annuelles d'énergie",
        'Chauffage',
        'Eau chaude',
        'Inventaire du mobilier',
        'Mode de paiement',
        'IRL',
        "e-mail de Anaïs EXEMPLE est celui du bailleur",
      ]) {
        expect(msgs, contains(expected));
      }
    });

    test('données complètes : bail conforme annexe 2, 1 an, DG ≤ 2 mois', () {
      final d = _data();
      expect(_blocking(d), isEmpty);
      expect(d.durationMonths, 12);
      expect(d.depositCapCents, 154000);
      final t = _text(leaseDocFile(d));
      expect(t, contains('titre Ier bis'));
      expect(t, contains('annexe 2 du décret n° 2015-587'));
      expect(t, contains('Durée du contrat : 1 an'));
      expect(t, contains('Identifiant fiscal du logement : 421000000001'));
      expect(t, contains('entre 900 € et 1 250 € par an'));
      expect(t, contains('INVENTAIRE ET ÉTAT DÉTAILLÉ DU MOBILIER'));
      expect(t, isNot(contains('___')));
      final keys = annexChecklist(d).map((a) => a.key).toSet();
      expect(
        keys,
        containsAll([
          'dpe',
          'erp',
          'electricite',
          'amiante',
          'reglement',
          'edl',
          'notice',
        ]),
      );
    });

    test('DG supérieur à 2 mois : bloqué', () {
      final d = _data(lease: _lease(deposit: 160000));
      expect(
        _blocking(d).map((i) => i.message).join(),
        contains('supérieur au plafond'),
      );
    });

    test('meuble obligatoire manquant : bloqué', () {
      final d = _data(lot: _lot(furniture: _fullFurniture.skip(1).toList()));
      expect(_blocking(d).map((i) => i.message).join(), contains('literie'));
    });
  });

  test(
    'cas 2 : vide, nom propre, couple : 3 ans, 2 signatures, 3 exemplaires',
    () {
      final d = _data(
        lot: _lot(furnished: false),
        building: _building(
          co: const [
            CoLandlord(
              name: 'Mme Claire Exemple',
              address:
                  '1 rue des Essais, '
                  '42000 Saint-Étienne',
            ),
          ],
        ),
        lease: _lease(deposit: 77000),
      );
      expect(_blocking(d), isEmpty);
      expect(d.durationMonths, 36);
      expect(d.landlords, hasLength(2));
      expect(d.copies, 3);
      final t = _text(leaseDocFile(d));
      expect(t, contains('reconduit tacitement pour 3 ans'));
      expect(t, contains('préavis de trois mois'));
      expect(t, contains('3 exemplaires originaux'));
      expect(t, contains('Le bailleur Mme Claire Exemple'));
      // DG de 2 mois en vide : bloqué.
      expect(_blocking(_data(lot: _lot(furnished: false))), isNotEmpty);
    },
  );

  test(
    'cas 3 : meublé, SCI non familiale : 1 an, caution refusée, Visale OK',
    () {
      final sci = _sci(family: false);
      final building = _building(companyId: 'sci');
      final withCaution = _data(
        company: sci,
        building: building,
        lease: _lease(
          contract: LeaseContract(
            previousTenantRecent: false,
            signPlace: 'Saint-Étienne',
            signDate: DateTime(2026, 12, 10),
            guarantee: GuaranteeType.person,
            guarantorName: 'M. Jean Garant',
            guarantorAddress: '3 rue Caution, 69000 Lyon',
            guarantorMaxCents: 2000000,
          ),
        ),
      );
      expect(
        _blocking(withCaution).map((i) => i.message).join(),
        contains('ne peut pas exiger de caution personne physique'),
      );
      final visale = _data(
        company: sci,
        building: building,
        lease: _lease(
          contract: LeaseContract(
            previousTenantRecent: false,
            signPlace: 'Saint-Étienne',
            signDate: DateTime(2026, 12, 10),
            guarantee: GuaranteeType.visale,
            guaranteeOrganization: 'V000000000',
          ),
        ),
      );
      expect(_blocking(visale), isEmpty);
      expect(visale.durationMonths, 12);
      expect(
        _warnings(visale).map((i) => i.message).join(),
        contains("SCI à l'IR qui loue en meublé"),
      );
      final t = _text(leaseDocFile(visale));
      expect(t, contains('Pour SCI Les Essais, son gérant Paul Exemple'));
      expect(t, contains('garantie Visale'));
    },
  );

  test('cas 4 : vide, SCI non familiale : 6 ans forcés, 3 ans bloqué', () {
    final ok = _data(
      company: _sci(family: false, kind: CompanyKind.sciIs),
      building: _building(companyId: 'sci'),
      lot: _lot(furnished: false),
      lease: _lease(deposit: 77000),
    );
    expect(_blocking(ok), isEmpty);
    expect(ok.durationMonths, 72);
    expect(
      _text(leaseDocFile(ok)),
      contains(
        'ne peut pas donner congé pour '
        'reprendre',
      ),
    );
    final short = _data(
      company: _sci(family: false, kind: CompanyKind.sciIs),
      building: _building(companyId: 'sci'),
      lot: _lot(furnished: false),
      lease: _lease(deposit: 77000, duration: 36),
    );
    expect(
      _blocking(short).map((i) => i.message).join(),
      contains('inférieure au minimum de 6 ans'),
    );
  });

  test('cas 5 : DPE G bloqué ; DPE F avertissement et révision supprimée', () {
    expect(
      _blocking(_data(lot: _lot(dpe: 'G'))).map((i) => i.message).join(),
      contains('DPE classé G'),
    );
    final f = _data(lot: _lot(dpe: 'F'));
    expect(_blocking(f), isEmpty);
    expect(_warnings(f).map((i) => i.message).join(), contains('DPE classé F'));
    final t = _text(leaseDocFile(f));
    expect(t, contains('ne peut faire l’objet ni d’une révision'));
    expect(t, isNot(contains('trimestre de référence de l')));
  });

  test('cas 6 : colocation à 2 : clause de solidarité et limite de 6 mois', () {
    final d = _data(
      lot: _lot(furnished: false),
      lease: _lease(tenants: const ['t1', 't2'], deposit: 77000),
      tenants: [
        _tenant('t1', 'Anaïs', 'Exemple'),
        _tenant('t2', 'Lucas', 'Essai', civility: 'M.'),
      ],
    );
    expect(_blocking(d), isEmpty);
    final t = _text(leaseDocFile(d));
    expect(t, contains('solidairement et indivisiblement'));
    expect(t, contains('six mois après la date d’effet du congé'));
  });

  test('cas 7 : « prélèvement automatique obligatoire » : avertissement', () {
    final d = _data(
      lease: _lease(special: 'Prélèvement automatique obligatoire.'),
    );
    expect(
      _warnings(d).map((i) => i.message).join(),
      contains('prélèvement automatique'),
    );
  });

  test('clause résolutoire obligatoire reprise mot pour mot', () {
    final t = _text(leaseDocFile(_data()));
    expect(
      t,
      contains(
        'Le contrat de location est résilié de plein droit pour défaut de '
        'paiement du loyer ou des charges aux termes convenus ou pour non '
        'versement du dépôt de garantie. La clause de résiliation de plein '
        'droit ne produit effet que six semaines après la date d’un '
        'commandement de payer demeuré infructueux.',
      ),
    );
  });

  test('aller-retour JSON des informations du contrat', () {
    final lease = _lease(
      contract: LeaseContract(
        guarantee: GuaranteeType.person,
        guarantorName: 'X',
        guarantorMaxCents: 100,
        previousTenantRecent: true,
        previousRentPaidDate: DateTime(2026, 5, 1),
        signDate: DateTime(2026, 12, 10),
        providedAnnexes: const ['dpe'],
      ),
    );
    final back = Lease.fromJson(
      jsonDecode(jsonEncode(lease.toJson())) as Map<String, Object?>,
    );
    expect(back.contract.toJson(), lease.contract.toJson());
    final lot = _lot();
    expect(
      Property.fromJson(
        jsonDecode(jsonEncode(lot.toJson())) as Map<String, Object?>,
      ).leaseInfo.toJson(),
      lot.leaseInfo.toJson(),
    );
    final b = _building(
      co: const [CoLandlord(name: 'A', address: 'B')],
    );
    expect(
      Building.fromJson(
        jsonDecode(jsonEncode(b.toJson())) as Map<String, Object?>,
      ).leaseInfo.toJson(),
      b.leaseInfo.toJson(),
    );
    // Anciennes données sans ces clés : valeurs par défaut.
    expect(
      Lease.fromJson(const {'id': 'x', 'propertyId': 'p'})
          .contract
          .rentRevision,
      isTrue,
    );
  });

  test('rendus PDF et RTF', () async {
    final f = leaseDocFile(_data());
    final pdf = await renderPdf(f);
    expect(String.fromCharCodes(pdf.take(4)), '%PDF');
    final rtf = String.fromCharCodes(renderRtf(f));
    expect(rtf, startsWith(r'{\rtf1'));
    expect(rtf, contains(r'\u233?')); // « é »
  });

  // Exemples à relire : LEASE_SAMPLES_DIR=<dossier> flutter test
  // test/lease_contract_test.dart
  test('génération des exemples', () async {
    final dir = Platform.environment['LEASE_SAMPLES_DIR'];
    if (dir == null) return;
    final out = Directory(dir)..createSync(recursive: true);
    final caution = LeaseContract(
      previousTenantRecent: true,
      previousRentPaidDate: DateTime(2026, 9, 1),
      previousRentRevisionDate: DateTime(2026, 1, 1),
      signPlace: 'Saint-Étienne',
      signDate: DateTime(2026, 12, 10),
      guarantee: GuaranteeType.person,
      guarantorName: 'M. Jean Garant',
      guarantorAddress: '3 rue de la Caution, 69000 Lyon',
      guarantorMaxCents: 2772000,
      guarantorOpenEnded: false,
      guarantorDuration: '3 ans à compter de la prise d’effet du bail',
    );
    final samples = <String, LeaseDocData>{
      '1_meuble_nom_propre_INCOMPLET': _data(
        lot: Property(
          id: 'p',
          name: 'T2',
          buildingId: 'b',
          address: '10 rue de l’Exemple',
          postalCode: '42100',
          city: 'Saint-Étienne',
          surface: 60,
          rooms: 2,
          floor: '10',
          furnished: true,
        ),
        lease: Lease(
          id: 'l',
          propertyId: 'p',
          tenantIds: const ['t1'],
          startDate: DateTime(2027, 1, 1),
          rentCents: 77000,
          chargesCents: 10000,
          depositCents: 154000,
        ),
        tenants: [
          _tenant('t1', 'Anaïs', 'Exemple', email: 'bailleur@example.fr'),
        ],
      ),
      '1_meuble_nom_propre': _data(),
      '2_vide_nom_propre_couple_caution': _data(
        lot: _lot(furnished: false),
        building: _building(
          co: const [
            CoLandlord(
              name: 'Mme Claire Exemple',
              address: '1 rue des Essais, 42000 Saint-Étienne',
            ),
          ],
        ),
        lease: Lease(
          id: 'l',
          propertyId: 'p',
          tenantIds: const ['t1'],
          startDate: DateTime(2027, 1, 15),
          rentCents: 77000,
          chargesCents: 10000,
          depositCents: 77000,
          previousRentCents: 75000,
          irlQuarter: '2e trimestre 2026',
          irlValue: 146.68,
          paymentMethod: 'virement bancaire',
          worksDescription: 'Réfection des peintures du séjour',
          contract: caution.copyWith(),
        ),
      ),
      '3_meuble_SCI_non_familiale_caution_REFUSEE': _data(
        company: _sci(family: false),
        building: _building(companyId: 'sci'),
        lease: _lease(
          contract: LeaseContract(
            previousTenantRecent: false,
            signPlace: 'Saint-Étienne',
            signDate: DateTime(2026, 12, 10),
            guarantee: GuaranteeType.person,
            guarantorName: 'M. Jean Garant',
            guarantorAddress: '3 rue de la Caution, 69000 Lyon',
            guarantorMaxCents: 2772000,
          ),
        ),
      ),
      '3_meuble_SCI_non_familiale_Visale': _data(
        company: _sci(family: false),
        building: _building(companyId: 'sci'),
        lease: _lease(
          contract: LeaseContract(
            previousTenantRecent: false,
            signPlace: 'Saint-Étienne',
            signDate: DateTime(2026, 12, 10),
            guarantee: GuaranteeType.visale,
            guaranteeOrganization: 'visa n° V000000000',
          ),
        ),
      ),
      '4_vide_SCI_non_familiale_6_ans': _data(
        company: _sci(family: false, kind: CompanyKind.sciIs),
        building: _building(companyId: 'sci'),
        lot: _lot(furnished: false),
        lease: _lease(deposit: 77000),
      ),
      '4_vide_SCI_non_familiale_3_ans_REFUSE': _data(
        company: _sci(family: false, kind: CompanyKind.sciIs),
        building: _building(companyId: 'sci'),
        lot: _lot(furnished: false),
        lease: _lease(deposit: 77000, duration: 36),
      ),
      '5_vide_SCI_familiale_DPE_F': _data(
        company: _sci(family: true),
        building: _building(companyId: 'sci', tense: true),
        lot: _lot(furnished: false, dpe: 'F'),
        lease: _lease(deposit: 77000),
      ),
      '5_DPE_G_REFUSE': _data(lot: _lot(dpe: 'G')),
      '6_vide_colocation_zone_tendue': _data(
        lot: _lot(furnished: false),
        building: _building(tense: true),
        lease: _lease(tenants: const ['t1', 't2'], deposit: 77000),
        tenants: [
          _tenant('t1', 'Anaïs', 'Exemple'),
          _tenant('t2', 'Lucas', 'Essai', civility: 'M.'),
        ],
      ),
      '7_clause_interdite': _data(
        lease: _lease(
          special:
              'Prélèvement automatique obligatoire. Les animaux sont '
              'acceptés.',
        ),
      ),
    };
    final report = StringBuffer('# Contrôle des baux d’exemple\n\n');
    for (final e in samples.entries) {
      final d = e.value;
      final issues = checkLease(d);
      final blocking = issues.where((i) => i.blocking).toList();
      report
        ..writeln('## ${e.key}\n')
        ..writeln(
          blocking.isEmpty
              ? '**Généré** (${durationLabel(d.durationMonths)}, '
                    'DG max ${d.depositCapCents ~/ 100} €)'
              : '**Génération bloquée** (${blocking.length} point(s))',
        )
        ..writeln();
      for (final i in issues) {
        report.writeln(
          '- ${i.blocking ? '⛔' : '⚠️'} [${i.target.label}] '
          '${i.message}',
        );
      }
      report.writeln();
      if (blocking.isNotEmpty) continue;
      final f = leaseDocFile(d);
      File('${out.path}/${e.key}.pdf').writeAsBytesSync(await renderPdf(f));
      File('${out.path}/${e.key}.rtf').writeAsBytesSync(renderRtf(f));
      if (d.lease.contract.guarantee == GuaranteeType.person) {
        final g = guaranteeActDocFile(d);
        File('${out.path}/${e.key}_acte_caution.pdf')
            .writeAsBytesSync(await renderPdf(g));
      }
      report.writeln('Pièces à joindre :\n');
      for (final a in annexChecklist(d)) {
        report.writeln(
          '- ${a.label}${a.detail.isEmpty ? '' : ' (${a.detail})'}',
        );
      }
      report.writeln();
    }
    File('${out.path}/CONTROLES.md').writeAsStringSync(report.toString());
  });
}
