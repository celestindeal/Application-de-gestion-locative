"""Contrôle d'accès, séparation des bases et protocole MCP de bout en bout."""

import json
import logging

import anyio
import httpx
import pytest
from conftest import KEY, TOKEN, FakePocketBase

from gestion_mcp import server
from gestion_mcp.config import Base, Config, ConfigError, load_config
from gestion_mcp.store import Store

PROD_KEY, PROD_TOKEN = "cle-de-synchro-de-prod-456", "p" * 43
HEADERS = {"Content-Type": "application/json", "Accept": "application/json, text/event-stream"}


def with_server(app, scenario):
    """Lance l'application avec son cycle de vie, comme uvicorn."""

    async def run():
        to_app, from_app = anyio.create_memory_object_stream(5), anyio.create_memory_object_stream(5)
        async with anyio.create_task_group() as tg:
            tg.start_soon(app, {"type": "lifespan"}, to_app[1].receive, from_app[0].send)
            await to_app[0].send({"type": "lifespan.startup"})
            assert (await from_app[1].receive())["type"] == "lifespan.startup.complete"
            transport = httpx.ASGITransport(app=app)
            async with httpx.AsyncClient(transport=transport, base_url="https://c.test") as client:
                await scenario(client)
            await to_app[0].send({"type": "lifespan.shutdown"})
            assert (await from_app[1].receive())["type"] == "lifespan.shutdown.complete"

    anyio.run(run)


async def rpc(client, method, params, token=TOKEN):
    body = {"jsonrpc": "2.0", "id": 1, "method": method, "params": params}
    r = await client.post(f"/mcp/{token}", headers=HEADERS, json=body)
    assert r.status_code == 200, r.text
    return r.json()["result"]


async def call(client, name, args, token=TOKEN):
    result = await rpc(client, "tools/call", {"name": name, "arguments": args}, token)
    text = result["content"][0]["text"]
    return (text if result["isError"] else json.loads(text)), result["isError"]


@pytest.fixture
def two_bases():
    test, prod = FakePocketBase(KEY), FakePocketBase(PROD_KEY)
    bases = (Base("test", "https://t.test", KEY, TOKEN), Base("prod", "https://p.test", PROD_KEY, PROD_TOKEN))
    stores = {
        b.name: Store(b, httpx.Client(transport=httpx.MockTransport(pb.handler)))
        for b, pb in zip(bases, (test, prod))
    }
    return server.build_app(Config(bases, rate_limit_per_minute=60), stores), test, prod


def test_access(two_bases):
    async def scenario(client):
        async def status(path, headers=None):
            return (await client.post(path, headers=headers)).status_code

        for path in ("/", "/mcp", "/mcp/", f"/mcp/{TOKEN[:-1]}", f"/autre/{TOKEN}", f"/mcp/{TOKEN}/x", "/mcp/é"):
            assert await status(path) == 404
        assert await status("/mcp", {"Authorization": "Bearer faux"}) == 404
        assert await status("/mcp", {"Authorization": "Bearer "}) == 404
        assert await status("/mcp", {"Authorization": f"Bearer {TOKEN}"}) != 404
        assert (await client.get("/sante")).text == "ok"

    with_server(two_bases[0], scenario)


def test_each_token_reaches_only_its_base(two_bases, caplog):
    app, test, prod = two_bases

    async def scenario(client):
        init = {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "t", "version": "1"}}
        info = await rpc(client, "initialize", init)
        assert info["serverInfo"]["name"] == "Gestion locative (TEST)" and "base de TEST" in info["instructions"]
        info = await rpc(client, "initialize", init, PROD_TOKEN)
        assert info["serverInfo"]["name"] == "Gestion locative" and "base de TEST" not in info["instructions"]

        listed = (await rpc(client, "tools/list", {}))["tools"]
        assert [t["name"] for t in listed] == [
            "list_leads", "get_lead", "create_lead", "update_lead", "add_notes", "fill_visit_sheet", "save_scenario",
            "list_notes", "update_note", "list_works", "get_work", "save_work", "save_work_items", "save_quote",
            "list_contacts", "save_contact", "describe_data", "list_data", "get_data", "save_data", "delete_item",
        ]
        assert [t["name"] for t in listed if t["annotations"]["readOnlyHint"]] == [
            "list_leads", "get_lead", "list_notes", "list_works", "get_work", "list_contacts",
            "describe_data", "list_data", "get_data",
        ]

        out, error = await call(client, "create_lead", {"champs": {"titre": "Bien confidentiel", "prix_affiche": 90000}})
        assert not error and "/test/#/prospection/projets/" in out["lien"]
        assert len(test.of("piste")) == 1 and prod.records == {} and prod.requests == []
        out, error = await call(client, "create_lead", {"champs": {"titre": "En prod"}}, PROD_TOKEN)
        assert not error and "/test/" not in out["lien"]
        assert len(test.of("piste")) == 1 and len(prod.of("piste")) == 1

    server._quiet_libraries()
    with caplog.at_level(logging.INFO):
        with_server(app, scenario)
    assert "test : create_lead" in caplog.text
    for secret in ("confidentiel", TOKEN, PROD_TOKEN, KEY, PROD_KEY):
        assert secret not in caplog.text


