"""Lire et écrire toutes les données (donnees.py, champs.py, registre.py)."""

import json
import os
import uuid
from datetime import date
from pathlib import Path

import pytest
from test_suivi import app_item, refused, touch
from test_tools import journey

from gestion_mcp import champs, model
from gestion_mcp.champs import FIELDS, GENRES
from gestion_mcp.donnees import _DUPLICATE, _FROZEN, _IDENTITY, _REQUIRED, Donnees
from gestion_mcp.registre import Registre
from gestion_mcp.store import remote_id

PERSONAL = "00000000-0000-4000-8000-000000000001"


def save(tools, genre, element_id=None, **fields):
    return tools.save_data(genre, fields, element_id)["element_id"]


def management_journey(tools, pb):
    """Un élément de chaque genre que Claude peut créer."""
    app_item(pb, "societe", id=PERSONAL, kind="personal", name="Nom propre", managerName="Anne Test")
    ids = {"nom_propre": PERSONAL}
    sci = ids["societe"] = save(
        tools, "societe", name="SCI Exemple", kind="sciIs", capitalEuros=1000, fiscalYearEndMonth=12
    )
    home = ids["immeuble"] = save(
        tools, "immeuble", name="12 rue des Tests", companyId=sci, status="location", city="Lyon",
        purchasePriceEuros=150000.5, leaseInfo={"collective": True, "rentalPermit": "none"},
    )
    lot = ids["lot"] = save(
        tools, "lot", name="T2", buildingId=home, type="appartement", surface=45, energyClass="D",
        leaseInfo={"furniture": [{"label": "Table", "quantity": 1}], "dpeDate": "2025-03-01"},
    )
    tenant = ids["locataire"] = save(tools, "locataire", firstName="Paul", lastName="Exemple", birthDate="1990-05-01")
    lease = ids["bail"] = save(
        tools, "bail", propertyId=lot, tenantIds=[tenant], startDate="2026-11-16", rentEuros=600, chargesEuros=50,
        depositEuros=600, contract={"guarantee": "visale"},
    )
    ids["paiement"] = save(tools, "paiement", leaseId=lease, year=2026, month=11, paymentDate="2026-11-16")
    ids["paiement2"] = save(
        tools, "paiement", leaseId=lease, year=2026, month=12, paymentDate="2026-12-05", paidEuros=300
    )
    content = {
        "rooms": [{"name": "Séjour", "items": [{"label": "Mur", "condition": "bon"}]}],
        "keys": [{"label": "Porte", "quantity": 2}],
    }
    ids["liste_controle"] = save(tools, "liste_controle", lot, content=content)
    ids["etat_des_lieux"] = save(
        tools, "etat_des_lieux", leaseId=lease, kind="entree", date="2026-11-16", content=content
    )
    loan = ids["emprunt"] = save(
        tools, "emprunt", label="Prêt travaux", companyId=sci, buildingId=home, principalEuros=100000,
        annualRatePct=3.5, years=20, startDate="2026-02-05",
        bankSchedule=[{"date": "2026-02-05", "principalEuros": 288.29, "interestEuros": 291.67, "insuranceEuros": 0}],
    )
    ids["echeance"] = save(
        tools, "echeance", loanId=loan, date="2026-02-05", principalEuros=288.29, interestEuros=291.67
    )
    ids["deblocage"] = save(
        tools, "echeance", loanId=loan, kind="deblocage", date="2026-01-10", principalEuros=100000
    )
    ids["depense"] = save(
        tools, "depense", companyId=sci, supplier="Exemple Élec", label="Tableau", invoiceDate="2026-10-02",
        paymentDate="2026-10-05", payer="entite", totalEuros=480.5, noReceiptReason="Perdu",
        lines=[
            {"category": "entretien", "buildingId": home, "amountEuros": 400},
            {"category": "entretien", "propertyId": lot, "amountEuros": 80.5},
        ],
    )
    ids["depense_incomplete"] = save(
        tools, "depense", companyId=sci, supplier="Syndic", invoiceDate="2026-10-03", totalEuros=120,
        lines=[{"buildingId": home, "amountEuros": 120}],
    )
    ids["depense_recurrente"] = save(
        tools, "depense_recurrente", companyId=sci, supplier="Assureur", amountEuros=30, everyMonths=1,
        startDate="2027-01-10", line={"category": "assurancePno", "buildingId": home, "amountEuros": 30},
        skipped=["2027-02-10"],
    )
    ids["recherche"] = save(tools, "recherche", name="Studios Lyon", budgetMaxEuros=90000)
    ids["comptabilite"] = save(
        tools, "comptabilite", sci, regime="sciIs", startDate="2026-01-01",
        opening=[
            {"account": "512000", "label": "Banque", "debitEuros": 1000},
            {"account": "101000", "label": "Capital", "creditEuros": 1000},
        ],
        partners=[{"name": "Anne Test", "shares": 100}],
        rentTaxExemptions={home: "Immeuble récent"},
    )
    ids["ecriture_manuelle"] = save(
        tools, "ecriture_manuelle", companyId=sci, date="2026-06-30", label="Reclassement",
        lines=[{"account": "615200", "debitEuros": 80}, {"account": "606300", "creditEuros": 80}],
    )
    ids["immobilisation"] = save(
        tools, "immobilisation", companyId=sci, buildingId=home, account="213500", label="Toiture",
        valueEuros=9000, acquiredOn="2026-03-01", inServiceOn="2026-03-15", years=15,
        sources=[{"expenseId": ids["depense"], "line": 0, "amountEuros": 400}],
    )
    ids["exercice"] = save(
        tools, "exercice", companyId=sci, year=2026, loanBalances={loan: 99711.71},
        extra=[{"kind": "loyerDu", "label": "Loyer dû", "account": "706000", "amountEuros": 350}],
    )
    ids["ligne_releve"] = save(
        tools, "ligne_releve", companyId=sci, account="Compte courant", date="2026-10-05", amountEuros=-480.5,
        label="CB EXEMPLE ELEC", links=[{"kind": "depense", "id": ids["depense"]}],
    )
    # Une piste qui avance jusqu'au compromis ouvre son suivi d'achat.
    lead = tools.create_lead({"titre": "Maison à acheter", "contact_nom": "Agence"})["piste_id"]
    tools.save_data(
        "piste", {"offer": {"date": "2026-12-01", "priceEuros": 95000, "conditions": ["Prêt"]}, "rating": 4}, lead
    )
    tools.update_lead(lead, {}, etape="compromis")
    for key, uid in (("lot_id", lot), ("locataire_id", tenant), ("emprunt_id", loan), ("societe_id", sci)):
        tools.add_notes([{"texte": f"Note sur {key}"}], **{key: uid})
    return ids


