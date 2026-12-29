"""Ce que le connecteur sait de l'app : fichier app_model.json, écrit par
test/connecteur_test.dart depuis le code de l'app. Ne pas le modifier à la main."""

from __future__ import annotations

import copy
import json
import uuid
from pathlib import Path
from typing import Any

MODEL: dict[str, Any] = json.loads(
    (Path(__file__).parent / "app_model.json").read_text(encoding="utf-8")
)

PREFIXES: dict[str, str] = MODEL["prefixes"]
STATUS: dict[str, str] = MODEL["etapes"]
REGIMES: dict[str, str] = MODEL["regimes"]
LOAN_DEFERRALS: dict[str, str] = MODEL["differes"]
NOTE_KINDS: dict[str, str] = MODEL["types_note"]
CHECK_STATES: dict[str, str] = MODEL["etats_point"]
DOCUMENT_STATES: dict[str, str] = MODEL["etats_document"]
VISIT_POINTS: dict[str, dict[str, str]] = {p["cle"]: p for p in MODEL["points_visite"]}
DOCUMENTS: dict[str, str] = MODEL["documents"]
MAX_LOTS: int = MODEL["lots_max"]
WORK_STATUS: dict[str, str] = MODEL["etapes_chantier"]
QUOTE_STATUS: dict[str, str] = MODEL["statuts_devis"]
CONTACT_ROLES: dict[str, str] = MODEL["roles_contact"]
TYPE_LABELS: dict[str, str] = MODEL["libelles"]

_NS = "gestion-locative:projet"


def blank(type_: str) -> dict[str, Any]:
    """Élément vide, avec toutes les clés et valeurs par défaut de l'app."""
    return copy.deepcopy(MODEL["modeles"][type_])


# Marque de ce que Claude a créé : un identifiant UUID de version 8. L'app
# n'en fabrique jamais (elle utilise 4 et 5) et un identifiant ne change pas,
# alors que le champ « appareil » est réécrit à chaque modification.
def new_id() -> str:
    bits = uuid.uuid4().int & ~(0xF << 76) | (8 << 76)
    return str(uuid.UUID(int=bits))


def created_here(uid: str) -> bool:
    try:
        parsed = uuid.UUID(uid)
    except ValueError:
        return False
    return parsed.variant == uuid.RFC_4122 and parsed.version == 8


# Mêmes identifiants que l'app (project_service.dart) : si elle complète le
# projet en même temps que nous, elle retombe sur les mêmes éléments.
def building_id(lead_id: str) -> str:
    return str(uuid.uuid5(uuid.NAMESPACE_URL, f"{_NS}:immeuble:{lead_id}"))


def lot_id(lead_id: str, index: int) -> str:
    return str(uuid.uuid5(uuid.NAMESPACE_URL, f"{_NS}:lot:{lead_id}:{index}"))


# Identifiants imposés par l'app, un par mois, par exercice, par bail… : deux
# appareils qui saisissent la même chose retombent sur le même élément.
def installment_id(loan_id: str, day: str) -> str:
    year, month = int(day[:4]), int(day[5:7])
    return str(uuid.uuid5(uuid.NAMESPACE_URL, f"echeance:{loan_id}:{year}-{month}"))


def closing_id(company_id: str, year: int) -> str:
    return str(uuid.uuid5(uuid.NAMESPACE_URL, f"exercice:{company_id}:{year}"))


def inspection_id(lease_id: str, kind: str) -> str:
    return str(uuid.uuid5(uuid.NAMESPACE_URL, f"etat-des-lieux:{lease_id}:{kind}"))


def bank_line_id(company_id: str, account: str, day: str, cents: int, rank: int = 0) -> str:
    return str(uuid.uuid5(uuid.NAMESPACE_URL, f"releve:{company_id}:{account}:{day}:{cents}:{rank}"))
