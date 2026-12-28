"""Accès à la base de l'app (table « donnees » de PocketBase).

Mêmes règles que l'app (lib/data/sync/sync_remote.dart) : un enregistrement
par élément, la modification la plus récente gagne (champ t). En plus :
- seuls les types d'éléments de l'app sont accessibles : ni les réglages
  (Gmail), ni le contenu des fichiers ;
- une écriture comptable validée ne se crée, ne se modifie et ne se supprime
  jamais ici (le serveur refuse aussi de la modifier) ;
- supprimer, c'est marquer « supprime », comme l'app, et seulement ce que
  Claude a créé (contrôlé dans suivi.py et donnees.py) ;
- une modification repart toujours de ce que le serveur contient, pour garder
  les champs que ce connecteur ne connaît pas.
"""

from __future__ import annotations

import re
import time
from typing import Any, Callable

import httpx

from .config import Base
from .model import PREFIXES

Json = dict[str, Any]

# Type sur le serveur -> préfixe de l'identifiant (SyncType dans l'app).
TYPES = PREFIXES

# Définitif dès sa création, fait par l'app seulement.
FROZEN_TYPES = frozenset({"ecriture"})

DEVICE = "connecteur-claude"
_PATH = "/api/collections/donnees/records"
_PER_PAGE = 500


class StoreError(RuntimeError):
    """Problème à expliquer à Claude (message en français, sans secret)."""


def remote_id(type_: str, uid: str) -> str:
    """Identifiant PocketBase : comme `remoteId` dans l'app."""
    prefix = TYPES[type_]
    clean = re.sub(r"[^a-z0-9]", "", uid.lower())
    size = 15 - len(prefix)
    return prefix + clean.ljust(size, "0")[:size]


class Store:
    def __init__(
        self,
        base: Base,
        client: httpx.Client | None = None,
        clock_ms: Callable[[], int] = lambda: time.time_ns() // 1_000_000,
    ):
        self._clock_ms = clock_ms
        self._client = client or httpx.Client(timeout=20)
        self._url = base.url + _PATH
        self._headers = {"X-Cle-Synchro": base.key}

    def _call(self, method: str, path: str = "", **kwargs) -> httpx.Response:
        try:
            r = self._client.request(method, self._url + path, headers=self._headers, **kwargs)
        except httpx.HTTPError:
            raise StoreError("Le serveur de données ne répond pas. Réessayer dans quelques minutes.") from None
        return r

    @staticmethod
    def _check_type(type_: str) -> None:
        if type_ not in TYPES:
            raise StoreError("Ces données ne sont pas accessibles par ce connecteur.")

    @classmethod
    def _check_writable(cls, type_: str) -> None:
        cls._check_type(type_)
        if type_ in FROZEN_TYPES:
            raise StoreError("Une écriture validée est définitive : elle ne se change pas.")

    def all(self, type_: str) -> list[Json]:
        """Tous les éléments non supprimés d'un type."""
        self._check_type(type_)
        out: list[Json] = []
        page = 1
        while True:
            r = self._call(
                "GET",
                params={
                    "filter": f'type="{type_}" && supprime=false',
                    "sort": "created,id",
                    "perPage": _PER_PAGE,
                    "page": page,
                    "skipTotal": 1,
                },
            )
            if r.status_code != 200:
                raise StoreError(f"Lecture refusée par le serveur de données ({r.status_code}).")
            items = r.json().get("items") or []
            out += [i["data"] for i in items if isinstance(i.get("data"), dict)]
            if len(items) < _PER_PAGE:
                return out
            page += 1

    def record(self, type_: str, uid: str) -> Json | None:
        self._check_type(type_)
        r = self._call("GET", f"/{remote_id(type_, uid)}")
        if r.status_code == 404:
            return None
        if r.status_code != 200:
            raise StoreError(f"Lecture refusée par le serveur de données ({r.status_code}).")
        record = r.json()
        if record.get("type") != type_ or record.get("uid") != uid:
            raise StoreError("Élément inattendu reçu du serveur de données.")
        return record

    def get(self, type_: str, uid: str) -> Json | None:
        record = self.record(type_, uid)
        if record is None or record.get("supprime"):
            return None
        return record.get("data")

    def create(self, type_: str, data: Json, restore: bool = False) -> bool:
        """Crée un élément. Faux s'il existe déjà (jamais écrasé).

        `restore` : un identifiant imposé (une échéance par mois…) peut avoir
        été supprimé ; on le reprend alors."""
        self._check_writable(type_)
        uid = data["id"]
        body = {
            "id": remote_id(type_, uid),
            "type": type_,
            "uid": uid,
            "data": data,
            "supprime": False,
            "t": self._clock_ms(),
            "appareil": DEVICE,
        }
        r = self._call("POST", json=body)
        if r.status_code == 200:
            return True
        known = self.record(type_, uid)
        if known is not None and known.get("supprime") and restore:
            self._replace(known, data)
            return True
        if known is not None:
            return False
        raise StoreError(f"Enregistrement refusé par le serveur de données ({r.status_code}).")

    def update(self, type_: str, uid: str, change: Callable[[Json], Json]) -> Json:
        """Modifie un élément : `change` reçoit une copie de la version du
        serveur et renvoie la nouvelle."""
        record = self.record(type_, uid)
        if record is None or record.get("supprime"):
            raise StoreError("Élément introuvable : il a peut-être été supprimé dans l'application.")
        data = change(dict(record["data"]))
        if data == record["data"]:
            return data
        self._replace(record, data)
        return data

    def delete(self, type_: str, uid: str) -> None:
        """Marque un élément « supprimé », comme l'app : les autres appareils
        l'effacent chez eux."""
        record = self.record(type_, uid)
        if record is not None and not record.get("supprime"):
            self._replace(record, None)

    def references(self, uid: str) -> list[tuple[str, str]]:
        """Les éléments, de tous les types, qui citent cet identifiant (dont
        lui-même) : type et identifiant seulement, jamais leur contenu."""
        out: list[tuple[str, str]] = []
        page = 1
        while True:
            r = self._call(
                "GET",
                params={
                    "filter": f'data~"{uid}" && supprime=false && type!="fichier"',
                    "fields": "type,uid",
                    "sort": "created,id",
                    "perPage": _PER_PAGE,
                    "page": page,
                    "skipTotal": 1,
                },
            )
            if r.status_code != 200:
                raise StoreError(f"Lecture refusée par le serveur de données ({r.status_code}).")
            items = r.json().get("items") or []
            out += [(i["type"], i["uid"]) for i in items]
            if len(items) < _PER_PAGE:
                return out
            page += 1

    def _replace(self, record: Json, data: Json | None) -> None:
        self._check_writable(record["type"])
        body = {
            "type": record["type"],
            "uid": record["uid"],
            "data": data,
            "supprime": data is None,
            # Toujours après la version remplacée, même si l'horloge de
            # l'appareil qui l'a écrite avance.
            "t": max(self._clock_ms(), int(record["t"]) + 1),
            "appareil": DEVICE,
        }
        r = self._call("PATCH", f"/{record['id']}", json=body)
        if r.status_code == 404:
            raise StoreError("Modifié au même moment dans l'application : relire l'élément, puis réessayer.")
        if r.status_code != 200:
            raise StoreError(f"Enregistrement refusé par le serveur de données ({r.status_code}).")