@pytest.fixture
def ids(tools, pb):
    return management_journey(tools, pb)


def data_of(pb, genre, uid):
    return pb.records[remote_id(GENRES[genre], uid)]["data"]


def test_samples_for_the_app(tools, pb):
    """Relus par l'app dans test/connecteur_test.dart (voir test_tools.py)."""
    management_journey(tools, pb)
    records = [r for r in pb.records.values() if r["uid"] != PERSONAL]
    # Les repères internes des lignes sont tirés au hasard.
    text = json.dumps([{k: r[k] for k in ("id", "type", "uid", "data")} for r in records], ensure_ascii=False)
    written = {r["uid"] for r in records} | {PERSONAL}
    rows = [i for i in dict.fromkeys(champs_ids(json.loads(text))) if i not in written]
    for n, row in enumerate(rows):
        text = text.replace(row, f"{n:08x}-0000-4000-8000-00000000000a")
    path = Path(__file__).parent / "exemples_donnees.json"
    if os.environ.get("CONNECTOR_SAMPLES") == "write":
        path.write_text(json.dumps(json.loads(text), ensure_ascii=False, indent=2) + "\n", "utf-8", newline="\n")
    assert json.loads(path.read_text("utf-8")) == json.loads(text)


def champs_ids(value):
    if isinstance(value, dict):
        for k, v in value.items():
            if k in ("id", "key") and isinstance(v, str) and len(v) == 36:
                yield v
            yield from champs_ids(v)
    elif isinstance(value, list):
        for v in value:
            yield from champs_ids(v)


def test_rules_name_real_fields():
    for table in (_REQUIRED, _DUPLICATE, _IDENTITY, _FROZEN):
        for type_, keys in table.items():
            assert set(keys) <= FIELDS[type_].keys(), type_
    assert set(GENRES.values()) == set(FIELDS)


def test_every_genre_is_described_and_listed(tools, ids):
    for genre in GENRES:
        out = tools.describe_data(genre)
        assert out["champs"] and json.dumps(out, ensure_ascii=False)
        assert not [k for k in out["champs"] if k.endswith("Cents")]
        assert tools.list_data(genre)["total"] >= 0


