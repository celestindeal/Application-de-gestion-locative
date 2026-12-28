"""Les champs de l'app : lecture, contrôle et conversion d'après app_model.json.

Une valeur du mauvais genre écrite dans la base empêcherait l'app de relire
l'élément, donc de se synchroniser, sur tous les appareils : rien n'est écrit
sans avoir été contrôlé ici. Côté outils, les montants sont en euros : la clé
`rentCents` de l'app s'appelle `rentEuros`.
"""

from __future__ import annotations

import math
import uuid
from datetime import date, datetime
from decimal import ROUND_HALF_UP, Decimal
from typing import Any

from . import model
from .store import Json, StoreError

FIELDS: dict[str, dict[str, Json]] = model.MODEL["donnees"]

# Nom utilisé par les outils -> type sur le serveur.
GENRES: dict[str, str] = {
    "societe": "societe",
    "immeuble": "immeuble",
    "lot": "bien",
    "locataire": "locataire",
    "bail": "bail",
    "paiement": "paiement",
    "liste_controle": "liste_controle",
    "etat_des_lieux": "etat_des_lieux",
    "emprunt": "emprunt",
    "echeance": "operation_pret",
    "depense": "depense",
    "depense_recurrente": "modele_recurrent",
    "justificatif": "justificatif",
    "alerte": "alerte_justifiee",
    "ancienne_charge": "charge",
    "recherche": "recherche",
    "piste": "piste",
    "visite": "visite",
    "scenario": "simulation",
    "suivi_achat": "acquisition",
    "chantier": "chantier",
    "poste": "tache",
    "devis": "devis_facture",
    "note": "note",
    "contact": "contact",
    "comptabilite": "comptabilite",
    "ecriture_manuelle": "brouillard",
    "ecriture_validee": "ecriture",
    "immobilisation": "immobilisation",
    "exercice": "exercice",
    "ligne_releve": "ligne_releve",
}
GENRE_OF = {t: g for g, t in GENRES.items()}

# Jamais supprimés par Claude : définitif, fichier, ancien format, ou lié à
# l'identifiant d'un autre élément sans qu'on sache qui l'a commencé.
DELETABLE = {
    g: t
    for g, t in GENRES.items()
    if t not in ("ecriture", "justificatif", "visite", "alerte_justifiee", "charge")
}

_MAX_TEXT = 20_000
_MAX_ROWS = 1_000
_MAX_NUMBER = 1e11

# Montants qui peuvent être négatifs.
_SIGNED = {
    "depense.totalCents",
    "depense.lines.*.amountCents",
    "ligne_releve.amountCents",
    "ligne_releve.balanceCents",
    "recherche.minCashflowCents",
    "exercice.bankCents",
    "exercice.otherIncomeCents",
    "exercice.taxAdjustments.*.cents",
}

_BOUNDS: dict[str, tuple[float, float]] = {
    "societe.fiscalYearEndMonth": (1, 12),
    "bail.dueDay": (1, 31),
    "bail.paymentDay": (1, 31),
    "paiement.month": (1, 12),
    "paiement.year": (1990, 2100),
    "exercice.year": (1990, 2100),
    "contact.rating": (0, 5),
    "piste.rating": (0, 5),
    "tache.progress": (0, 100),
    "chantier.contingencyPct": (0, 100),
    "emprunt.annualRatePct": (0, 100),
    "emprunt.insuranceRatePct": (0, 100),
    "emprunt.years": (1, 50),
    "emprunt.deferralMonths": (0, 120),
    "modele_recurrent.everyMonths": (1, 120),
    "immobilisation.years": (0, 100),
}

_ALLOWED: dict[str, tuple[str, ...]] = {
    "bien.energyClass": ("", *"ABCDEFG"),
    "piste.dpe": ("", *"ABCDEFG"),
    "bien.heating": ("", "individuel", "collectif"),
    "bien.hotWater": ("", "individuelle", "collective"),
    "immobilisation.account": ("211500", "213100", "213500", "218400"),
}


def cents(euros: float | int) -> int:
    return int((Decimal(str(euros)) * 100).quantize(Decimal(1), rounding=ROUND_HALF_UP))


def euros(value: int | None) -> float | int | None:
    if value is None:
        return None
    return value // 100 if value % 100 == 0 else value / 100


