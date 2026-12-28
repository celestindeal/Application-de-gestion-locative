"""Réglages, lus dans les variables d'environnement (données par run.sh).

Une base (test, prod) n'est ouverte que si sa clé ET son jeton sont donnés :
sans jeton de prod, rien dans ce programme ne peut atteindre la prod.
"""

from __future__ import annotations

import os
import re
from dataclasses import dataclass


class ConfigError(RuntimeError):
    """Réglage manquant ou invalide (message en français, sans secret)."""


KEY_PATTERN = re.compile(r"^[A-Za-z0-9-]{20,}$")
UUID_PATTERN = re.compile(r"^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$")
TOKEN_PATTERN = re.compile(r"^[A-Za-z0-9_-]{32,}$")


@dataclass(frozen=True)
class Base:
    """Une base de données de l'app, et le jeton qui y donne accès."""

    name: str  # « test » ou « prod »
    url: str
    key: str
    token: str
    # Créés par Claude avant la marque (version 1.1.0) : voir model.created_here.
    created: frozenset[str] = frozenset()
    # Fichier où noter les créations dont l'identifiant est imposé.
    register: str | None = None

    @property
    def is_test(self) -> bool:
        return self.name == "test"

    def __repr__(self) -> str:  # jamais de secret dans un journal
        return f"Base({self.name}, {self.url})"


@dataclass(frozen=True)
class Config:
    bases: tuple[Base, ...]
    listen_host: str = "127.0.0.1"
    listen_port: int = 8000
    rate_limit_per_minute: int = 60


def _int(name: str, default: int) -> int:
    raw = os.environ.get(name, "").strip()
    try:
        return int(raw) if raw else default
    except ValueError:
        raise ConfigError(f"Réglage invalide : {name} doit être un nombre.") from None


def _base(name: str) -> Base | None:
    suffix = name.upper()
    url = os.environ.get(f"ADRESSE_{suffix}", "").strip().rstrip("/")
    key = os.environ.get(f"CLE_{suffix}", "").strip()
    token = os.environ.get(f"JETON_{suffix}", "").strip()
    if not key and not token:
        return None
    if not key or not token:
        raise ConfigError(f"Base {name} : il faut la clé ET le jeton (ou aucun des deux).")
    if not KEY_PATTERN.match(key):
        raise ConfigError(f"Base {name} : clé de synchronisation invalide (20 caractères minimum).")
    if not TOKEN_PATTERN.match(token):
        raise ConfigError(f"Base {name} : le jeton doit faire 32 caractères minimum (lettres, chiffres, - et _).")
    if not re.match(r"^https://|^http://127\.0\.0\.1(:|$)", url):
        raise ConfigError(f"Base {name} : l'adresse du serveur doit commencer par https://.")
    created = os.environ.get(f"CREES_{suffix}", "").split()
    if any(not UUID_PATTERN.match(c) for c in created):
        raise ConfigError(f"Base {name} : la liste des éléments déjà créés contient un identifiant invalide.")
    folder = os.environ.get("DOSSIER_DONNEES", "").strip()
    register = os.path.join(folder, f"crees-{name}.json") if folder else None
    return Base(name, url, key, token, frozenset(created), register)


def load_config() -> Config:
    bases = tuple(b for b in (_base("test"), _base("prod")) if b)
    if not bases:
        raise ConfigError("Aucune base réglée : donner au moins la clé et le jeton de test.")
    secrets = [s for b in bases for s in (b.key, b.token)]
    if len(set(secrets)) != len(secrets):
        raise ConfigError("Les clés et les jetons doivent tous être différents.")
    return Config(
        bases=bases,
        listen_host=os.environ.get("LISTEN_HOST", "127.0.0.1").strip(),
        listen_port=_int("LISTEN_PORT", 8000),
        rate_limit_per_minute=max(1, _int("RATE_LIMIT_PER_MINUTE", 60)),
    )
