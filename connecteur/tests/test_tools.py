import copy
import json
import os
from datetime import date
from pathlib import Path

import pytest

from gestion_mcp import model
from gestion_mcp.config import Base
from gestion_mcp.store import Store, StoreError, remote_id
from gestion_mcp.tools import INPUT_FIELDS, LEAD_FIELDS, cents, euros

LEAD = {
    "titre": "Immeuble rue Victor Hugo",
    "lien_annonce": "https://www.exemple.fr/annonce/123?utm=x",
    "adresse": "12 rue Victor Hugo",
    "code_postal": "42000",
    "ville": "Saint-Étienne",
    "prix_affiche": 185000,
    "surface": 210.5,
    "nombre_lots": 3,
    "loyer_mensuel_actuel": 1450.5,
    "dpe": "e",
    "contact_nom": "Agence Exemple",
    "remarques": "Vendu loué.",
}


def journey(tools):
    """Une recherche complète rangée dans l'app."""
    lead_id = tools.create_lead(dict(LEAD))["piste_id"]
    tools.add_notes(
        [
            {"texte": "Loyers du quartier\n9 à 11 €/m²"},
            {"texte": "Demander la taxe foncière", "type": "aFaire", "echeance": date(2027, 1, 5)},
        ],
        lead_id,
    )
    tools.fill_visit_sheet(
        lead_id,
        points=[{"cle": "toiture", "remarque": "Date de réfection ?"}, {"cle": "facade", "etat": "moyen"}],
        documents=[{"cle": "taxe", "etat": "demande"}],
    )
    tools.save_scenario(
        lead_id,
        "Prix affiché",
        {"travaux": 20000, "taux_pret_pct": 3.4, "regime": "lmnpReel"},
        detail_loyers=[{"logement": "T2", "surface": 45, "loyer_mensuel": 480}, {"logement": "T3", "loyer_mensuel": 620}],
    )
    return lead_id


def works_journey(tools, lead_id):
    """Un artisan, un chantier chiffré sur la piste, un devis et des notes."""
    contact = tools.save_contact(
        {"nom": "Paul Exemple", "entreprise": "Exemple Élec", "role": "artisan", "corps_metier": "électricité"}
    )["contact_id"]
    work = tools.save_work(
        {"nom": "Rénovation T2", "imprevus_pct": 10, "debut": date(2027, 3, 1)}, piste_id=lead_id
    )["chantier_id"]
    items = tools.save_work_items(
        work,
        [
            {"nom": "Peinture", "quantite": 62.5, "unite": "m²", "prix_unitaire": 28.35},
            {"nom": "Électricité", "corps_metier": "Électricité", "contact_id": contact, "budget": 4200},
        ],
    )["postes"]
    tools.save_quote(
        work,
        {"libelle": "Devis électricité", "montant": 3980.5, "contact_id": contact, "poste_id": items[1]["poste_id"]},
    )
    tools.add_notes([{"texte": "Relancer le devis", "type": "aFaire"}], chantier_id=work)
    tools.add_notes([{"texte": "Répond vite"}], contact_id=contact)
    return work, contact


def test_model_is_consistent():
    for fields, type_, sub in ((LEAD_FIELDS, "piste", None), (INPUT_FIELDS, "simulation", "inputs")):
        keys = model.blank(type_)
        keys = set(keys[sub] if sub else keys)
        assert {k for k, _ in fields.values()} <= keys
        for key, money in fields.values():
            assert key.endswith("Cents") == money
    # Toutes les hypothèses de l'app sont proposées.
    assert {k for k, _ in INPUT_FIELDS.values()} == set(model.blank("simulation")["inputs"])


def test_samples_for_the_app(tools, pb):
    """Les éléments écrits, relus par l'app dans test/connecteur_test.dart.

    À régénérer avec CONNECTOR_SAMPLES=write après un changement voulu."""
    works_journey(tools, journey(tools))
    fields = ("id", "type", "uid", "data")
    samples = [{k: r[k] for k in fields} for r in pb.records.values()]
    path = Path(__file__).parent / "exemples.json"
    if os.environ.get("CONNECTOR_SAMPLES") == "write":
        path.write_text(json.dumps(samples, ensure_ascii=False, indent=2) + "\n", "utf-8", newline="\n")
    assert json.loads(path.read_text("utf-8")) == samples