def title(type_: str, e: Json) -> str:
    """Le nom d'un élément, pour le reconnaître dans une réponse."""
    if type_ == "locataire":
        return f"{e.get('firstName') or ''} {e.get('lastName') or ''}".strip()
    if type_ == "bail":
        return f"bail du {e.get('startDate')}"
    for key in ("name", "title", "company", "supplier", "label", "fileName"):
        if e.get(key):
            return str(e[key])
    return GENRE_OF[type_]


def empty(value: Any) -> bool:
    return value is None or value == "" or value == [] or value == {}


def public(key: str, spec: Json) -> str:
    """Nom d'un champ dans les outils."""
    if spec["type"] == "montant":
        return "euros" if key == "cents" else key.removesuffix("Cents") + "Euros"
    return key


def is_row(spec: Json) -> bool:
    return spec["type"] in ("objet", "ligne")


# -- Lecture ---------------------------------------------------------------


def decode(spec: Json, value: Any) -> Any:
    if value is None:
        return None
    kind = spec["type"]
    if kind == "montant":
        return euros(value)
    if kind == "liste":
        return [decode(spec["de"], v) for v in value]
    if kind == "table":
        return {k: decode(spec["de"], v) for k, v in value.items()}
    if kind == "objet":
        return decode_fields(spec["champs"], value)
    if kind == "ligne":
        return {public(k, s): decode(s, v) for (k, s), v in zip(spec["champs"].items(), value)}
    return value


def decode_fields(fields: dict[str, Json], data: Json) -> Json:
    return {public(k, s): decode(s, data.get(k)) for k, s in fields.items()}


def complete(type_: str, data: Json) -> Json:
    """Un élément écrit par une ancienne version de l'app n'a pas tous les
    champs : même valeur par défaut que l'app quand elle le relit."""

    def fill(fields: dict[str, Json], at: Json, blank: Json) -> Json:
        out = dict(at)
        for key, spec in fields.items():
            default = blank.get(key) if key in blank else spec.get("defaut")
            if key not in out:
                if key != "createdAt":
                    out[key] = default
            elif spec["type"] == "objet" and isinstance(out[key], dict):
                out[key] = fill(spec["champs"], out[key], default if isinstance(default, dict) else {})
            elif spec["type"] == "liste" and spec["de"]["type"] == "objet":
                out[key] = [fill(spec["de"]["champs"], r, {}) for r in out[key] or []]
        return out

    return fill(FIELDS[type_], data, model.blank(type_))


def describe(fields: dict[str, Json], skip: frozenset[str] = frozenset()) -> Json:
    """Les champs, dits simplement."""
    return {public(k, s): _describe(s) for k, s in fields.items() if k not in skip}


def _describe(spec: Json) -> Any:
    kind = spec["type"]
    help_ = spec.get("aide", "")
    if spec.get("requis"):
        help_ = f"obligatoire. {help_}".strip()
    if kind in ("objet", "ligne"):
        out: Any = describe(spec["champs"])
    elif kind == "liste":
        out = [_describe(spec["de"])]
    elif kind == "table":
        out = {"<clé>": _describe(spec["de"])}
    elif kind == "choix":
        out = {"choix": spec["choix"]}
    else:
        name = {
            "texte": "texte",
            "entier": "nombre entier",
            "nombre": "nombre",
            "booleen": "true ou false",
            "date": "AAAA-MM-JJ",
            "instant": "date et heure",
            "montant": "euros",
        }.get(kind) or f"identifiant : {GENRE_OF[spec['vers']]}"
        return f"{name}. {help_}".strip() if help_ else name
    return {"aide": help_, "valeur": out} if help_ else out


# -- Écriture --------------------------------------------------------------


