"""Les outils, sans le protocole : lecture et écriture de la prospection
(travaux, tâches, annuaire et suppression : suivi.py).

Garanties (testées dans tests/) :
- ni locataires, ni baux, ni dépenses, ni comptabilité ;
- une valeur déjà saisie n'est remplacée que si `remplacer` est demandé ;
- offre, compromis, achat et abandon se décident dans l'application.
"""

from __future__ import annotations

import re
import unicodedata
import uuid
from datetime import date, datetime
from decimal import ROUND_HALF_UP, Decimal
from typing import Any, Callable
from zoneinfo import ZoneInfo

from . import model
from .store import Json, Store, StoreError

PARIS = ZoneInfo("Europe/Paris")


def _instant(value: Any) -> datetime | None:
    """Horodatage de l'app : heure locale sans fuseau, ou heure universelle."""
    try:
        at = datetime.fromisoformat(str(value))
    except ValueError:
        return None
    return at if at.tzinfo else at.replace(tzinfo=PARIS)


# Étapes que Claude peut donner ; les suivantes ouvrent le suivi d'achat.
EDITABLE_STATUS = ("repere", "visite", "analyse")

# Notes de gestion que Claude ne lit pas : location, emprunts, sociétés.
HIDDEN_SUBJECTS = ("locataire", "emprunt", "societe")

# Nom de l'outil -> (clé dans l'app, montant en euros ?)
LEAD_FIELDS: dict[str, tuple[str, bool]] = {
    "titre": ("title", False),
    "lien_annonce": ("url", False),
    "adresse": ("address", False),
    "code_postal": ("postalCode", False),
    "ville": ("city", False),
    "prix_affiche": ("askingPriceCents", True),
    "surface": ("surface", False),
    "nombre_lots": ("lotCount", False),
    "loyer_mensuel_actuel": ("currentRentCents", True),
    "dpe": ("dpe", False),
    "contact_nom": ("contactName", False),
    "contact_telephone": ("contactPhone", False),
    "remarques": ("notes", False),
}

INPUT_FIELDS: dict[str, tuple[str, bool]] = {
    "prix": ("priceCents", True),
    "frais_notaire": ("notaryFeesCents", True),
    "frais_agence": ("agencyFeesCents", True),
    "travaux": ("worksCents", True),
    "mobilier": ("furnitureCents", True),
    "frais_bancaires": ("bankFeesCents", True),
    "apport": ("downPaymentCents", True),
    "taux_pret_pct": ("loanRatePct", False),
    "duree_pret_ans": ("loanYears", False),
    "assurance_pret_pct": ("loanInsurancePct", False),
    "loyer_mensuel": ("monthlyRentCents", True),
    "vacance_pct": ("vacancyPct", False),
    "taxe_fonciere": ("propertyTaxCents", True),
    "assurance_annuelle": ("insuranceCents", True),
    "charges_copro": ("coproChargesCents", True),
    "gestion_pct": ("managementPct", False),
    "entretien_annuel": ("maintenanceCents", True),
    "autres_charges": ("otherChargesCents", True),
    "regime": ("regime", False),
    "tranche_impot_pct": ("marginalTaxPct", False),
    "hausse_loyers_pct": ("rentIndexPct", False),
    "hausse_charges_pct": ("chargesIndexPct", False),
    "valorisation_pct": ("appreciationPct", False),
    "duree_detention_ans": ("holdYears", False),
    "part_terrain_pct": ("landSharePct", False),
}

# Repris du dernier scénario, comme dans l'app : des pistes comparées le sont
# à conditions égales.
_SHARED_INPUTS = (
    "loanRatePct",
    "loanYears",
    "loanInsurancePct",
    "vacancyPct",
    "managementPct",
    "regime",
    "marginalTaxPct",
    "rentIndexPct",
    "chargesIndexPct",
    "appreciationPct",
    "holdYears",
    "landSharePct",
)