def test_create_and_read_back(tools, pb):
    lead_id = journey(tools)
    [lead], [building] = pb.of("piste"), pb.of("immeuble")
    assert lead["askingPriceCents"] == 18500000 and lead["currentRentCents"] == 145050
    assert lead["dpe"] == "E" and lead["status"] == "repere"
    assert lead["buildingId"] == building["id"] == model.building_id(lead_id)
    assert building["status"] == "prospection" and building["companyId"] == ""
    assert [b["name"] for b in pb.of("bien")] == ["Lot 1", "Lot 2", "Lot 3"]

    read = tools.get_lead(lead_id)
    assert read["prix_affiche"] == 185000 and read["loyer_mensuel_actuel"] == 1450.5
    assert len(read["notes"]) == 2 and len(read["lots"]) == 3
    assert read["grille_visite"]["points"]["toiture"]["remarque"] == "Date de réfection ?"
    [scenario] = read["scenarios"]
    assert scenario["hypotheses"]["prix"] == 185000 and scenario["hypotheses"]["loyer_mensuel"] == 1100
    assert read["lien"].endswith(f"#/prospection/projets/{building['id']}")
    assert tools.list_leads()["pistes"][0]["piste_id"] == lead_id


def test_duplicates_are_refused(tools, pb):
    tools.create_lead(dict(LEAD))
    for other in (
        {"titre": "Autre", "lien_annonce": "http://exemple.fr/annonce/123/"},
        {"titre": "Autre", "adresse": "12, Rue Victor-Hugo", "ville": "saint etienne"},
        {"titre": "immeuble rue victor hugo", "ville": "Saint-Etienne"},
    ):
        with pytest.raises(StoreError, match="ressemble"):
            tools.create_lead(other)
    assert len(pb.of("piste")) == 1
    tools.create_lead({"titre": "Autre", "ville": "Lyon"})
    tools.create_lead(dict(LEAD), autoriser_doublon=True)
    assert len(pb.of("piste")) == 3


def test_typed_values_are_protected(tools, pb):
    lead_id = tools.create_lead({"titre": "Maison", "ville": "Lyon", "prix_affiche": 100000})["piste_id"]
    before = copy.deepcopy(pb.records)
    with pytest.raises(StoreError, match="100000 » → « 90000"):
        tools.update_lead(lead_id, {"prix_affiche": 90000, "surface": 80})
    assert pb.records == before
    out = tools.update_lead(lead_id, {"prix_affiche": 100000, "surface": 80, "adresse": "1 rue A"}, etape="analyse")
    assert sorted(out["champs_modifies"]) == ["adresse", "etape", "surface"]
    assert pb.of("immeuble")[0]["address"] == "1 rue A"
    tools.update_lead(lead_id, {"prix_affiche": 90000}, remplacer=True)
    assert pb.of("piste")[0]["askingPriceCents"] == 9000000


def test_unknown_fields_and_newer_clock_are_kept(tools, pb):
    lead_id = tools.create_lead({"titre": "Maison"})["piste_id"]
    record = pb.records[remote_id("piste", lead_id)]
    record["data"] |= {"champFutur": 1, "rating": 4, "offer": {"priceCents": 5}}
    record["t"] = 9_000_000_000_000  # horloge de l'appareil en avance
    tools.update_lead(lead_id, {"ville": "Lyon"})
    assert record["data"]["champFutur"] == 1 and record["data"]["rating"] == 4
    assert record["data"]["offer"] == {"priceCents": 5} and record["data"]["city"] == "Lyon"
    assert record["t"] == 9_000_000_000_001


def test_only_the_app_acquires(tools, pb):
    lead_id = tools.create_lead({"titre": "Maison"})["piste_id"]
    before = copy.deepcopy(pb.records)
    with pytest.raises(StoreError, match="dans l'application"):
        tools.update_lead(lead_id, {}, etape="acquis")
    assert pb.records == before
    with pytest.raises(StoreError, match="commence"):
        tools.create_lead({"titre": "Autre"}, etape="offre")
    # Acquis : la fiche et le carnet se complètent, l'étape ne bouge plus.
    lead = pb.records[remote_id("piste", lead_id)]["data"]
    lead["status"] = "acquis"
    home = pb.records[remote_id("immeuble", lead["buildingId"])]["data"]
    home |= {"status": "location", "name": "Nom au patrimoine"}
    with pytest.raises(StoreError, match="acquis"):
        tools.update_lead(lead_id, {}, etape="visite")
    out = tools.update_lead(lead_id, {"ville": "Lyon"})
    assert out["lien"].endswith(f"#/patrimoine/{lead['buildingId']}")
    tools.add_notes([{"texte": "x"}], lead_id)
    assert pb.records[remote_id("immeuble", lead["buildingId"])]["data"] == home