def test_read(tools, pb, ids):
    out = tools.get_data("bail", ids["bail"])
    assert out["cree_par_claude"] and out["champs"]["rentEuros"] == 600
    assert out["noms"][ids["locataire"]] == "Paul Exemple"
    assert not tools.get_data("societe", PERSONAL)["cree_par_claude"]
    paid = tools.list_data("paiement", {"leaseId": ids["bail"], "month": 12})
    assert paid["total"] == 1 and paid["elements"][0]["paidEuros"] == 300
    assert tools.list_data("depense", {"totalEuros": 480.5})["total"] == 1
    assert tools.list_data("bail", {"tenantIds": ids["locataire"]})["total"] == 1
    assert tools.list_data("depense", recherche="tableau elec")["total"] == 1
    assert tools.list_data("depense", du=date(2026, 10, 3))["total"] == 1
    page = tools.list_data("depense", limite=1)
    assert page["total"] == 2 and "debut=1" in page["suite"]
    refused(pb, "Filtre inconnu", lambda: tools.list_data("depense", {"rien": 1}))


def test_rent(tools, pb, ids):
    first, second = (data_of(pb, "paiement", ids[k]) for k in ("paiement", "paiement2"))
    # Entrée le 16 : quinze jours sur trente.
    assert (first["rentCents"], first["chargesCents"], first["paidCents"]) == (30000, 2500, 32500)
    assert (first["periodStart"], first["periodEnd"]) == ("2026-11-16", "2026-11-30")
    assert (second["rentCents"], second["paidCents"]) == (60000, 30000)
    assert (first["receiptNumber"], second["receiptNumber"]) == ("2026-001", "2026-002")
    rent = {"leaseId": ids["bail"], "year": 2026, "month": 12, "paymentDate": "2026-12-20"}
    refused(pb, "semblable", lambda: tools.save_data("paiement", rent))
    refused(pb, "ne couvre pas", lambda: tools.save_data("paiement", {**rent, "month": 10}))
    refused(pb, "s'envoie", lambda: tools.save_data("paiement", {"sentTo": ["a@b.fr"]}, ids["paiement"]))


def test_expenses(tools, pb, ids):
    assert data_of(pb, "depense", ids["depense"])["state"] == "validee"
    assert data_of(pb, "depense", ids["depense"])["lines"][1]["buildingId"] == ids["immeuble"]
    todo = ids["depense_incomplete"]
    assert data_of(pb, "depense", todo)["state"] == "aCompleter"
    line = {"category": "syndicCourant", "buildingId": ids["immeuble"], "amountEuros": 120}
    out = tools.save_data("depense", {"lines": [line]}, todo, remplacer=True)
    assert out["a_completer"] == ["le justificatif (ou le motif de son absence)"]
    assert tools.save_data("depense", {"noReceiptReason": "Reçu par mail"}, todo)["etat"] == "validée"
    other = save(tools, "immeuble", name="Ailleurs", companyId=PERSONAL, status="location")
    refused(
        pb, "autre société", lambda: tools.save_data("depense", {"lines": [{**line, "buildingId": other}]}, todo, True)
    )
    touch(pb, "depense", todo, state="comptabilisee")
    refused(pb, "comptabilisée", lambda: tools.save_data("depense", {"notes": "x"}, todo))
    refused(pb, "comptabilisée", lambda: tools.delete_item("depense", todo, confirme=True))
    refused(pb, "déduit", lambda: tools.save_data("depense", {"state": "annulee"}, ids["depense"]))


def test_accounting(tools, pb, ids):
    sci = ids["societe"]
    entry = data_of(pb, "ecriture_manuelle", ids["ecriture_manuelle"])
    assert (entry["fiscalYear"], entry["origin"], entry["originId"], entry["number"]) == (
        2026, "manuelle", ids["ecriture_manuelle"], None,
    )
    lines = [{"account": "615200", "debitEuros": 80}, {"account": "606300", "creditEuros": 70}]
    fields = {"companyId": sci, "date": "2026-07-01", "label": "x", "lines": lines}
    refused(pb, "déséquilibrée", lambda: tools.save_data("ecriture_manuelle", fields))
    refused(pb, "antérieure", lambda: tools.save_data("ecriture_manuelle", {**fields, "date": "2025-07-01"}))
    refused(pb, "définitive", lambda: tools.save_data("ecriture_validee", {"label": "x"}, sci))
    refused(pb, "régime|société|SCI", lambda: tools.save_data("comptabilite", {"regime": "lmnpReel"}, sci, True))
    assert data_of(pb, "comptabilite", sci)["openingDone"] is True
    # Une fois l'exercice clos, plus rien ne bouge, sauf l'affectation.
    share = {"allocation": {"date": "2027-05-01", "dividendEuros": 0, "reserveEuros": 50}}
    refused(pb, "clos", lambda: tools.save_data("exercice", share, ids["exercice"]))
    app_item(pb, "ecriture", companyId=sci, fiscalYear=2026, origin="cloture", number=9)
    good = {**fields, "lines": [lines[0], {**lines[1], "creditEuros": 80}]}
    refused(pb, "clos", lambda: tools.save_data("ecriture_manuelle", good))
    refused(pb, "clos", lambda: tools.save_data("exercice", {"bankEuros": 5}, ids["exercice"]))
    refused(pb, "clos", lambda: tools.delete_item("exercice", ids["exercice"]))
    tools.save_data("exercice", share, ids["exercice"])


