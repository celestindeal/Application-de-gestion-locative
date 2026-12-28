"""Travaux, tâches, annuaire, et surtout ce qui peut être supprimé."""

import copy
import uuid
from datetime import date

import pytest
from test_tools import journey, works_journey

from gestion_mcp import model
from gestion_mcp.store import StoreError, remote_id
from gestion_mcp.suivi import CONTACT_FIELDS, ITEM_FIELDS, NOTE_FIELDS, QUOTE_FIELDS, WORK_FIELDS, Suivi

HOME, FLAT = str(uuid.uuid4()), str(uuid.uuid4())


def app_item(pb, type_, **data):
    """Un élément saisi dans l'application."""
    blank = model.blank(type_) if type_ in model.PREFIXES else {}
    data = {**blank, "id": str(uuid.uuid4()), **data}
    pb.seed(type_, data["id"].replace("-", "")[:15], data)
    if type_ in model.PREFIXES:
        record = pb.records.pop(data["id"].replace("-", "")[:15])
        record["id"] = remote_id(type_, data["id"])
        pb.records[record["id"]] = record
    return data["id"]


def touch(pb, type_, uid, **data):
    """L'utilisateur modifie l'élément : l'app réécrit « appareil »."""
    record = pb.records[remote_id(type_, uid)]
    record["data"] = {**record["data"], **data}
    record["appareil"] = "iphone"
    record["t"] += 1


@pytest.fixture
def home(pb):
    app_item(pb, "immeuble", id=HOME, name="35 Marengo", city="Saint-Étienne", status="location", notes="privé")
    app_item(pb, "bien", id=FLAT, buildingId=HOME, name="T2")
    return HOME


def refused(pb, match, call):
    before = copy.deepcopy(pb.records)
    with pytest.raises(StoreError, match=match):
        call()
    assert pb.records == before


def test_fields_exist_in_the_app():
    for fields, type_ in (
        (WORK_FIELDS, "chantier"), (ITEM_FIELDS, "tache"), (QUOTE_FIELDS, "devis_facture"),
        (CONTACT_FIELDS, "contact"), (NOTE_FIELDS, "note"),
    ):
        for key, money in fields.values():
            assert key in model.blank(type_) and key.endswith("Cents") == money


def test_mark():
    ids = {model.new_id() for _ in range(500)}
    assert len(ids) == 500 and all(model.created_here(i) for i in ids)
    others = [str(uuid.uuid4()), model.building_id("x"), model.lot_id("x", 1), "", "x", "0" * 36]
    assert not any(model.created_here(i) for i in others)


def test_works(tools, pb, home):
    listed = tools.list_works()
    assert listed == {"chantiers": [], "immeubles": [{"immeuble_id": HOME, "nom": "35 Marengo", "ville": "Saint-Étienne"}]}
    work = tools.save_work({"nom": "Salle de bain", "imprevus_pct": 10}, immeuble_id=HOME)["chantier_id"]
    refused(pb, "existe déjà", lambda: tools.save_work({"nom": "salle de bain"}, immeuble_id=HOME))
    refused(pb, "l'un des deux", lambda: tools.save_work({"nom": "x"}))
    refused(pb, "avant le début", lambda: tools.save_work({"debut": date(2027, 2, 1), "fin": date(2027, 1, 1)}, work))
    items = tools.save_work_items(
        work, [{"nom": "Carrelage", "quantite": 12.5, "prix_unitaire": 60.01}, {"nom": "Plomberie", "budget": 1000}]
    )["postes"]
    assert [i["budget"] for i in items] == [750.13, 1000]
    refused(pb, "existe déjà", lambda: tools.save_work_items(work, [{"nom": "Neuf"}, {"nom": "carrelage"}]))
    refused(pb, "quantité × prix", lambda: tools.save_work_items(work, [{"poste_id": items[0]["poste_id"], "budget": 5}]))
    refused(pb, "remplacer", lambda: tools.save_work_items(work, [{"poste_id": items[1]["poste_id"], "budget": 900}]))
    tools.save_work_items(work, [{"poste_id": items[0]["poste_id"], "quantite": 10, "avancement": 50}], remplacer=True)
    read = tools.get_work(work)
    assert read["postes"][0]["budget"] == 600.1 and read["postes"][0]["avancement"] == 50
    assert read["chiffrage_imprevus_compris"] == 1760.11 and read["immeuble"] == "35 Marengo"
    # Une étape encore à sa valeur de départ se change ; ensuite, il faut un accord.
    tools.save_work({"etape": "enCours"}, work)
    refused(pb, "remplacer", lambda: tools.save_work({"etape": "termine"}, work))


