"""Faux serveur PocketBase, avec les règles de serveur/pb_hooks/ (clé exigée,
création unique, modification seulement si plus récente, pas de suppression)."""

import itertools
import json
import re
from datetime import datetime

import httpx
import pytest

from gestion_mcp.config import Base
from gestion_mcp.store import Store
from gestion_mcp.donnees import Donnees

KEY = "cle-de-synchro-de-test-123"
TOKEN = "t" * 43


class FakePocketBase:
    def __init__(self, key=KEY):
        self.key = key
        self.records = {}
        self.requests = []
        self.down_after = None  # nombre d'écritures acceptées avant la panne

    def of(self, type_):
        return [r["data"] for r in self.records.values() if r["type"] == type_ and not r["supprime"]]

    def seed(self, type_, record_id, data, t=1, supprime=False):
        self.records[record_id] = {
            "id": record_id, "type": type_, "uid": data["id"], "data": data,
            "supprime": supprime, "t": t, "appareil": "iphone",
        }

    def handler(self, request):
        self.requests.append(request)
        path = request.url.path.removeprefix("/api/collections/donnees/records")
        ok = request.headers.get("X-Cle-Synchro") == self.key
        body = json.loads(request.content) if request.content else {}
        if request.method in ("POST", "PATCH") and self.down_after is not None:
            if self.down_after == 0:
                raise httpx.ConnectError("panne")
            self.down_after -= 1
        if request.method == "GET" and not path:
            # Une règle de liste non respectée donne une liste vide.
            page, size = int(request.url.params["page"]), int(request.url.params["perPage"])
            if cited := re.search(r'^data~"([0-9a-f-]{36})" && supprime=false', request.url.params["filter"]):
                assert request.url.params["fields"] == "type,uid"  # jamais le contenu
                found = [
                    {"type": r["type"], "uid": r["uid"]}
                    for r in self.records.values()
                    if ok and not r["supprime"] and cited[1] in json.dumps(r["data"])
                ]
                return httpx.Response(200, json={"items": found[(page - 1) * size : page * size]})
            type_ = re.search(r'type="(\w+)"', request.url.params["filter"])[1]
            found = [r for r in self.records.values() if ok and r["type"] == type_ and not r["supprime"]]
            return httpx.Response(200, json={"items": found[(page - 1) * size : page * size]})
        if request.method == "GET":
            r = self.records.get(path[1:])
            return httpx.Response(200, json=r) if ok and r else httpx.Response(404, json={})
        if request.method == "POST":
            if not ok or body["id"] in self.records or not re.fullmatch(r"[a-z0-9]{15}", body["id"]):
                return httpx.Response(400, json={})
            self.records[body["id"]] = body
            return httpx.Response(200, json=body)
        if request.method == "PATCH":
            r = self.records.get(path[1:])
            if not ok or r is None or body["t"] <= r["t"]:
                return httpx.Response(404, json={})
            r.update(body)
            return httpx.Response(200, json=r)
        return httpx.Response(403, json={})


@pytest.fixture
def pb():
    return FakePocketBase()


@pytest.fixture
def base():
    return Base("test", "https://serveur.test", KEY, TOKEN)


@pytest.fixture
def store(pb, base):
    ticks = itertools.count(1_800_000_000_000)
    return Store(base, httpx.Client(transport=httpx.MockTransport(pb.handler)), lambda: next(ticks))


@pytest.fixture
def tools(store):
    ids = (f"{n:08x}-0000-8000-8000-000000000000" for n in itertools.count(1))
    return Donnees(
        store, "https://app.test/", now=lambda: datetime(2026, 12, 27, 10, 30), new_id=lambda: next(ids)
    )