def test_store_never_touches_a_validated_entry(store, pb):
    entry = app_item(pb, "ecriture", label="Validée")
    for call in (
        lambda: store.create("ecriture", {"id": str(uuid.uuid4())}),
        lambda: store.update("ecriture", entry, lambda e: {**e, "label": "x"}),
        lambda: store.delete("ecriture", entry),
    ):
        refused(pb, "définitive", call)


@pytest.mark.parametrize(
    "genre, field, value, match",
    [
        ("lot", "surface", "45", "nombre"),
        ("lot", "surface", float("nan"), "nombre"),
        ("lot", "rooms", 2.5, "entier"),
        ("lot", "furnished", "oui", "true ou false"),
        ("lot", "type", "chateau", "choix possibles"),
        ("lot", "purchaseDate", "01/02/2026", "AAAA-MM-JJ"),
        ("lot", "purchaseDate", "2026-02-30", "AAAA-MM-JJ"),
        ("lot", "purchasePriceEuros", -1, "négatif"),
        ("lot", "energyClass", "Z", "A, B"),
        ("lot", "name", None, "vide"),
        ("lot", "name", 5, "texte"),
        ("lot", "createdAt", "2026-01-01", "s'en charge"),
        ("lot", "couleur", "bleu", "inconnu"),
        ("lot", "leaseInfo", {"couleur": 1}, "leaseInfo › couleur"),
        ("lot", "leaseInfo", {"furniture": [{"quantity": "deux"}]}, "furniture › quantity"),
        ("lot", "buildingId", "abc", "identifiant invalide"),
        ("lot", "buildingId", str(uuid.uuid4()), "Aucun élément du genre immeuble"),
        ("bail", "dueDay", 32, "entre 1 et 31"),
        ("bail", "tenantIds", [], "au moins un"),
        ("bail", "endDate", "2020-01-01", "avant le début"),
        ("emprunt", "bankSchedule", [{"date": "2026-01-01", "principalEuros": 1}], "obligatoire"),
        ("emprunt", "bankSchedule", [["2026-01-01", 1, 1, 1]], "objet"),
        ("exercice", "extra", [{"label": "x"}], "kind.*obligatoire"),
        ("echeance", "date", "2026-03-05", "ne change pas de mois"),
        ("immeuble", "status", "prospection", "create_lead"),
        ("ligne_releve", "links", [{"kind": "loyer", "id": str(uuid.uuid4())}], "à relier"),
        ("societe", "kind", "personal", "unique"),
    ],
)
def test_wrong_values_are_refused(tools, pb, ids, genre, field, value, match):
    refused(pb, match, lambda: tools.save_data(genre, {field: value}, ids[genre], remplacer=True))


def test_missing_fields_and_twins(tools, pb, ids):
    refused(pb, "Il manque : propertyId", lambda: tools.save_data("bail", {"rentEuros": 5}))
    refused(pb, "semblable", lambda: tools.save_data("locataire", {"firstName": "paul", "lastName": "EXEMPLE"}))
    tools.save_data("locataire", {"firstName": "Paul", "lastName": "Exemple"}, autoriser_doublon=True)
    for genre in ("piste", "contact", "chantier", "devis", "note", "scenario", "poste"):
        refused(pb, "pour en créer", lambda: tools.save_data(genre, {"notes": "x"} if genre != "note" else {"text": "x"}))
    refused(pb, "Existe déjà", lambda: tools.save_data(
        "echeance", {"loanId": ids["emprunt"], "date": "2026-02-20", "principalEuros": 1}
    ))