def test_quotes_and_invoices(tools, pb, home):
    work = tools.save_work({"nom": "Toit"}, immeuble_id=HOME)["chantier_id"]
    quote = tools.save_quote(work, {"libelle": "Devis", "montant": 100})["devis_id"]
    invoice = app_item(pb, "devis_facture", projectId=work, kind="facture", status="paye", label="Facture", amountCents=5)
    assert [q["devis_id"] for q in tools.get_work(work)["devis"]] == [quote]
    assert [q["element_id"] for q in tools.get_work(work)["factures"]] == [invoice]
    refused(pb, "introuvable", lambda: tools.save_quote(work, {"montant": 1}, devis_id=invoice, remplacer=True))
    refused(pb, "Contact introuvable", lambda: tools.save_quote(work, {"libelle": "x", "montant": 1, "contact_id": HOME}))
    # La facture de l'utilisateur empêche de supprimer le chantier.
    refused(pb, "Devis et factures", lambda: tools.delete_item("chantier", work, confirme=True))


def test_contacts(tools, pb):
    mine = app_item(pb, "contact", name="Anne Test", phone="06 12 34 56 78", role="notaire")
    refused(pb, "ressemble", lambda: tools.save_contact({"nom": "Autre", "telephone": "+33612345678"}))
    refused(pb, "nom ou une entreprise", lambda: tools.save_contact({"telephone": "04"}))
    refused(pb, "remplacer", lambda: tools.save_contact({"telephone": "0400000000"}, mine))
    tools.save_contact({"email": "a@exemple.fr"}, mine)
    assert [c["contact_id"] for c in tools.list_contacts("test anne", "notaire")["contacts"]] == [mine]
    assert tools.list_contacts(role="artisan")["contacts"] == []


def test_tasks(tools, pb, home):
    tools.add_notes([{"texte": "Relever le compteur", "type": "aFaire", "echeance": date(2027, 1, 9)}], immeuble_id=HOME)
    tools.add_notes([{"texte": "Impôts", "type": "aFaire", "echeance": date(2027, 1, 2)}, {"texte": "Mémo"}])
    tenant = app_item(pb, "locataire", firstName="Paul", lastName="Exemple")
    late = app_item(pb, "note", subjectType="locataire", subjectId=tenant, kind="aFaire", text="Impayé")
    app_item(pb, "note", subjectType="lot", subjectId=FLAT, kind="aFaire", text="Volet", buildingId=HOME)
    out = tools.list_notes()
    assert [(n["texte"], n["concerne"]) for n in out["notes"]] == [
        ("Impôts", "général"), ("Relever le compteur", "35 Marengo"), ("Impayé", "locataire : Paul Exemple"),
        ("Volet", "lot : T2 (35 Marengo)"),
    ]
    assert "non_affichees" not in out
    tools.update_note(late, {}, faite=True)
    tools.update_note(late, {}, faite=False)
    task = out["notes"][0]["note_id"]
    assert tools.update_note(task, {}, faite=True)["faite_le"] == "2026-12-27"
    assert len(tools.list_notes()["notes"]) == 3
    assert tools.update_note(task, {}, faite=False)["faite_le"] is None
    refused(pb, "remplacer", lambda: tools.update_note(task, {"texte": "Autre"}))
    refused(pb, "un seul", lambda: tools.add_notes([{"texte": "x"}], immeuble_id=HOME, contact_id=HOME))
    refused(pb, "piste_id", lambda: tools.add_notes([{"texte": "x"}], immeuble_id=str(uuid.uuid4())))


