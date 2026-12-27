"""Parcours complet contre un vrai PocketBase, avec les vraies règles du module
serveur/. Ignoré sans PB_URL et PB_CLE (voir .github/workflows/connecteur.yml)."""

import os

import httpx
import pytest
from test_tools import LEAD, journey

from gestion_mcp.config import Base
from gestion_mcp.store import DEVICE, Store, StoreError, remote_id
from gestion_mcp.tools import Prospection

URL, KEY = os.environ.get("PB_URL"), os.environ.get("PB_CLE")
pytestmark = pytest.mark.skipif(not (URL and KEY), reason="PB_URL et PB_CLE non donnés")


def test_real_server():
    store = Store(Base("test", URL, KEY, "t" * 43))
    tools = Prospection(store)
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


def test_wrong_key():
    tools = Prospection(Store(Base("test", URL, "mauvaise-cle-mauvaise-cle", "t" * 43)))
    assert tools.list_leads()["pistes"] == []
    with pytest.raises(StoreError, match="refusé"):
        tools.create_lead({"titre": "Refusée"})
