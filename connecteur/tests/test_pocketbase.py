"""Parcours complet contre un vrai PocketBase, avec les vraies règles du module
serveur/. Ignoré sans PB_URL et PB_CLE (voir .github/workflows/connecteur.yml)."""

import os

import httpx
import pytest
from test_tools import LEAD, journey, works_journey

from gestion_mcp.config import Base
from gestion_mcp.store import DEVICE, Store, StoreError, remote_id
from gestion_mcp.donnees import Donnees

URL, KEY = os.environ.get("PB_URL"), os.environ.get("PB_CLE")
pytestmark = pytest.mark.skipif(not (URL and KEY), reason="PB_URL et PB_CLE non donnés")


def test_real_server():
    store = Store(Base("test", URL, KEY, "t" * 43))
    tools = Donnees(store)
    lead_id = journey(tools)
    read = tools.get_lead(lead_id)
    assert read["prix_affiche"] == 185000 and len(read["lots"]) == 3 and len(read["notes"]) == 2
    assert read["scenarios"][0]["hypotheses"]["loyer_mensuel"] == 1100
    with pytest.raises(StoreError, match="ressemble"):
        tools.create_lead(dict(LEAD))
    tools.update_lead(lead_id, {"prix_affiche": 170000}, etape="visite", remplacer=True)
    assert tools.get_lead(lead_id)["prix_affiche"] == 170000

    # Ce que l'app relit : la même requête que sync_remote.dart.
    r = httpx.get(
        f"{URL}/api/collections/donnees/records",
        params={"filter": 'type!="fichier"', "sort": "updated", "perPage": 500, "skipTotal": 1},
        headers={"X-Cle-Synchro": KEY},
    )
    items = {i["id"]: i for i in r.json()["items"]}
    lead = items[remote_id("piste", lead_id)]
    assert lead["uid"] == lead_id and lead["appareil"] == DEVICE and lead["supprime"] is False
    assert {i["type"] for i in items.values()} == {"piste", "immeuble", "bien", "note", "visite", "simulation"}

    # Suppression : un élément de l'app la bloque, sinon tout part ensemble.
    work, contact = works_journey(tools, lead_id)
    with pytest.raises(StoreError, match="Contacts|utilisé ailleurs"):
        tools.delete_item("contact", contact)
    mine = {"id": "5b1c9a52-7f0e-4c1a-9d3e-0a1b2c3d4e5f", "workProjectId": work}
    headers = {"X-Cle-Synchro": KEY}
    url = f"{URL}/api/collections/donnees/records"
    expense = {"id": "0m5b1c9a527f0e4", "type": "depense", "uid": mine["id"], "data": mine, "t": 1, "appareil": "app"}
    assert httpx.post(url, headers=headers, json=expense).status_code == 200
    with pytest.raises(StoreError, match="refusée"):
        tools.delete_item("piste", lead_id)
    assert tools.get_work(work)["nombre_postes"] == 2
    httpx.patch(f"{url}/{expense['id']}", headers=headers, json={"t": 2, "supprime": True, "data": None})
    assert tools.delete_item("piste", lead_id)["elements_supprimes"] == 14
    assert tools.list_leads()["pistes"] == [] and tools.list_works()["chantiers"] == []
    r = httpx.get(f"{url}/{remote_id('piste', lead_id)}", headers=headers).json()
    assert r["supprime"] is True and r["data"] is None
    tools.delete_item("note", tools.list_notes(tout=True)["notes"][0]["note_id"])
    tools.delete_item("contact", contact)


def test_every_kind_of_data():
    """Crée, relit, complète et supprime hors prospection, puis reprend un
    identifiant imposé."""
    store = Store(Base("test", URL, KEY, "t" * 43))
    tools = Donnees(store)
    save = lambda genre, uid=None, **f: tools.save_data(genre, f, uid)["element_id"]  # noqa: E731
    sci = save("societe", name="SCI Essai", kind="sciIs")
    home = save("immeuble", name="Essai", companyId=sci, status="location")
    lot = save("lot", name="T2", buildingId=home)
    tenant = save("locataire", lastName="Essai")
    lease = save("bail", propertyId=lot, tenantIds=[tenant], startDate="2026-01-01", rentEuros=500)
    rent = save("paiement", leaseId=lease, year=2026, month=1, paymentDate="2026-01-05")
    assert tools.get_data("paiement", rent)["champs"]["paidEuros"] == 500
    loan = save("emprunt", label="Prêt", principalEuros=1000, annualRatePct=2, years=5, startDate="2026-01-05")
    due = save("echeance", loanId=loan, date="2026-01-05", principalEuros=10)
    tools.delete_item("echeance", due)
    assert save("echeance", loanId=loan, date="2026-01-06", principalEuros=11) == due
    with pytest.raises(StoreError, match="ailleurs"):
        tools.delete_item("bail", lease)
    for genre, uid in (("echeance", due), ("emprunt", loan), ("paiement", rent), ("bail", lease),
                       ("locataire", tenant), ("lot", lot), ("immeuble", home), ("societe", sci)):
        assert tools.delete_item(genre, uid)["supprime"]
        assert tools.list_data(genre)["total"] == 0


def test_wrong_key():
    tools = Donnees(Store(Base("test", URL, "mauvaise-cle-mauvaise-cle", "t" * 43)))
    assert tools.list_leads()["pistes"] == []
    with pytest.raises(StoreError, match="refusé"):
        tools.create_lead({"titre": "Refusée"})