def test_abandoned_leads_stay_hidden(tools, pb):
    lead_id = journey(tools)
    work, _ = works_journey(tools, lead_id)
    touch(pb, "piste", lead_id, status="abandonne")
    assert tools.list_works()["chantiers"] == [] and "Relancer" not in str(tools.list_notes())
    refused(pb, "abandonnée", lambda: tools.save_work({"fin": date(2027, 5, 1)}, work))


def test_leads_on_hold_leave_the_lists(tools, pb):
    lead_id = journey(tools)
    work, _ = works_journey(tools, lead_id)
    held = {"onHoldSince": "2026-12-28", "onHoldReason": "Le propriétaire hésite"}
    tools.save_data("piste", held, lead_id)
    [lead] = tools.list_leads()["pistes"]
    assert (lead["en_attente_depuis"], lead["motif_attente"]) == tuple(held.values())
    assert tools.get_lead(lead_id)["en_attente_depuis"] == "2026-12-28"
    assert tools.list_works()["chantiers"] == [] and "Relancer" not in str(tools.list_notes())
    # Encore modifiable, contrairement à une piste abandonnée.
    tools.save_work({"fin": date(2027, 5, 1)}, work)
    tools.update_lead(lead_id, {}, etape="abandonne", remplacer=True)
    assert "en_attente_depuis" not in tools.get_lead(lead_id)


def test_only_what_claude_created_is_deleted(tools, pb, home):
    mine = {
        "note": app_item(pb, "note", text="À moi"),
        "contact": app_item(pb, "contact", name="À moi"),
        "chantier": app_item(pb, "chantier", buildingId=HOME, name="À moi"),
        "poste": app_item(pb, "tache", name="À moi"),
        "devis": app_item(pb, "devis_facture", kind="devis"),
        "scenario": app_item(pb, "simulation", name="À moi"),
        "piste": app_item(pb, "piste", title="À moi"),
    }
    for genre, uid in mine.items():
        refused(pb, "pas été créé par Claude", lambda: tools.delete_item(genre, uid, confirme=True))
    # Même quand Claude l'a complété : la marque « appareil » ne suffit pas.
    tools.save_contact({"email": "a@exemple.fr"}, mine["contact"])
    refused(pb, "pas été créé par Claude", lambda: tools.delete_item("contact", mine["contact"], confirme=True))
    refused(pb, "invalide", lambda: tools.delete_item("note", 'x" || type="bail'))
    refused(pb, "introuvable", lambda: tools.delete_item("note", model.new_id()))


def test_what_claude_created_before_the_mark(store, pb):
    old, mine = app_item(pb, "note", text="Ancienne"), app_item(pb, "note", text="À moi")
    tools = Suivi(store, created=frozenset({old}))
    tools.delete_item("note", old, confirme=True)
    refused(pb, "pas été créé par Claude", lambda: tools.delete_item("note", mine, confirme=True))


def test_mark_survives_a_change_in_the_app(tools, pb):
    tools.add_notes([{"texte": "Essai"}])
    uid = pb.of("note")[0]["id"]
    touch(pb, "note", uid, text="Essai relu")
    refused(pb, "confirme=true", lambda: tools.delete_item("note", uid))
    assert tools.delete_item("note", uid, confirme=True) == {"supprime": True, "elements_supprimes": 1}
    record = pb.records[remote_id("note", uid)]
    assert record["supprime"] is True and record["data"] is None
    refused(pb, "déjà supprimé", lambda: tools.delete_item("note", uid))