def test_interrupted_creation_is_completed(tools, pb):
    pb.down_after = 3  # piste, immeuble et premier lot, puis panne
    with pytest.raises(StoreError, match="Ne pas la recréer"):
        tools.create_lead(dict(LEAD))
    [lead] = pb.of("piste")
    assert lead["buildingId"] is None  # l'app aussi voit qu'il faut compléter
    pb.down_after = None
    tools.add_notes([{"texte": "Suite"}], lead["id"])
    [lead] = pb.of("piste")
    assert lead["buildingId"] == model.building_id(lead["id"])
    assert len(pb.of("bien")) == 3 and len(pb.of("immeuble")) == 1
    assert pb.of("note")[0]["buildingId"] == lead["buildingId"]


def test_notes(tools, pb):
    assert tools.add_notes([{"texte": "Générale"}])["notes_ajoutees"] == 1
    assert pb.of("note")[0]["buildingId"] is None and pb.of("note")[0]["date"] == "2026-12-27"
    out = tools.add_notes([{"texte": " Générale "}, {"texte": "Autre"}])
    assert out == {"notes_ajoutees": 1, "deja_presentes": 1}
    with pytest.raises(StoreError, match="échéance"):
        tools.add_notes([{"texte": "ok"}, {"texte": "x", "echeance": date(2027, 1, 1)}])
    assert len(pb.of("note")) == 2


def test_visit_sheet_merges(tools, pb):
    lead_id = tools.create_lead({"titre": "Maison"})["piste_id"]
    tools.fill_visit_sheet(lead_id, points=[{"cle": "toiture", "etat": "bon"}])
    tools.fill_visit_sheet(lead_id, points=[{"cle": "toiture", "remarque": "2015"}, {"cle": "cave", "etat": "moyen"}])
    [sheet] = pb.of("visite")
    assert sheet["answers"]["toiture"] == {"state": "bon", "note": "2015"}
    before = copy.deepcopy(pb.records)
    with pytest.raises(StoreError, match="Toiture"):
        tools.fill_visit_sheet(lead_id, points=[{"cle": "toiture", "etat": "aReprendre"}, {"cle": "sols", "etat": "bon"}])
    assert pb.records == before
    tools.fill_visit_sheet(lead_id, points=[{"cle": "toiture", "etat": "aReprendre"}], remplacer=True)
    assert pb.of("visite")[0]["answers"]["toiture"] == {"state": "aReprendre", "note": "2015"}


def test_scenarios(tools, pb):
    lead_id = tools.create_lead({"titre": "Maison"})["piste_id"]
    with pytest.raises(StoreError, match="prix"):
        tools.save_scenario(lead_id, "A", {"loyer_mensuel": 800})
    with pytest.raises(StoreError, match="total du détail"):
        tools.save_scenario(lead_id, "A", {"prix": 1, "loyer_mensuel": 800}, [{"logement": "T2", "loyer_mensuel": 700}])
    out = tools.save_scenario(lead_id, "A", {"prix": 90000, "loyer_mensuel": 800, "taux_pret_pct": 3.1})
    assert "taux_pret_pct" not in out["hypotheses_non_donnees"]
    assert out["hypotheses_non_donnees"]["frais_notaire"] is None
    with pytest.raises(StoreError, match="existe déjà"):
        tools.save_scenario(lead_id, "a", {"prix": 1})
    # Le suivant part à conditions de prêt égales, pas du même loyer.
    tools.save_scenario(lead_id, "B", {"prix": 80000})
    b = next(s for s in pb.of("simulation") if s["name"] == "B")
    assert b["inputs"]["resaleAtFirstTax"] is True and b["inputs"]["resalePriceCents"] is None
    assert b["inputs"]["loanRatePct"] == 3.1 and b["inputs"]["monthlyRentCents"] == 0

    sim = pb.records[remote_id("simulation", out["scenario_id"])]["data"]
    sim |= {"workProjectIds": ["chantier"], "rentLines": [{"label": "T2", "surface": 1, "rentCents": 80000}]}
    with pytest.raises(StoreError, match="remplacer"):
        tools.save_scenario(lead_id, "A", {"travaux": 5000}, scenario_id=out["scenario_id"])
    tools.save_scenario(lead_id, "A", {"prix": 85000}, scenario_id=out["scenario_id"], remplacer=True)
    sim = pb.records[remote_id("simulation", out["scenario_id"])]["data"]
    assert sim["inputs"]["priceCents"] == 8500000 and sim["inputs"]["monthlyRentCents"] == 80000
    assert sim["workProjectIds"] == ["chantier"] and sim["rentLines"]
    tools.save_scenario(lead_id, "A", {"travaux": 5000, "loyer_mensuel": 900}, scenario_id=out["scenario_id"], remplacer=True)
    sim = pb.records[remote_id("simulation", out["scenario_id"])]["data"]
    assert sim["workProjectIds"] == [] and sim["rentLines"] == []