def cents(euros: float | int) -> int:
    return int((Decimal(str(euros)) * 100).quantize(Decimal(1), rounding=ROUND_HALF_UP))


def euros(value: int | None) -> float | int | None:
    if value is None:
        return None
    return value // 100 if value % 100 == 0 else value / 100


def _empty(value: Any) -> bool:
    return value is None or value == ""


def _key(text: Any) -> str:
    """Texte comparable : sans accents, casse, ni ponctuation."""
    flat = unicodedata.normalize("NFKD", str(text or "")).encode("ascii", "ignore").decode()
    return " ".join(re.findall(r"[a-z0-9]+", flat.lower()))


def _url_key(url: str | None) -> str:
    return re.sub(r"^https?://(www\.)?|[?#].*$", "", (url or "").strip().lower()).rstrip("/")


def _decode(fields: dict[str, tuple[str, bool]], data: Json) -> Json:
    """Clés de l'app -> noms des outils, montants en euros."""
    return {
        name: euros(data.get(key)) if money else data.get(key)
        for name, (key, money) in fields.items()
    }


def _encode(fields: dict[str, tuple[str, bool]], values: Json) -> Json:
    """Noms des outils -> clés de l'app ; les valeurs non données sont omises."""
    out: Json = {}
    for name, value in values.items():
        if value is None:
            continue
        key, money = fields[name]
        if isinstance(value, str):
            value = value.strip()
        elif isinstance(value, date):
            value = value.isoformat()
        out[key] = cents(value) if money else value
    return out


def uid_of(value: str, name: str) -> str:
    """Identifiant reçu de Claude, contrôlé avant de servir dans une requête."""
    try:
        return str(uuid.UUID(value))
    except (ValueError, AttributeError):
        raise StoreError(f"{name} invalide : utiliser celui donné par les outils de lecture.") from None