def test_whole_lead(tools, pb, home):
    lead_id = journey(tools)
    work, contact = works_journey(tools, lead_id)
    other = tools.create_lead({"titre": "Autre bien", "ville": "Lyon"})["piste_id"]
    refused(pb, "utilisé ailleurs", lambda: tools.delete_item("contact", contact))
    assert tools.delete_item("piste", lead_id)["elements_supprimes"] == 14
    left = {(r["type"], r["uid"]) for r in pb.records.values() if not r["supprime"]}
    note = next(n["id"] for n in pb.of("note"))
    assert left == {
        ("immeuble", HOME), ("bien", FLAT), ("contact", contact), ("note", note),
        ("piste", other), ("immeuble", model.building_id(other)), ("bien", model.lot_id(other, 1)),
    }
    refused(pb, "Notes et tâches", lambda: tools.delete_item("contact", contact))
    tools.delete_item("note", note)
    tools.delete_item("contact", contact)


@pytest.mark.parametrize(
    "type_, link, match",
    [
        ("note", "buildingId", "Notes"),
        ("bien", "buildingId", "Lots"),
        ("simulation", "buildingId", "Simulations"),
        ("chantier", "buildingId", "Chantiers"),
        ("emprunt", "buildingId", "ailleurs"),
        ("acquisition", "buildingId", "Acquisitions"),
        ("depense", "buildingId", "ailleurs"),
    ],
)
def test_users_work_protects_a_lead(tools, pb, type_, link, match):
    lead_id = journey(tools)
    app_item(pb, type_, **{link: model.building_id(lead_id)})
    refused(pb, match, lambda: tools.delete_item("piste", lead_id, confirme=True))


def test_other_protections_of_a_lead(tools, pb):
    lead_id = journey(tools)
    building = model.building_id(lead_id)
    touch(pb, "visite", building)
    refused(pb, "l'utilisateur y a ajouté", lambda: tools.delete_item("piste", lead_id, confirme=True))
    pb.records[remote_id("visite", building)]["appareil"] = "connecteur-claude"
    note = pb.of("note")[0]["id"]
    touch(pb, "note", note, files=[{"id": "f", "fileName": "photo.jpg"}])
    refused(pb, "photo", lambda: tools.delete_item("piste", lead_id, confirme=True))
    refused(pb, "photo", lambda: tools.delete_item("note", note, confirme=True))
    touch(pb, "note", note, files=[])
    touch(pb, "piste", lead_id, status="offre")
    refused(pb, "Offre", lambda: tools.delete_item("piste", lead_id, confirme=True))
    touch(pb, "piste", lead_id, status="analyse")
    touch(pb, "immeuble", building, status="location")
    refused(pb, "prospection", lambda: tools.delete_item("piste", lead_id, confirme=True))
    touch(pb, "immeuble", building, status="prospection")
    refused(pb, "3 élément", lambda: tools.delete_item("piste", lead_id))
    tools.delete_item("piste", lead_id, confirme=True)


def test_main_scenario_is_kept(tools, pb):
    lead_id = journey(tools)
    sim = pb.of("simulation")[0]["id"]
    touch(pb, "piste", lead_id, mainSimulationId=sim)
    refused(pb, "ailleurs", lambda: tools.delete_item("scenario", sim, confirme=True))
    touch(pb, "piste", lead_id, mainSimulationId=None)
    tools.delete_item("scenario", sim)


def test_interrupted_deletion_can_be_finished(tools, pb):
    lead_id = journey(tools)
    pb.down_after = 4
    with pytest.raises(StoreError, match="ne répond pas"):
        tools.delete_item("piste", lead_id)
    pb.down_after = None
    assert len(pb.of("piste")) == 1  # la piste part en dernier
    tools.delete_item("piste", lead_id)
    assert not any(not r["supprime"] for r in pb.records.values())