def test_scenario_with_construction(tools, pb):
    lead_id = tools.create_lead({"titre": "Grange"})["piste_id"]
    given = {
        "prix": 200000,
        "chantier_mois": 18,
        "chantier_frais_mensuels": 258,
        "differe_pret": "partial",
        "part_pret_debloquee_pct": 60,
        "pret_maximum": 300000,
        "frais_vente_pct": 5,
        "indemnites_remboursement_pct": 3,
        "revente_terrain": 38900,
    }
    out = tools.save_scenario(lead_id, "A", given)
    inputs = pb.of("simulation")[0]["inputs"]
    assert inputs["constructionMonths"] == 18 and inputs["constructionMonthlyCents"] == 25800
    assert inputs["loanDeferral"] == "partial" and inputs["maxLoanCents"] == 30000000
    shown = tools.get_lead(lead_id)["scenarios"][0]["hypotheses"]
    assert given.items() <= shown.items()
    # Le différé fait partie des conditions du prêt ; la durée est propre au projet.
    tools.save_scenario(lead_id, "B", {"prix": 1000})
    b = next(s for s in pb.of("simulation") if s["name"] == "B")["inputs"]
    assert b["loanDeferral"] == "partial" and b["drawnSharePct"] == 60
    assert b["constructionMonths"] == 0 and b["maxLoanCents"] is None
    assert b["resaleFeesPct"] == 5 and b["prepaymentPenaltyPct"] == 3
    assert b["landSaleNetCents"] is None

    # Un scénario d'avant ces champs se lit avec les valeurs par défaut.
    sim = pb.records[remote_id("simulation", out["scenario_id"])]["data"]
    for key in ("constructionMonths", "constructionMonthlyCents", "loanDeferral", "drawnSharePct", "maxLoanCents"):
        del sim["inputs"][key]
    old = next(s for s in tools.get_lead(lead_id)["scenarios"] if s["nom"] == "A")["hypotheses"]
    assert old["chantier_mois"] == 0 and old["differe_pret"] == "total" and old["part_pret_debloquee_pct"] == 75


def test_settings_and_files_are_out_of_reach(store, pb):
    for type_ in ("parametres", "fichier", "inconnu"):
        for call in (lambda: store.all(type_), lambda: store.get(type_, "x"), lambda: store.create(type_, {"id": "x"})):
            with pytest.raises(StoreError, match="pas accessibles"):
                call()
    assert pb.requests == []


def test_writing_never_deletes(tools, pb):
    works_journey(tools, journey(tools))
    assert {r.method for r in pb.requests} == {"GET", "POST", "PATCH"}
    assert not any(r["supprime"] for r in pb.records.values())


def test_deleted_elements_stay_deleted(tools, pb):
    lead_id = tools.create_lead({"titre": "Maison"})["piste_id"]
    pb.records[remote_id("piste", lead_id)]["supprime"] = True
    for call in (lambda: tools.get_lead(lead_id), lambda: tools.add_notes([{"texte": "x"}], lead_id)):
        with pytest.raises(StoreError, match="introuvable"):
            call()


def test_errors_never_show_secrets(pb, base):
    import httpx

    wrong = Base("test", base.url, "mauvaise-cle-mauvaise-cle", base.token)
    store = Store(wrong, httpx.Client(transport=httpx.MockTransport(pb.handler)))
    with pytest.raises(StoreError) as e:
        store.create("note", {**model.blank("note"), "id": "a" * 20})
    assert wrong.key not in str(e.value) and wrong.key not in repr(wrong) and wrong.token not in repr(wrong)


def test_paging(store, pb):
    for n in range(1203):
        pb.seed("note", f"1a{n:013d}", {"id": str(n)})
    assert len(store.all("note")) == 1203


@pytest.mark.parametrize("value, expected", [(0, 0), (1450.5, 145050), (0.29, 29), (19.995, 2000), (185000, 18500000)])
def test_cents(value, expected):
    assert cents(value) == expected


def test_euros():
    assert euros(None) is None and euros(18500000) == 185000 and euros(145050) == 1450.5