def test_users_data_is_never_erased(tools, pb):
    """Remplacer se demande ; effacer se fait dans l'application."""
    lot = app_item(
        pb, "bien", name="T3", buildingId=app_item(pb, "immeuble", name="A", companyId=PERSONAL, status="location"),
        notes="Double vitrage", surface=60.0,
        leaseInfo={**model.blank("bien")["leaseInfo"], "furniture": [
            {"minimal": None, "label": "Lit", "quantity": 1, "condition": "bon"},
            {"minimal": None, "label": "Table", "quantity": 1, "condition": ""},
        ]},
    )

    def write(**fields):
        return tools.save_data("lot", fields, lot, remplacer=True)

    refused(pb, "« 60.0 » → « 61 »", lambda: tools.save_data("lot", {"surface": 61}, lot))
    refused(pb, "effacerait.*notes", lambda: write(notes=""))
    refused(pb, "effacerait.*surface", lambda: write(surface=None))
    one = {"label": "Lit", "quantity": 1, "condition": "bon"}
    two = {"label": "Table", "quantity": 1}
    refused(pb, "effacerait.*furniture", lambda: write(leaseInfo={"furniture": [one]}))
    refused(pb, "effacerait.*furniture", lambda: write(leaseInfo={"furniture": [{"label": "Lit"}, two]}))
    # Compléter une liste, ou changer une ligne avec l'accord de l'utilisateur.
    tools.save_data("lot", {"leaseInfo": {"furniture": [one, two, {"label": "Chaise", "quantity": 4}]}}, lot)
    write(surface=61, leaseInfo={"furniture": [{**one, "quantity": 2}, two, {"label": "Chaise", "quantity": 4}]})
    saved = data_of(pb, "lot", lot)
    assert saved["notes"] == "Double vitrage" and [f["quantity"] for f in saved["leaseInfo"]["furniture"]] == [2, 1, 4]
    # Même règle pour les outils dédiés.
    contact = app_item(pb, "contact", name="Anne", phone="0400000000")
    refused(pb, "effacerait.*phone", lambda: tools.save_contact({"telephone": ""}, contact, remplacer=True))
    # Ce que Claude a créé peut se vider, avec accord.
    mine = tools.save_contact({"nom": "Zoé", "telephone": "0411111111"})["contact_id"]
    refused(pb, "remplacer", lambda: tools.save_contact({"telephone": ""}, mine))
    tools.save_contact({"telephone": ""}, mine, remplacer=True)


def test_budget_typed_by_hand_is_not_recomputed(tools, pb):
    home = app_item(pb, "immeuble", name="A", companyId=PERSONAL, status="location")
    work = app_item(pb, "chantier", name="Toit", buildingId=home)
    item = app_item(pb, "tache", name="Tuiles", projectId=work, budgetCents=500000)
    measure = {"poste_id": item, "quantite": 10, "prix_unitaire": 20}
    refused(pb, "5000", lambda: tools.save_work_items(work, [measure]))
    refused(pb, "5000", lambda: tools.save_data("poste", {"quantity": 10, "unitPriceEuros": 20}, item))
    assert tools.save_work_items(work, [measure], remplacer=True)["postes"][0]["budget"] == 200


def test_deletion(tools, pb, ids):
    """Seulement ce que Claude a créé, et rien dont autre chose dépend."""
    refused(pb, "pas été créé par Claude", lambda: tools.delete_item("societe", PERSONAL, confirme=True))
    for genre in ("societe", "immeuble", "lot", "locataire", "bail", "emprunt", "depense"):
        refused(pb, "ailleurs|ajouté", lambda: tools.delete_item(genre, ids[genre], confirme=True))
    refused(pb, "utilisée", lambda: tools.delete_item("comptabilite", ids["comptabilite"]))
    for key in ("ligne_releve", "exercice", "immobilisation", "ecriture_manuelle", "comptabilite", "etat_des_lieux",
                "liste_controle", "echeance", "deblocage", "paiement", "paiement2", "depense", "depense_recurrente"):
        genre = {"deblocage": "echeance", "paiement2": "paiement"}.get(key, key)
        assert tools.delete_item(genre, ids[key])["elements_supprimes"] == 1, key
        assert pb.records[remote_id(GENRES[genre], ids[key])]["supprime"]
    # Un identifiant imposé peut resservir après une suppression.
    again = save(tools, "echeance", loanId=ids["emprunt"], date="2026-02-07", principalEuros=1)
    assert again == ids["echeance"] and not pb.records[remote_id("operation_pret", again)]["supprime"]


