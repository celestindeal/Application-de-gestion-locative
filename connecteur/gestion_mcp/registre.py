"""Ce que Claude a créé et dont l'identifiant ne peut pas porter la marque.

Certains éléments ont un identifiant imposé par l'app (une échéance par mois et
par prêt, une clôture par exercice…) : il sert à éviter les doublons entre
appareils. On les note donc ici, avec leur date de création : si l'utilisateur
supprime l'élément puis le recrée, la date change et il redevient le sien.
"""

from __future__ import annotations

import json
import logging
import os
from pathlib import Path

log = logging.getLogger("gestion_mcp")


class Registre:
    def __init__(self, path: str | Path | None = None):
        self._path = Path(path) if path else None
        self._known: dict[str, str] = {}
        if self._path and self._path.exists():
            self._known = json.loads(self._path.read_text("utf-8"))

    def add(self, type_: str, uid: str, created_at: str) -> None:
        self._known[f"{type_}:{uid}"] = created_at
        self._save()

    def remove(self, type_: str, uid: str) -> None:
        if self._known.pop(f"{type_}:{uid}", None) is not None:
            self._save()

    def has(self, type_: str, uid: str, created_at: str | None) -> bool:
        return created_at is not None and self._known.get(f"{type_}:{uid}") == created_at

    def _save(self) -> None:
        if not self._path:
            return
        try:
            fresh = self._path.with_suffix(".nouveau")
            fresh.write_text(json.dumps(self._known, indent=1), "utf-8")
            os.replace(fresh, self._path)
        except OSError as exc:
            # L'élément est créé : au pire, Claude ne pourra pas le supprimer.
            log.warning("registre des créations non enregistré (%s)", type(exc).__name__)