class Encoder:
    """Contrôle et convertit ce que Claude donne. Retient les éléments cités,
    dont l'existence se vérifie ensuite."""

    def __init__(self, type_: str):
        self._type = type_
        self.links: set[tuple[str, str]] = set()

    def fields(
        self, given: Json, old: Json | None, frozen: dict[str, str] | None = None, path: str = ""
    ) -> Json:
        return self._object(FIELDS[self._type], given, old, path or self._type, frozen or {})

    def _object(
        self, fields: dict[str, Json], given: Any, old: Json | None, path: str, frozen: dict[str, str]
    ) -> Json:
        """`old` présent : seuls les champs donnés changent. Absent : les
        autres prennent la valeur par défaut de l'app."""
        if not isinstance(given, dict):
            raise self._error(path, "attendu : un objet avec ses champs")
        names = {public(k, s): k for k, s in fields.items()}
        out: Json = {}
        for name, value in given.items():
            key = names.get(name)
            if key is None:
                raise StoreError(
                    f"Champ inconnu : {self._where(path, name)}. Champs possibles : "
                    f"{', '.join(n for n, k in names.items() if k not in frozen)}."
                )
            if key in frozen:
                raise StoreError(f"{self._where(path, name)} ne s'écrit pas ici : {frozen[key]}")
            out[key] = self._value(fields[key], value, (old or {}).get(key), f"{path}.{key}")
        if old is not None:
            return out
        full: Json = {}
        for key, spec in fields.items():
            if key in out:
                full[key] = out[key]
            elif spec.get("requis"):
                raise self._error(f"{path}.{key}", "obligatoire")
            else:
                full[key] = spec.get("defaut")
        return full

    def _value(self, spec: Json, value: Any, old: Any, path: str) -> Any:
        kind = spec["type"]
        if value is None:
            if spec.get("vide"):
                return None
            if kind == "texte":
                return ""
            raise self._error(path, "ne peut pas être vide")
        if kind == "texte":
            if not isinstance(value, str) or len(value) > _MAX_TEXT:
                raise self._error(path, "attendu : un texte")
            value = value.strip()
            if spec.get("vide") and not value:
                return None
            allowed = _ALLOWED.get(path)
            if allowed is not None and value not in allowed:
                raise self._error(path, f"valeurs possibles : {', '.join(a for a in allowed if a)}")
            return value
        if kind == "booleen":
            if not isinstance(value, bool):
                raise self._error(path, "attendu : true ou false")
            return value
        if kind in ("entier", "nombre", "montant"):
            return self._number(kind, value, path)
        if kind in ("date", "instant"):
            return self._date(value, path)
        if kind == "choix":
            if value not in spec["choix"]:
                choices = ", ".join(f"{k} ({v})" for k, v in spec["choix"].items())
                raise self._error(path, f"choix possibles : {choices}")
            return value
        if kind == "lien":
            if value == "" and old == "":  # projet encore sans société
                return ""
            uid = self._uid(value, path)
            self.links.add((spec["vers"], uid))
            return uid
        if kind == "liste":
            return self._list(spec, value, path)
        if kind == "table":
            return self._table(spec, value, old, path)
        if kind == "ligne":
            row = self._object(
                {k: {**s, "requis": True} for k, s in spec["champs"].items()}, value, None, path, {}
            )
            return [row[k] for k in spec["champs"]]
        old_object = old if isinstance(old, dict) else None
        merged = self._object(spec["champs"], value, old_object, path, {})
        return {**(old_object or {}), **merged}

    def _list(self, spec: Json, value: Any, path: str) -> list[Any]:
        if not isinstance(value, list) or len(value) > _MAX_ROWS:
            raise self._error(path, "attendu : une liste")
        rows = [self._value(spec["de"], v, None, f"{path}.*") for v in value]
        for row in rows:
            # Repère interne d'une ligne : l'app compte dessus.
            for key in ("id", "key"):
                if isinstance(row, dict) and row.get(key) == "":
                    row[key] = str(uuid.uuid4())
        return rows

    def _table(self, spec: Json, value: Any, old: Any, path: str) -> Json:
        if not isinstance(value, dict):
            raise self._error(path, "attendu : un objet { clé : valeur }")
        out = dict(old or {})
        for key, v in value.items():
            if not isinstance(key, str) or not 0 < len(key) <= 200:
                raise self._error(path, "clé invalide")
            if v is None:
                out.pop(key, None)
            else:
                out[key] = self._value(spec["de"], v, None, f"{path}.*")
        return out

    def _number(self, kind: str, value: Any, path: str) -> int | float:
        if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value):
            raise self._error(path, "attendu : un nombre")
        if abs(value) > _MAX_NUMBER / 100:
            raise self._error(path, "nombre trop grand")
        if kind == "entier" and value != int(value):
            raise self._error(path, "attendu : un nombre entier")
        low, high = _BOUNDS.get(path, (-math.inf if path in _SIGNED else 0, math.inf))
        if path.startswith("simulation.") and kind == "nombre":
            low = -math.inf
        if not low <= value <= high:
            raise self._error(path, f"doit être entre {low:g} et {high:g}" if high < math.inf else "négatif")
        if kind == "montant":
            return cents(value)
        return int(value) if kind == "entier" else value

    def _date(self, value: Any, path: str) -> str:
        if isinstance(value, datetime):
            value = value.date()
        if isinstance(value, date):
            return value.isoformat()
        try:
            day = date.fromisoformat(value) if isinstance(value, str) and len(value) == 10 else None
        except ValueError:
            day = None
        if day is None or not 1800 <= day.year <= 2200:
            raise self._error(path, "attendu : une date AAAA-MM-JJ")
        return day.isoformat()

    def _uid(self, value: Any, path: str) -> str:
        try:
            return str(uuid.UUID(value))
        except (ValueError, AttributeError, TypeError):
            raise self._error(path, "identifiant invalide, utiliser celui donné par list_data") from None

    @staticmethod
    def _where(path: str, name: str) -> str:
        inside = path.split(".")[1:]
        return "« " + " › ".join([*(p for p in inside if p != "*"), name]) + " »"

    def _error(self, path: str, why: str) -> StoreError:
        *parent, last = path.split(".")
        if last == "*":
            *parent, last = parent
        name = "euros" if last == "cents" else last.replace("Cents", "Euros")
        return StoreError(f"{self._where('.'.join(parent), name)} : {why}. Rien n'a été enregistré.")