class Prospection:
    def __init__(
        self,
        store: Store,
        app_url: str = "",
        now: Callable[[], datetime] = lambda: datetime.now(PARIS),
        new_id: Callable[[], str] = model.new_id,
    ):
        self._store = store
        self._app_url = app_url
        self._now = now
        self._new_id = new_id

    # -- Lecture -----------------------------------------------------------

    def _stamp(self) -> str:
        # Heure locale sans fuseau, comme DateTime.toIso8601String dans l'app.
        return self._now().replace(tzinfo=None).isoformat(timespec="milliseconds")

    def _lead(self, lead_id: str) -> Json:
        lead = self._store.get("piste", uid_of(lead_id, "piste_id"))
        if lead is None:
            raise StoreError("Piste introuvable : voir list_leads.")
        return lead

    def _writable_lead(self, lead_id: str) -> Json:
        lead = self._lead(lead_id)
        if lead.get("status") == "acquis":
            raise StoreError(
                "Ce bien est acquis : il fait partie du patrimoine, que ce connecteur ne modifie pas."
            )
        return self._ensure_project(lead)

    def _link(self, lead: Json) -> Json:
        if not self._app_url or not lead.get("buildingId"):
            return {}
        return {"lien": f"{self._app_url}#/prospection/projets/{lead['buildingId']}"}

    def _summary(self, lead: Json) -> Json:
        return {
            "piste_id": lead["id"],
            "titre": lead.get("title"),
            "etape": model.STATUS.get(lead.get("status"), lead.get("status")),
            "adresse": lead.get("address"),
            "code_postal": lead.get("postalCode"),
            "ville": lead.get("city"),
            "prix_affiche": euros(lead.get("askingPriceCents")),
            "surface": lead.get("surface"),
            "nombre_lots": lead.get("lotCount"),
            "lien_annonce": lead.get("url"),
        }

    def list_leads(self, inclure_terminees: bool = False) -> Json:
        leads = self._store.all("piste")
        done = ("acquis", "abandonne")
        shown = [p for p in leads if inclure_terminees or p.get("status") not in done]
        shown.sort(key=lambda p: str(p.get("createdAt") or ""), reverse=True)
        return {
            "pistes": [self._summary(p) for p in shown],
            "terminees_non_affichees": len(leads) - len(shown),
        }

    def get_lead(self, piste_id: str) -> Json:
        lead = self._lead(piste_id)
        building = lead.get("buildingId")
        notes = [n for n in self._store.all("note") if building and n.get("buildingId") == building]
        notes = [n for n in notes if n.get("subjectType") not in HIDDEN_SUBJECTS]
        if lead.get("status") == "acquis":
            # Le bien est au patrimoine : les notes prises depuis relèvent de
            # la gestion (locataires, travaux…), pas de la prospection.
            limit = _instant(lead.get("statusChangedAt"))
            notes = [n for n in notes if limit and (at := _instant(n.get("createdAt"))) and at <= limit]
        notes.sort(key=lambda n: str(n.get("date") or ""), reverse=True)
        sheet = (self._store.get("visite", building) if building else None) or {}
        lots = [b for b in self._store.all("bien") if building and b.get("buildingId") == building]
        return {
            "piste_id": lead["id"],
            "etape": model.STATUS.get(lead.get("status"), lead.get("status")),
            **_decode(LEAD_FIELDS, lead),
            "derniere_offre": euros(lead.get("offerPriceCents")),
            "visites": lead.get("visits") or [],
            "lots": [{"nom": b.get("name"), "surface": b.get("surface")} for b in lots],
            "notes": [self._show_note(n) for n in notes],
            "grille_visite": {
                "points": {
                    key: {
                        "libelle": model.VISIT_POINTS.get(key, {}).get("libelle", key),
                        "etat": a.get("state"),
                        "remarque": a.get("note") or "",
                    }
                    for key, a in (sheet.get("answers") or {}).items()
                },
                "documents": sheet.get("documents") or {},
            },
            "scenarios": [
                self._show_scenario(s, main=s["id"] == lead.get("mainSimulationId"))
                for s in self._scenarios(lead)
            ],
            **self._link(lead),
        }

    @staticmethod
    def _show_note(note: Json) -> Json:
        return {
            "note_id": note["id"],
            "type": note.get("kind"),
            "date": note.get("date"),
            "texte": note.get("text"),
            "echeance": note.get("dueDate"),
            "faite_le": note.get("doneDate"),
            "fichiers": [f.get("fileName") for f in note.get("files") or []],
        }

    @staticmethod
    def _show_scenario(sim: Json, main: bool = False) -> Json:
        return {
            "scenario_id": sim["id"],
            "nom": sim.get("name"),
            "retenu": main,
            "hypotheses": _decode(INPUT_FIELDS, sim.get("inputs") or {}),
            "detail_loyers": [
                {
                    "logement": r.get("label"),
                    "surface": r.get("surface"),
                    "loyer_mensuel": euros(r.get("rentCents") or 0),
                }
                for r in sim.get("rentLines") or []
            ],
            "remarques": sim.get("notes"),
        }

    def _scenarios(self, lead: Json) -> list[Json]:
        """Scénarios de la piste, le dernier modifié d'abord."""
        building = lead.get("buildingId")
        found = [
            s
            for s in self._store.all("simulation")
            if s.get("opportunityId") == lead["id"] or (building and s.get("buildingId") == building)
        ]
        return sorted(found, key=lambda s: str(s.get("updatedAt") or ""), reverse=True)

    # -- Pistes ------------------------------------------------------------

    def _duplicate(self, new: Json) -> Json | None:
        for lead in self._store.all("piste"):
            same_url = _url_key(new.get("url")) and _url_key(new.get("url")) == _url_key(lead.get("url"))
            same_place = (
                _key(new.get("address"))
                and _key(new.get("address")) == _key(lead.get("address"))
                and _key(new.get("city")) == _key(lead.get("city"))
            )
            same_title = _key(new.get("title")) == _key(lead.get("title")) and _key(
                new.get("city")
            ) == _key(lead.get("city"))
            if same_url or same_place or same_title:
                return lead
        return None

    def create_lead(self, champs: Json, etape: str = "repere", autoriser_doublon: bool = False) -> Json:
        values = _encode(LEAD_FIELDS, champs)
        if _empty(values.get("title")):
            raise StoreError("Le titre est obligatoire.")
        self._check_status(etape)
        if not autoriser_doublon and (known := self._duplicate(values)):
            raise StoreError(
                f"Une piste ressemble déjà à celle-ci : « {known.get('title')} » "
                f"(piste_id {known['id']}, étape {model.STATUS.get(known.get('status'))}). "
                "La compléter avec update_lead et add_notes ; si l'utilisateur confirme que ce "
                "sont deux biens différents, recommencer avec autoriser_doublon=true."
            )
        stamp = self._stamp()
        lead = {
            **model.blank("piste"),
            **values,
            "id": self._new_id(),
            "status": etape,
            "statusChangedAt": stamp,
            "createdAt": stamp,
        }
        lead["dpe"] = lead["dpe"].upper()
        if not self._store.create("piste", lead):
            raise StoreError("Identifiant déjà pris : recommencer.")
        try:
            lead = self._ensure_project(lead)
        except StoreError as exc:
            raise StoreError(
                f"La piste est créée (piste_id {lead['id']}), mais son projet est incomplet : {exc} "
                "Ne pas la recréer ; il sera complété à la prochaine écriture ou par l'application."
            ) from None
        return {"cree": True, **self._summary(lead), **self._link(lead)}

    def _ensure_project(self, lead: Json) -> Json:
        """L'immeuble (hors patrimoine) et les lots de la piste, comme
        `ProjectStore.createProject`. Le lien est posé en dernier : tant qu'il
        manque, l'app et ce connecteur savent que le projet est à compléter."""
        if not _empty(lead.get("buildingId")):
            return lead
        building = model.building_id(lead["id"])
        place = {k: lead.get(k) or "" for k in ("address", "postalCode", "city")}
        created = {"createdAt": lead["createdAt"]}
        self._store.create(
            "immeuble",
            {
                **model.blank("immeuble"),
                **place,
                **created,
                "id": building,
                "name": lead["title"],
                "notes": f"Annonce : {lead['url']}" if lead.get("url") else "",
            },
        )
        count = min(max(lead.get("lotCount") or 1, 1), model.MAX_LOTS)
        for k in range(1, count + 1):
            self._store.create(
                "bien",
                {
                    **model.blank("bien"),
                    **place,
                    **created,
                    "id": model.lot_id(lead["id"], k),
                    "name": lead["title"] if count == 1 else f"Lot {k}",
                    "buildingId": building,
                    "surface": lead.get("surface") if count == 1 else None,
                    "energyClass": lead.get("dpe") or "",
                },
            )
        return self._store.update(
            "piste", lead["id"], lambda p: {**p, "buildingId": p.get("buildingId") or building}
        )

    @staticmethod
    def _check_status(status: str) -> None:
        if status not in EDITABLE_STATUS:
            raise StoreError(
                "Étapes possibles ici : repere, visite, analyse. Offre, compromis, achat et "
                "abandon se décident dans l'application."
            )

    def update_lead(
        self, piste_id: str, champs: Json, etape: str | None = None, remplacer: bool = False
    ) -> Json:
        values = _encode(LEAD_FIELDS, champs)
        if "dpe" in values:
            values["dpe"] = values["dpe"].upper()
        if values.get("title") == "":
            raise StoreError("Le titre ne peut pas être vide.")
        if etape is not None:
            self._check_status(etape)
        if not values and etape is None:
            raise StoreError("Rien à modifier.")
        lead = self._writable_lead(piste_id)
        names = {key: name for name, (key, _) in LEAD_FIELDS.items()}
        money = {key for key, is_money in LEAD_FIELDS.values() if is_money}
        changed: list[str] = []

        def change(p: Json) -> Json:
            diff = {k: v for k, v in values.items() if p.get(k) != v}
            show = lambda k, v: euros(v) if k in money else v  # noqa: E731
            self._guard(
                [
                    f"{names[k]} : « {show(k, p[k])} » → « {show(k, v)} »"
                    for k, v in diff.items()
                    if not _empty(p.get(k))
                ],
                remplacer,
            )
            if etape is not None and etape != p.get("status"):
                if p.get("status") not in EDITABLE_STATUS:
                    raise StoreError(
                        f"La piste est à l'étape « {model.STATUS.get(p.get('status'))} » : "
                        "son étape se change dans l'application."
                    )
                diff |= {"status": etape, "statusChangedAt": self._stamp()}
                changed.append("etape")
            # Autre personne : l'app la rattache à la bonne fiche de l'annuaire.
            if "contactName" in diff:
                diff["contactId"] = None
            changed.extend(names[k] for k in diff if k in names)
            return {**p, **diff}

        lead = self._store.update("piste", lead["id"], change)
        self._sync_building(lead)
        out: Json = {"champs_modifies": changed, **self._summary(lead), **self._link(lead)}
        if "nombre_lots" in changed:
            out["a_savoir"] = "Les lots eux-mêmes s'ajoutent dans l'onglet Lots du projet."
        return out

    def _sync_building(self, lead: Json) -> None:
        """Nom et adresse reportés sur l'immeuble (`ProjectStore.syncBuilding`)."""
        building = self._store.get("immeuble", lead["buildingId"])
        if building is None or building.get("status") not in ("prospection", "acquisition"):
            return
        self._store.update(
            "immeuble",
            building["id"],
            lambda b: {
                **b,
                "name": lead["title"],
                **{k: lead.get(k) or "" for k in ("address", "postalCode", "city")},
            },
        )

    @staticmethod
    def _guard(conflicts: list[str], remplacer: bool) -> None:
        if conflicts and not remplacer:
            raise StoreError(
                "Rien n'a été modifié : des informations sont déjà saisies. "
                + " ; ".join(conflicts)
                + ". Demander à l'utilisateur ; s'il est d'accord, recommencer avec remplacer=true."
            )

    # -- Carnet ------------------------------------------------------------

    def _building(self, immeuble_id: str) -> Json:
        """Immeuble du patrimoine, seulement pour y rattacher un élément."""
        building = self._store.get("immeuble", uid_of(immeuble_id, "immeuble_id"))
        if building is None or building.get("status") in ("prospection", "acquisition"):
            raise StoreError("Immeuble introuvable au patrimoine : voir list_works (pour un projet : piste_id).")
        return building

    def add_notes(
        self,
        notes: list[Json],
        piste_id: str | None = None,
        immeuble_id: str | None = None,
        chantier_id: str | None = None,
        contact_id: str | None = None,
    ) -> Json:
        if sum(map(bool, (piste_id, immeuble_id, chantier_id, contact_id))) > 1:
            raise StoreError("Une note concerne un seul élément : donner un seul identifiant.")
        lead = self._writable_lead(piste_id) if piste_id else None
        # Mêmes clés que NoteTarget dans l'app.
        target: Json = {"buildingId": None, "subjectType": None, "subjectId": None}
        if lead:
            target["buildingId"] = lead["buildingId"]
        elif immeuble_id:
            target["buildingId"] = self._building(immeuble_id)["id"]
        elif chantier_id:
            work = self._store.get("chantier", uid_of(chantier_id, "chantier_id"))
            if work is None:
                raise StoreError("Chantier introuvable : voir list_works.")
            target = {"buildingId": work["buildingId"], "subjectType": "chantier", "subjectId": work["id"]}
        elif contact_id:
            contact = self._store.get("contact", uid_of(contact_id, "contact_id"))
            if contact is None:
                raise StoreError("Contact introuvable : voir list_contacts.")
            target |= {"subjectType": "contact", "subjectId": contact["id"]}
        for n in notes:
            if not n["texte"].strip():
                raise StoreError("Une note est vide : rien n'a été enregistré.")
            if n.get("echeance") and n.get("type") != "aFaire":
                raise StoreError("Une échéance ne va qu'avec le type aFaire : rien n'a été enregistré.")
        known = {
            (n.get("kind"), (n.get("text") or "").strip())
            for n in self._store.all("note")
            if all(n.get(k) == v for k, v in target.items())
        }
        added = 0
        for n in notes:
            kind, text = n.get("type") or "note", n["texte"].strip()
            if (kind, text) in known:
                continue
            known.add((kind, text))
            day: date = n.get("date") or self._now().date()
            due: date | None = n.get("echeance")
            note = {
                **model.blank("note"),
                "id": self._new_id(),
                **target,
                "kind": kind,
                "text": text,
                "date": day.isoformat(),
                "dueDate": due.isoformat() if due else None,
                "createdAt": self._stamp(),
            }
            if not self._store.create("note", note):
                raise StoreError(f"Identifiant déjà pris ; {added} note(s) ajoutée(s) : recommencer.")
            added += 1
        out: Json = {"notes_ajoutees": added}
        if added < len(notes):
            out["deja_presentes"] = len(notes) - added
        return out | (self._link(lead) if lead else {})

    # -- Grille de visite --------------------------------------------------

    def fill_visit_sheet(
        self,
        piste_id: str,
        points: list[Json] | None = None,
        documents: list[Json] | None = None,
        remplacer: bool = False,
    ) -> Json:
        points, documents = points or [], documents or []
        if not points and not documents:
            raise StoreError("Rien à enregistrer.")
        building = self._writable_lead(piste_id)["buildingId"]

        def change(sheet: Json) -> Json:
            answers = dict(sheet.get("answers") or {})
            docs = dict(sheet.get("documents") or {})
            conflicts = []
            for p in points:
                old = answers.get(p["cle"]) or {}
                new = {
                    "state": p.get("etat") or old.get("state"),
                    "note": (p.get("remarque") or "").strip() or old.get("note") or "",
                }
                if new["state"] is None and not new["note"]:
                    raise StoreError(f"Point {p['cle']} : donner un état ou une remarque.")
                label = model.VISIT_POINTS[p["cle"]]["libelle"]
                for field in ("state", "note"):
                    if not _empty(old.get(field)) and old[field] != new[field]:
                        conflicts.append(f"{label} : « {old[field]} » → « {new[field]} »")
                answers[p["cle"]] = new
            for d in documents:
                old_state = docs.get(d["cle"])
                if old_state and old_state != d["etat"]:
                    conflicts.append(
                        f"{model.DOCUMENTS[d['cle']]} : « {old_state} » → « {d['etat']} »"
                    )
                docs[d["cle"]] = d["etat"]
            self._guard(conflicts, remplacer)
            return {**sheet, "answers": answers, "documents": docs, "updatedAt": self._stamp()}

        fresh = {**model.blank("visite"), "id": building}
        if self._store.get("visite", building) is None and self._store.create("visite", change(fresh)):
            pass
        else:
            self._store.update("visite", building, change)
        return {"points_enregistres": len(points), "documents_enregistres": len(documents)}

    # -- Scénarios ---------------------------------------------------------

    def save_scenario(
        self,
        piste_id: str,
        nom: str,
        hypotheses: Json,
        detail_loyers: list[Json] | None = None,
        remarques: str | None = None,
        scenario_id: str | None = None,
        remplacer: bool = False,
    ) -> Json:
        given = _encode(INPUT_FIELDS, hypotheses)
        lines = [
            {
                "label": r["logement"].strip(),
                "surface": r.get("surface"),
                "rentCents": cents(r["loyer_mensuel"]),
            }
            for r in detail_loyers or []
        ]
        if lines:
            total = sum(r["rentCents"] for r in lines)
            if given.setdefault("monthlyRentCents", total) != total:
                raise StoreError(
                    f"Le loyer mensuel ({euros(given['monthlyRentCents'])} €) ne correspond pas au "
                    f"total du détail ({euros(total)} €)."
                )
        nom = nom.strip()
        if not nom:
            raise StoreError("Le scénario doit avoir un nom.")
        lead = self._writable_lead(piste_id)
        existing = self._scenarios(lead)
        stamp = self._stamp()

        if scenario_id:
            if all(s["id"] != scenario_id for s in existing):
                raise StoreError("Scénario introuvable sur cette piste : voir get_lead.")
            if not remplacer:
                raise StoreError(
                    "Modifier un scénario remplace ses hypothèses. Demander à l'utilisateur, puis "
                    "recommencer avec remplacer=true, ou créer un autre scénario (sans scenario_id)."
                )

            def change(s: Json) -> Json:
                out = {**s, "name": nom, "inputs": {**s["inputs"], **given}, "updatedAt": stamp}
                if lines:
                    out["rentLines"] = lines
                elif given.get("monthlyRentCents") not in (None, s["inputs"].get("monthlyRentCents")):
                    out["rentLines"] = []  # le détail ne correspond plus au total
                if remarques is not None:
                    out["notes"] = remarques.strip()
                # Montant donné ici : il ne suit plus le chiffrage des travaux.
                if given.get("worksCents") not in (None, s["inputs"].get("worksCents")):
                    out["workProjectIds"] = []
                return out

            sim = self._store.update("simulation", scenario_id, change)
            return {"modifie": True, **self._show_scenario(sim), **self._link(lead)}

        if any(_key(s.get("name")) == _key(nom) for s in existing):
            raise StoreError(
                f"Un scénario « {nom} » existe déjà sur cette piste : choisir un autre nom, ou "
                "donner son scenario_id pour le modifier."
            )
        blank = model.blank("simulation")
        inputs = blank["inputs"]
        latest = existing or sorted(
            self._store.all("simulation"), key=lambda s: str(s.get("updatedAt") or ""), reverse=True
        )
        if latest:
            inputs |= {k: v for k, v in latest[0]["inputs"].items() if k in _SHARED_INPUTS}
        if lead.get("askingPriceCents"):
            inputs["priceCents"] = lead["askingPriceCents"]
        inputs |= given
        if not inputs["priceCents"]:
            raise StoreError("Donner le prix : la piste n'a pas de prix affiché.")
        sim = {
            **blank,
            "id": self._new_id(),
            "name": nom,
            "opportunityId": lead["id"],
            "buildingId": lead["buildingId"],
            "inputs": inputs,
            "notes": (remarques or "").strip(),
            "rentLines": lines,
            "createdAt": stamp,
            "updatedAt": stamp,
        }
        if not self._store.create("simulation", sim):
            raise StoreError("Identifiant déjà pris : recommencer.")
        missing = {
            name: euros(inputs[key]) if money else inputs[key]
            for name, (key, money) in INPUT_FIELDS.items()
            if key not in given
        }
        return {
            "cree": True,
            "scenario_id": sim["id"],
            "hypotheses_non_donnees": missing,
            "a_savoir": (
                "Ces hypothèses n'ont pas été données : elles viennent du dernier scénario, de la "
                "piste ou des valeurs par défaut (frais_notaire null = estimés par l'application). "
                "Les signaler à l'utilisateur. La rentabilité est calculée par l'application."
            ),
            **self._link(lead),
        }
