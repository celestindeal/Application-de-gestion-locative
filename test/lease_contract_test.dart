import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/modules/location/lease_document/doc_model.dart';
import 'package:gestion_locative/modules/location/lease_document/irl.dart';
import 'package:gestion_locative/modules/location/lease_document/lease_check.dart';
import 'package:gestion_locative/modules/location/lease_document/lease_doc_data.dart';
import 'package:gestion_locative/modules/location/lease_document/lease_text.dart';
import 'package:gestion_locative/modules/location/models/lease.dart';
import 'package:gestion_locative/modules/location/receipts/receipt_pdf.dart';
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

/// Notice d'information de test (le vrai texte est dans assets/lease/).
const _notice = '''
// commentaire ignoré
# NOTICE D'INFORMATION
## 1. Établissement du contrat
Texte de la notice.
- une puce
''';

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
  address: '138 rue de la Richelandière',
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
  String heating = 'individuel',
  String heatingSplit = '',
  String equipment = 'hotte aspirante',
  List<DwellingEquipment> equipmentItems = const [
    DwellingEquipment.kitchen,
    DwellingEquipment.showerRoom,
    DwellingEquipment.separateWc,
  ],
  DateTime? dpeDate,
  GasInstallation gas = GasInstallation.none,
  int? gasYear,
  bool? electricityOld = true,
  int? electricityYear,
}) => Property(
  id: 'p',
  name: 'T2 étage 10',
  buildingId: 'b',
  address: '138 rue de la Richelandière',
  postalCode: '42100',
  city: 'Saint-Étienne',
  surface: 60,
  rooms: 2,
  floor: '10',
  door: '102',
  furnished: furnished,
  heating: heating,
  hotWater: 'individuelle',
  energyClass: dpe,
  otherParts: 'balcon',
  equipment: equipment,
  privateAnnexes: 'cave n° 12',
  commonAreas: 'ascenseur, local vélos, local poubelles',
  itAccess: 'raccordement à la fibre optique, prise TV',
  leaseInfo: DwellingInfo(
    fiscalId: '421000000001',
    heatingSplit: heatingSplit,
    equipmentItems: equipmentItems,
    dpeDate: dpeDate ?? DateTime(2024, 3, 15),
    dpeNumber: '2442E0000000X',
    energyCostMinEuros: 900,
    energyCostMaxEuros: 1250,
    energyPriceYear: 2023,
    ceilingHeight: 2.5,
    electricityOver15Years: electricityOld,
    electricityInstallationYear: electricityYear,
    gas: gas,
    gasInstallationYear: gasYear,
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
  String irl = '3e trimestre 2026',
  String payment = 'virement bancaire',
  bool chargesFlat = false,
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
  irlQuarter: irl,
  irlValue: 146.68,
  paymentMethod: payment,
  chargesFlat: chargesFlat,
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
  String notice = _notice,
}) => LeaseDocData(
  lease: lease ?? _lease(),
  property: lot ?? _lot(),
  building: building ?? _building(),
  company: company ?? _me,
  tenants: tenants ?? [_tenant('t1', 'Anaïs', 'Exemple')],
  landlord: _landlord,
  notice: notice,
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
        "Éléments d'équipement",
        'Installation de gaz',
        'Installation électrique',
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
      // L'inventaire relève du futur module : le bail y renvoie seulement.
      expect(t, isNot(contains('INVENTAIRE ET ÉTAT DÉTAILLÉ DU MOBILIER')));
      expect(t, contains('inventaire et état détaillé du mobilier annexé'));
      expect(
        t,
        contains('Un état des lieux, un inventaire et un état détaillé du'),
      );
      expect(
        t,
        contains(
          "Éléments d'équipements du logement : cuisine équipée, salle "
          'd’eau avec douche, WC séparés, hotte aspirante',
        ),
      );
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
      expect(keys, isNot(contains('gaz')));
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

  test(
    'rubriques facultatives : étage et porte vides, « Néant » par défaut',
    () {
      final lot = Property.fromJson({
        ..._lot().toJson(),
        'floor': '',
        'door': '',
        'otherParts': '',
        'privateAnnexes': '',
        'commonAreas': '',
        'itAccess': '',
      });
      final lease = Lease.fromJson({
        ..._lease().toJson(),
        'worksDescription': '',
      });
      final d = _data(lot: lot, lease: lease);
      expect(_blocking(d), isEmpty);
      final w = _warnings(d).map((i) => i.message).join('\n');
      expect(w, contains('« Néant » imprimé faute d’information'));
      expect(w, contains('autres parties du logement'));
      expect(w, contains('travaux depuis le dernier contrat'));
      final t = _text(leaseDocFile(d));
      expect(t, contains('Autres parties du logement : Néant'));
      expect(
        t,
        contains(
          'Localisation du logement : 138 rue de la Richelandière, 42100 '
          'Saint-Étienne\n',
        ),
      );
      // Renseignés : plus d'avertissement.
      expect(
        _warnings(_data()).map((i) => i.message).join('\n'),
        isNot(contains('Néant')),
      );
    },
  );

  test('bail précédent du lot : dernier loyer proposé', () {
    final current = _lease(start: DateTime(2027, 1, 1));
    LeaseDocData withPrevious(DateTime? end) => LeaseDocData(
      lease: current,
      property: _lot(),
      building: _building(),
      company: _me,
      tenants: [_tenant('t1', 'Anaïs', 'Exemple')],
      landlord: _landlord,
      notice: _notice,
      previousLease: Lease(
        id: 'old',
        propertyId: 'p',
        tenantIds: const ['t0'],
        startDate: DateTime(2023, 1, 1),
        endDate: end,
        rentCents: 72000,
      ),
    );
    expect(_data().previousTenantRecentSuggestion, isNull);
    final recent = withPrevious(DateTime(2026, 10, 31));
    expect(recent.previousTenantRecentSuggestion, isTrue);
    expect(recent.previousLeaseEnd, DateTime(2026, 10, 31));
    expect(
      withPrevious(DateTime(2025, 5, 31)).previousTenantRecentSuggestion,
      isFalse,
    );
    // Sans date de fin : parti la veille de l'entrée du nouveau locataire.
    expect(withPrevious(null).previousLeaseEnd, DateTime(2026, 12, 31));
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

  test('montants ≥ 1 000 € : pas d’espace U+202F (absente de Roboto)', () {
    String raw(List<DocBlock> blocks) => blocks
        .map(
          (b) => switch (b) {
            DocField(:final label, :final value) => '$label$value',
            DocPara(:final text) => text,
            DocBullet(:final text) => text,
            DocTable(:final rows) => rows.expand((r) => r).join(),
            _ => '',
          },
        )
        .join('\n');
    final blocks = leaseDocFile(_data()).blocks;
    expect(raw(blocks), contains('\u202F'));
    final safe = raw([for (final b in blocks) pdfSafeBlock(b)]);
    expect(safe, isNot(contains('\u202F')));
    expect(safe, contains('1\u00A0540,00'));
    expect(pdfMoney(154000), isNot(contains('\u202F')));
  });

  group('1. cohérence des dates', () {
    LeaseContract signed(DateTime sign, {bool confirmed = false}) =>
        LeaseContract(
          previousTenantRecent: false,
          signPlace: 'Saint-Étienne',
          signDate: sign,
          backdatedConfirmed: confirmed,
        );

    test('prise d’effet avant la signature : bloqué, sauf confirmation', () {
      final d = _data(
        lease: _lease(
          start: DateTime(2026, 12, 1),
          contract: signed(DateTime(2026, 12, 10)),
        ),
      );
      expect(
        _blocking(d).map((i) => i.message).join(),
        contains('avant la signature'),
      );
      final ok = _data(
        lease: _lease(
          start: DateTime(2026, 12, 1),
          contract: signed(DateTime(2026, 12, 10), confirmed: true),
        ),
      );
      expect(_blocking(ok), isEmpty);
      expect(
        _warnings(ok).map((i) => i.message).join(),
        contains('régularisé a posteriori'),
      );
      // Même jour : pas d'alerte.
      final same = _data(
        lease: _lease(
          start: DateTime(2026, 12, 10),
          contract: signed(DateTime(2026, 12, 10, 15)),
        ),
      );
      expect(
        checkLease(same).where((i) => i.message.contains('signature du')),
        isEmpty,
      );
    });

    test('DPE postérieur à la signature : bloqué', () {
      final d = _data(lot: _lot(dpeDate: DateTime(2026, 12, 11)));
      expect(
        _blocking(d).map((i) => i.message).join(),
        contains('après la signature'),
      );
    });

    test('trimestre IRL : dernier publié à la signature', () {
      expect(
        IrlQuarter.latestPublished(DateTime(2026, 12, 10)).label,
        '3e trimestre 2026',
      );
      expect(
        IrlQuarter.latestPublished(DateTime(2026, 10, 5)).label,
        '2e trimestre 2026',
      );
      expect(
        IrlQuarter.latestPublished(DateTime(2027, 2, 1)).label,
        '4e trimestre 2026',
      );
      expect(
        IrlQuarter.latestPublished(DateTime(2027, 1, 5)).label,
        '3e trimestre 2026',
      );
      for (final raw in [
        '2e trimestre 2026',
        'T2 2026',
        '2ème trimestre 2026',
        'IRL du deuxième trimestre 2026',
      ]) {
        expect(IrlQuarter.parse(raw), const IrlQuarter(2026, 2), reason: raw);
      }
      expect(IrlQuarter.parse('1er trimestre 2025'), const IrlQuarter(2025, 1));
      expect(IrlQuarter.parse('n’importe quoi'), isNull);
      // Proposé par défaut.
      expect(_data().suggestedIrlQuarter.label, '3e trimestre 2026');
      // Ancien trimestre : avertissement.
      final old = _data(lease: _lease(irl: '2e trimestre 2026'));
      expect(_blocking(old), isEmpty);
      expect(
        _warnings(old).map((i) => i.message).join(),
        contains('le dernier trimestre publié par l’INSEE est le 3e trimestre'),
      );
      // Trimestre pas encore publié (bail de 2025 avec l'IRL du T2 2026).
      final future = _data(
        lease: _lease(
          start: DateTime(2025, 9, 1),
          contract: signed(DateTime(2025, 8, 25)),
          irl: '2e trimestre 2026',
        ),
        lot: _lot(dpeDate: DateTime(2024, 3, 15)),
      );
      expect(
        _blocking(future).map((i) => i.message).join(),
        contains('pas encore publié'),
      );
      expect(
        checkLease(_data()).where((i) => i.message.contains('IRL')),
        isEmpty,
      );
    });
  });

  test('2. répartition du chauffage collectif : liste ou texte précis', () {
    String msgs(String split) => _blocking(
      _data(
        lot: _lot(heating: 'collectif', heatingSplit: split),
      ),
    ).map((i) => i.message).join();
    expect(msgs('répartition'), contains('Chauffage collectif'));
    expect(msgs(''), contains('Chauffage collectif'));
    expect(msgs(heatingSplitOptions.first), isNot(contains('Chauffage')));
    expect(
      msgs('au prorata des m² chauffés, compteur de calories'),
      isNot(contains('Chauffage')),
    );
    final t = _text(
      leaseDocFile(
        _data(
          lot: _lot(heating: 'collectif', heatingSplit: heatingSplitOptions[0]),
        ),
      ),
    );
    expect(
      t,
      contains(
        'collectif – modalités de répartition de la consommation du '
        'locataire : selon les tantièmes de chauffage du règlement de '
        'copropriété',
      ),
    );
  });

  test('3. éléments d’équipement : jamais vides ni « Néant »', () {
    for (final lot in [
      _lot(equipment: '', equipmentItems: const []),
      _lot(equipment: 'Néant', equipmentItems: const []),
      _lot(equipment: 'néant.', equipmentItems: const []),
    ]) {
      expect(
        _blocking(_data(lot: lot)).map((i) => i.message).join(),
        contains("Éléments d'équipement"),
      );
    }
    // Texte libre seul : accepté, mais il faut cocher cuisine et sanitaires.
    final free = _data(
      lot: _lot(equipment: 'cuisine, salle d’eau', equipmentItems: const []),
    );
    expect(_blocking(free), isEmpty);
    expect(
      _warnings(free).map((i) => i.message).join(),
      contains('cuisine et un équipement sanitaire'),
    );
    expect(
      _warnings(_data()).where((i) => i.message.contains('équipement')),
      isEmpty,
    );
  });

  test('4. destination des locaux et servitude de résidence principale', () {
    final t = _text(leaseDocFile(_data()));
    expect(t, contains('Usage d’habitation à titre de résidence principale'));
    expect(t, isNot(contains('servitude de résidence principale')));
    final mixed = _text(
      leaseDocFile(
        _data(
          lease: _lease(
            contract: LeaseContract(
              previousTenantRecent: false,
              signPlace: 'Saint-Étienne',
              signDate: DateTime(2026, 12, 10),
              mixedUse: true,
            ),
          ),
          building: _building(easement: true),
        ),
      ),
    );
    expect(
      mixed,
      contains(
        'Usage mixte professionnel et d’habitation à titre de résidence '
        'principale',
      ),
    );
    expect(
      mixed,
      contains(
        'Logement soumis à la servitude de résidence principale '
        '(art. L. 151-14-1 du code de l’urbanisme)',
      ),
    );
  });

  test('5. notice d’information jointe à la fin du bail', () {
    final f = leaseDocFile(_data());
    final t = _text(f);
    expect(t.indexOf("NOTICE D'INFORMATION"), greaterThan(t.indexOf('XI.')));
    expect(t, contains('Texte de la notice.'));
    expect(t, isNot(contains('commentaire ignoré')));
    expect(f.blocks.whereType<DocPageBreak>(), isNotEmpty);
    // Sans notice : génération bloquée.
    for (final n in ['', '// seulement des commentaires\n']) {
      expect(
        _blocking(_data(notice: n)).map((i) => i.message).join(),
        contains('Notice d’information'),
      );
    }
    // Le fichier de ressources existe et est déclaré.
    expect(File('assets/lease/notice_information.txt').existsSync(), isTrue);
    expect(File('pubspec.yaml').readAsStringSync(), contains('assets/lease/'));
  });

  test('6. diagnostics gaz et électricité seulement au-delà de 15 ans', () {
    Set<String> keys(Property lot) =>
        annexChecklist(_data(lot: lot)).map((a) => a.key).toSet();
    // Signature le 10/12/2026.
    expect(
      keys(_lot(gas: GasInstallation.present, gasYear: 2000)),
      contains('gaz'),
    );
    expect(
      keys(_lot(gas: GasInstallation.present, gasYear: 2020)),
      isNot(contains('gaz')),
    );
    expect(keys(_lot(gas: GasInstallation.old)), contains('gaz'));
    expect(keys(_lot(gas: GasInstallation.none)), isNot(contains('gaz')));
    expect(
      keys(_lot(electricityOld: null, electricityYear: 2015)),
      isNot(contains('electricite')),
    );
    expect(
      keys(_lot(electricityOld: null, electricityYear: 2011)),
      contains('electricite'),
    );
    expect(keys(_lot(electricityOld: false)), isNot(contains('electricite')));
    // Non renseigné : bloqué.
    expect(
      _blocking(_data(lot: _lot(gas: GasInstallation.unknown)))
          .map((i) => i.message)
          .join(),
      contains('Installation de gaz'),
    );
    expect(
      _blocking(_data(lot: _lot(gas: GasInstallation.present)))
          .map((i) => i.message)
          .join(),
      contains('année d’installation'),
    );
    expect(
      _blocking(_data(lot: _lot(electricityOld: null)))
          .map((i) => i.message)
          .join(),
      contains('Installation électrique'),
    );
    final t = _text(leaseDocFile(_data(lot: _lot(gas: GasInstallation.none))));
    expect(t, isNot(contains("installation intérieure de gaz")));
    expect(t, contains("installation intérieure d'électricité"));
  });

  test('7. « Montant du forfait de charges » et mode de paiement', () {
    final flat = _text(leaseDocFile(_data(lease: _lease(chargesFlat: true))));
    expect(flat, contains('2. Montant du forfait de charges'));
    expect(flat, isNot(contains('Montant des forfait')));
    expect(
      _text(leaseDocFile(_data())),
      contains('2. Montant des provisions sur charges'),
    );
    expect(
      _text(leaseDocFile(_data())),
      contains(
        'Mode de paiement : '
        'virement bancaire',
      ),
    );
    // Espèces au-delà de 1 000 € par mois : avertissement.
    final cash = _data(
      lease: _lease(payment: paymentMethodOptions[2], rent: 95000),
    );
    expect(
      _warnings(cash).map((i) => i.message).join(),
      contains('Paiement en espèces'),
    );
    expect(
      _warnings(
        _data(lease: _lease(payment: paymentMethodOptions[2], rent: 50000)),
      ).where((i) => i.message.contains('espèces')),
      isEmpty,
    );
  });

  test('8. dernier loyer du précédent locataire toujours affiché', () {
    expect(
      _text(leaseDocFile(_data())),
      contains(
        'c) Informations relatives au loyer du dernier locataire :\n'
        'Sans objet (pas de précédent locataire ou départ depuis plus de '
        '18 mois).',
      ),
    );
    final recent = _data(
      lease: Lease(
        id: 'l',
        propertyId: 'p',
        tenantIds: const ['t1'],
        startDate: DateTime(2027, 1, 1),
        rentCents: 77000,
        chargesCents: 10000,
        depositCents: 154000,
        previousRentCents: 75000,
        irlQuarter: '3e trimestre 2026',
        irlValue: 146.68,
        paymentMethod: 'virement bancaire',
        worksDescription: 'Néant',
        contract: LeaseContract(
          previousTenantRecent: true,
          previousRentPaidDate: DateTime(2026, 9, 1),
          previousRentRevisionDate: DateTime(2026, 1, 1),
          signPlace: 'Saint-Étienne',
          signDate: DateTime(2026, 12, 10),
        ),
      ),
    );
    expect(_blocking(recent), isEmpty);
    final t = _text(leaseDocFile(recent));
    expect(
      t,
      contains(
        'montant du dernier loyer acquitté par le précédent locataire : '
        '750,00 € hors charges',
      ),
    );
    expect(t, contains('date de versement : 01/09/2026'));
    expect(t, contains('date de la dernière révision du loyer : 01/01/2026'));
  });

  test('lettres des rubriques IV et XI identiques au contrat type', () {
    final meuble = _text(leaseDocFile(_data()));
    expect(meuble, contains('D. Modalités de paiement'));
    expect(meuble, contains('F. Dépenses énergétiques'));
    final nu = _text(
      leaseDocFile(
        _data(lot: _lot(furnished: false), lease: _lease(deposit: 77000)),
      ),
    );
    expect(nu, contains('C. Contribution pour le partage'));
    expect(nu, contains('E. Modalités de paiement'));
    expect(nu, contains('G. Dépenses énergétiques'));
    for (final t in [meuble, nu]) {
      expect(t, contains('B. Un dossier de diagnostic technique'));
      expect(t, contains("C. Une notice d'information"));
      expect(t, contains('D. Un état des lieux'));
    }
  });

  // Baux de test à relire (PDF) : LEASE_SAMPLES_DIR=tests/baux flutter test
  // test/lease_contract_test.dart
  test('génération des baux de test', () async {
    final dir = Platform.environment['LEASE_SAMPLES_DIR'];
    if (dir == null) return;
    final out = Directory(dir)..createSync(recursive: true);
    final notice = File('assets/lease/notice_information.txt')
        .readAsStringSync();
    final sign = DateTime(2026, 12, 10);
    LeaseContract contract({
      GuaranteeType guarantee = GuaranteeType.none,
      bool previousRecent = false,
    }) => LeaseContract(
      previousTenantRecent: previousRecent,
      previousRentPaidDate: previousRecent ? DateTime(2026, 9, 1) : null,
      previousRentRevisionDate: previousRecent ? DateTime(2026, 1, 1) : null,
      signPlace: 'Saint-Étienne',
      signDate: sign,
      guarantee: guarantee,
      guarantorName: guarantee == GuaranteeType.person ? 'M. Jean Garant' : '',
      guarantorAddress: guarantee == GuaranteeType.person
          ? '3 rue de la Caution, 69000 Lyon'
          : '',
      guarantorMaxCents: guarantee == GuaranteeType.person ? 2772000 : null,
      guaranteeOrganization: guarantee == GuaranteeType.visale
          ? 'visa n° V000000000'
          : '',
    );
    LeaseDocData data({
      Property? lot,
      Building? building,
      Company? company,
      Lease? lease,
    }) => _data(
      lot: lot,
      building: building,
      company: company,
      lease: lease,
      notice: notice,
    );
    final samples = <String, LeaseDocData>{
      // a) Données du bail de test (Richelandière) corrigées.
      'a_meuble_nom_propre': data(
        lease: Lease(
          id: 'l',
          propertyId: 'p',
          tenantIds: const ['t1'],
          startDate: DateTime(2027, 1, 1),
          rentCents: 77000,
          chargesCents: 10000,
          depositCents: 154000,
          irlQuarter: '3e trimestre 2026',
          irlValue: 146.68,
          paymentMethod: 'virement bancaire',
          worksDescription: 'Néant',
          contract: contract(),
        ),
      ),
      'b_vide_nom_propre_2_bailleurs': data(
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
          irlQuarter: '3e trimestre 2026',
          irlValue: 146.68,
          paymentMethod: 'virement bancaire',
          worksDescription: 'Réfection des peintures du séjour',
          contract: contract(previousRecent: true),
        ),
      ),
      'c_meuble_SCI_non_familiale': data(
        company: _sci(family: false),
        building: _building(companyId: 'sci'),
        lease: _lease(contract: contract(guarantee: GuaranteeType.visale)),
      ),
      'd_vide_SCI_non_familiale_caution_REFUSE': data(
        company: _sci(family: false, kind: CompanyKind.sciIs),
        building: _building(companyId: 'sci'),
        lot: _lot(furnished: false),
        lease: _lease(
          deposit: 77000,
          contract: contract(guarantee: GuaranteeType.person),
        ),
      ),
      'e1_DPE_F_revision_remplacee': data(lot: _lot(dpe: 'F')),
      'e2_DPE_G_REFUSE': data(lot: _lot(dpe: 'G')),
    };
    // Tant que le texte officiel n'est pas dans assets/lease/, les baux
    // sont produits sans notice pour relecture (signalé dans le rapport).
    final noNotice = !samples.values.first.hasNotice;
    final report = StringBuffer('# Contrôle des baux de test\n\n');
    if (noNotice) {
      report.writeln(
        '> ⚠️ Notice d’information absente de assets/lease/ : baux produits '
        'SANS notice, pour relecture seulement (l’application bloque la '
        'génération).\n',
      );
    }
    for (final e in samples.entries) {
      final d = e.value;
      final issues = [
        for (final i in checkLease(d))
          if (!(noNotice && i.message.startsWith('Notice d’information'))) i,
      ];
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
          '- ${i.blocking ? '⛔' : '⚠️'} [${i.target.label}] ${i.message}',
        );
      }
      report.writeln();
      if (blocking.isNotEmpty) {
        // Génération refusée : le PDF est le rapport de contrôle.
        final refused = DocFile(
          title: 'Génération refusée - ${e.key}',
          author: 'Contrôle du bail',
          footerNote: LeaseRules.contractTypeVersion,
          initials: false,
          blocks: [
            const DocTitle('GÉNÉRATION DU BAIL REFUSÉE'),
            DocCentered(e.key, small: true),
            const DocSection('Points bloquants'),
            for (final i in blocking)
              DocBullet('[${i.target.label}] ${i.message}'),
            if (issues.any((i) => !i.blocking)) ...[
              const DocSection('Avertissements'),
              for (final i in issues.where((i) => !i.blocking))
                DocBullet('[${i.target.label}] ${i.message}'),
            ],
          ],
        );
        File('${out.path}/${e.key}.pdf')
            .writeAsBytesSync(await renderPdf(refused));
        continue;
      }
      final f = leaseDocFile(d);
      File('${out.path}/${e.key}.pdf').writeAsBytesSync(await renderPdf(f));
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