# -- Protection de ce qui est déjà saisi -----------------------------------


def changes(
    fields: dict[str, Json], old: Json, new: Json, blank: Json, prefix: str = ""
) -> tuple[list[str], list[str]]:
    """Ce que `new` remplace, et ce qu'il efface, parmi ce qui était rempli."""
    replaced: list[str] = []
    erased: list[str] = []
    for key, spec in fields.items():
        a, b = old.get(key), new.get(key)
        default = blank.get(key)
        if a == b or empty(a) or a == default:
            continue
        name = prefix + public(key, spec)
        if spec["type"] == "objet" and isinstance(a, dict) and isinstance(b, dict):
            inside = changes(spec["champs"], a, b, default if isinstance(default, dict) else {}, f"{name} › ")
            replaced += inside[0]
            erased += inside[1]
        elif empty(b):
            erased.append(name)
        elif spec["type"] == "liste":
            left = list(b)
            missing = [r for r in a if not _take(left, r)]
            modified, lost = _rows(spec["de"], missing, left)
            if lost:
                erased.append(name)
            elif modified:
                replaced.append(f"{name} : {modified} ligne(s) modifiée(s)")
        elif spec["type"] == "table":
            if set(a) - set(b):
                erased.append(name)
            elif any(a[k] != b[k] for k in a):
                replaced.append(name)
        else:
            replaced.append(f"{name} : « {decode(spec, a)} » → « {decode(spec, b)} »")
    return replaced, erased


def _rows(spec: Json, old: list[Any], new: list[Any]) -> tuple[int, bool]:
    """Lignes de `old` modifiées dans `new` (compléter un vide n'en est pas
    une), et si une ligne ou une information disparaît."""
    if not old:
        return 0, False
    if len(new) < len(old) or not is_row(spec):
        return len(old), True
    if spec["type"] == "ligne":
        return len(old), False
    for key in ("id", "key", "kind"):
        ids = [r.get(key) for r in old]
        if all(ids) and len(set(ids)) == len(ids):
            by_id = {r.get(key): r for r in new}
            if any(i not in by_id for i in ids):
                return len(old), True
            new = [by_id[i] for i in ids]
            break
    blank = {k: s.get("defaut") for k, s in spec["champs"].items()}
    found = [changes(spec["champs"], a, b, blank) for a, b in zip(old, new)]
    return sum(1 for r, _ in found if r), any(e for _, e in found)


def _take(rows: list[Any], row: Any) -> bool:
    if row in rows:
        rows.remove(row)
        return True
    return False