def test_bad_arguments_write_nothing(two_bases):
    app, test, _ = two_bases

    async def scenario(client):
        for champs in (
            {"titre": "x", "prix": 5},  # champ inconnu
            {"titre": "x", "prix_affiche": -1},
            {"titre": "x", "code_postal": "4200"},
            {"titre": "x", "dpe": "Z"},
            {"ville": "Lyon"},  # sans titre
        ):
            _, error = await call(client, "create_lead", {"champs": champs})
            assert error, champs
        assert test.records == {}
        out, _ = await call(client, "create_lead", {"champs": {"titre": "x"}})
        count = len(test.records)
        for name, args in (
            ("fill_visit_sheet", {"points": [{"cle": "inconnu", "etat": "bon"}]}),
            ("add_notes", {"notes": [{"texte": "a", "type": "autre"}]}),
            ("add_notes", {"notes": []}),
            ("update_lead", {"etape": "acquis"}),
        ):
            _, error = await call(client, name, {"piste_id": out["piste_id"], **args})
            assert error, name
        assert len(test.records) == count
        for name, args in (
            ("delete_item", {"genre": "immeuble", "element_id": out["piste_id"]}),
            ("delete_item", {"genre": "depense", "element_id": out["piste_id"]}),
            ("save_work", {"champs": {"nom": "x", "immeuble": "y"}, "piste_id": out["piste_id"]}),
            ("save_contact", {"champs": {"nom": "x", "role": "locataire"}}),
            ("delete_item", {"genre": "ecriture_validee", "element_id": out["piste_id"]}),
            ("save_data", {"genre": "parametres", "champs": {"name": "x"}}),
            ("save_data", {"genre": "immeuble", "champs": {"name": "x"}}),
            ("save_data", {"genre": "ecriture_validee", "champs": {"label": "x"}}),
            ("save_data", {"genre": "locataire", "champs": {}}),
        ):
            _, error = await call(client, name, args)
            assert error, name
        assert len(test.records) == count and not any(r["supprime"] for r in test.records.values())
        done, error = await call(client, "delete_item", {"genre": "piste", "element_id": out["piste_id"]})
        assert not error and done["supprime"] and all(r["supprime"] for r in test.records.values())

    with_server(app, scenario)


def test_rate_limit():
    async def ok(scope, receive, send):
        await server.Gatekeeper._respond(send, 200, scope["path"].encode())

    now = [0.0]
    gate = server.Gatekeeper([(TOKEN, ok, None)], 3, clock=lambda: now[0])

    async def run():
        async with httpx.AsyncClient(transport=httpx.ASGITransport(app=gate), base_url="https://c.test") as c:
            codes = [(await c.post(f"/mcp/{TOKEN}")).status_code for _ in range(4)]
            assert codes == [200, 200, 200, 429]
            now[0] = 61
            assert (await c.post(f"/mcp/{TOKEN}")).text == "/mcp"

    anyio.run(run)


def test_config(monkeypatch):
    def load(**env):
        for name in ("CLE_TEST", "JETON_TEST", "CLE_PROD", "JETON_PROD", "CREES_PROD"):
            monkeypatch.setenv(name, env.get(name, ""))
        monkeypatch.setenv("ADRESSE_TEST", env.get("ADRESSE_TEST", "https://t.test:8443/"))
        monkeypatch.setenv("ADRESSE_PROD", "https://p.test")
        return load_config()

    cfg = load(CLE_TEST=KEY, JETON_TEST=TOKEN)
    assert [(b.name, b.url) for b in cfg.bases] == [("test", "https://t.test:8443")]
    assert len(load(CLE_TEST=KEY, JETON_TEST=TOKEN, CLE_PROD=PROD_KEY, JETON_PROD=PROD_TOKEN).bases) == 2
    prod = {"CLE_PROD": PROD_KEY, "JETON_PROD": PROD_TOKEN}
    ids = ["5b1c9a52-7f0e-4c1a-9d3e-0a1b2c3d4e5f", "5b1c9a52-7f0e-4c1a-9d3e-0a1b2c3d4e60"]
    [base] = load(**prod, CREES_PROD=" ".join(ids)).bases
    assert base.created == set(ids) and load(**prod).bases[0].created == frozenset()
    for bad in (
        {},
        {**prod, "CREES_PROD": "x"},
        {"CLE_TEST": KEY},
        {"JETON_TEST": TOKEN},
        {"CLE_TEST": KEY, "JETON_TEST": "court"},
        {"CLE_TEST": KEY, "JETON_TEST": TOKEN, "ADRESSE_TEST": "http://t.test"},
        {"CLE_TEST": KEY, "JETON_TEST": TOKEN, "CLE_PROD": PROD_KEY, "JETON_PROD": TOKEN},
    ):
        with pytest.raises(ConfigError) as e:
            load(**bad)
        assert KEY not in str(e.value) and TOKEN not in str(e.value)