def test_sent_receipts_and_files_block_a_deletion(tools, pb, ids):
    touch(pb, "paiement", ids["paiement"], sentAt="2026-12-01T10:00:00.000")
    refused(pb, "envoyée", lambda: tools.delete_item("paiement", ids["paiement"], confirme=True))
    touch(pb, "depense", ids["depense_incomplete"], receiptIds=[str(uuid.uuid4())])
    refused(pb, "justificatif", lambda: tools.delete_item("depense", ids["depense_incomplete"], confirme=True))


def test_imposed_ids(ids):
    assert ids["exercice"] == model.closing_id(ids["societe"], 2026)
    assert ids["echeance"] == model.installment_id(ids["emprunt"], "2026-02-05")
    assert ids["etat_des_lieux"] == model.inspection_id(ids["bail"], "entree")
    assert ids["liste_controle"] == ids["lot"] and ids["comptabilite"] == ids["societe"]
    assert len(set(ids.values())) == len(ids) - 2
    assert all(model.created_here(ids[k]) for k in ("societe", "bail", "depense", "deblocage", "ecriture_manuelle"))


def test_imposed_ids_belong_to_who_created_them(tools, store, pb, tmp_path):
    loan = app_item(pb, "emprunt", label="Prêt", principalCents=1)
    users = app_item(pb, "operation_pret", id=model.installment_id(loan, "2026-01-05"), loanId=loan, date="2026-01-05")
    refused(pb, "pas été créé", lambda: tools.delete_item("echeance", users, confirme=True))
    path = tmp_path / "crees.json"
    first = Donnees(store, register=Registre(path))
    mine = first.save_data("echeance", {"loanId": loan, "date": "2026-02-05", "principalEuros": 1})["element_id"]
    # Le registre survit à un redémarrage.
    restarted = Donnees(store, register=Registre(path))
    assert restarted.get_data("echeance", mine)["cree_par_claude"]
    # Supprimé puis recréé par l'utilisateur : c'est devenu le sien.
    touch(pb, "operation_pret", mine, createdAt="2027-01-01T08:00:00.000")
    refused(pb, "pas été créé", lambda: restarted.delete_item("echeance", mine, confirme=True))
    touch(pb, "operation_pret", mine, createdAt=json.loads(path.read_text())[f"operation_pret:{mine}"])
    restarted.delete_item("echeance", mine, confirme=True)
    assert json.loads(path.read_text()) == {}


def test_lead_steps(tools, pb):
    lead = journey(tools)
    building = model.building_id(lead)
    tools.update_lead(lead, {}, etape="offre")
    [bought] = pb.of("acquisition")
    done = lambda: {s["kind"] for s in pb.of("acquisition")[0]["steps"] if s["doneDate"]}  # noqa: E731
    assert done() == {"offre"} and bought["opportunityId"] == lead
    assert data_of(pb, "immeuble", building)["status"] == "acquisition"
    refused(pb, "achat est en cours", lambda: tools.delete_item("suivi_achat", bought["id"]))
    refused(pb, "Offre", lambda: tools.update_lead(lead, {}, etape="visite"))
    # Cocher un jalon fait suivre la piste ; l'acte se fait dans l'application.
    tools.save_data("suivi_achat", {"steps": [{"kind": "compromis", "doneDate": "2026-12-20"}]}, bought["id"])
    assert done() == {"offre", "compromis"} and data_of(pb, "piste", lead)["status"] == "compromis"
    act = {"steps": [{"kind": "acte", "doneDate": "2026-12-22"}]}
    refused(pb, "Passer en acquis", lambda: tools.save_data("suivi_achat", act, bought["id"]))
    refused(pb, "projet", lambda: tools.save_data("immeuble", {"status": "location"}, building, True))
    refused(pb, "projet", lambda: tools.save_data("immeuble", {"name": "Autre"}, building, True))
    tools.update_lead(lead, {}, etape="abandonne", remplacer=True)
    assert data_of(pb, "immeuble", building)["status"] == "prospection"
    assert tools.delete_item("piste", lead)["supprime"]
    assert all(r["supprime"] for r in pb.records.values())


def test_invoices_of_a_work(tools, pb, ids):
    work = tools.save_work({"nom": "Électricité"}, immeuble_id=ids["immeuble"])["chantier_id"]
    tools.save_data("depense", {"workProjectId": work}, ids["depense"])
    [invoice] = tools.get_work(work)["factures"]
    assert invoice["element_id"] == ids["depense"] and invoice["montant"] == 480.5
