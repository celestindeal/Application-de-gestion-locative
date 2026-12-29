"""Les outils, sans le protocole : lecture et écriture de la prospection
(travaux, tâches, annuaire et suppression : suivi.py ; toutes les autres
données : donnees.py).

Garanties (testées dans tests/) :
- une valeur déjà saisie n'est remplacée que si `remplacer` est demandé, et ce
  que l'utilisateur a saisi n'est jamais effacé ;
- « acquis » se fait dans l'application, qui demande la société, la date
  d'acte et les frais.
"""

from __future__ import annotations

import re
import unicodedata
import uuid
from datetime import date, datetime
from typing import Any, Callable
from zoneinfo import ZoneInfo

from . import champs as fiche
from . import model
from .champs import cents, euros
from .registre import Registre
from .store import Json, Store, StoreError

PARIS = ZoneInfo("Europe/Paris")


def _instant(value: Any) -> datetime | None:
    """Horodatage de l'app : heure locale sans fuseau, ou heure universelle."""
    try:
        at = datetime.fromisoformat(str(value))
    except ValueError:
        return None
    return at if at.tzinfo else at.replace(tzinfo=PARIS)


# Étapes d'une nouvelle piste, puis celles que Claude peut donner ensuite.
NEW_STATUS = ("repere", "visite", "analyse")
EDITABLE_STATUS = (*NEW_STATUS, "offre", "compromis", "abandonne")
PROJECT_STATUS = ("prospection", "acquisition")


def on_hold(lead: Json) -> bool:
    """Piste en attente : l'étape atteinte est gardée."""
    return bool(lead.get("onHoldSince")) and lead.get("status") not in ("acquis", "abandonne")


# Ce qu'une note peut concerner -> type sur le serveur.
SUBJECTS = {
    "lot": "bien",
    "chantier": "chantier",
    "locataire": "locataire",
    "emprunt": "emprunt",
    "societe": "societe",
    "contact": "contact",
}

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
    "prix_revente": ("resalePriceCents", True),
    "revente_premier_impot": ("resaleAtFirstTax", False),
    "chantier_mois": ("constructionMonths", False),
    "chantier_frais_mensuels": ("constructionMonthlyCents", True),
    "differe_pret": ("loanDeferral", False),
    "part_pret_debloquee_pct": ("drawnSharePct", False),
    "pret_maximum": ("maxLoanCents", True),
    "frais_vente_pct": ("resaleFeesPct", False),
    "indemnites_remboursement_pct": ("prepaymentPenaltyPct", False),
    "revente_terrain": ("landSaleNetCents", True),
}

# Repris du dernier scénario, comme dans l'app : des pistes comparées le sont
# à conditions égales.
_SHARED_INPUTS = (
    "loanRatePct",
    "loanYears",
    "loanInsurancePct",
    "loanDeferral",
    "drawnSharePct",
    "vacancyPct",
    "managementPct",
    "regime",
    "marginalTaxPct",
    "rentIndexPct",
    "chargesIndexPct",
    "appreciationPct",
    "holdYears",
    "landSharePct",
    "resaleFeesPct",
    "prepaymentPenaltyPct",
)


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
        created: frozenset[str] = frozenset(),
        register: Registre | None = None,
    ):
        self._store = store
        self._app_url = app_url
        self._now = now
        self._new_id = new_id
        self._created = created
        self._register = register or Registre()

    # -- Ce qui est à l'utilisateur ----------------------------------------

    def _ours(self, type_: str, uid: str, data: Json) -> bool:
        """Créé par Claude : la marque, la liste d'avant la marque, ou le
        registre pour un identifiant imposé par l'app."""
        return (
            model.created_here(uid)
            or uid in self._created
            or self._register.has(type_, uid, data.get("createdAt"))
        )

    def _keep_users_data(self, type_: str, old: Json, new: Json, skip: tuple[str, ...] = ()) -> None:
        """Refuse d'effacer ce que l'utilisateur a saisi : le remplacer se
        demande, l'effacer se fait dans l'application."""
        if self._ours(type_, old["id"], old):
            return
        fields = {k: s for k, s in fiche.FIELDS[type_].items() if k not in skip}
        _, erased = fiche.changes(fields, old, new, model.blank(type_))
        if erased:
            raise StoreError(
                f"Rien n'a été modifié : cela effacerait des informations saisies par l'utilisateur "
                f"({', '.join(erased)}). Une liste se redonne entière, avec toutes ses lignes et leurs "
                "champs. Pour effacer, l'utilisateur le fait dans l'application."
            )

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
        if lead.get("status") == "acquis" and _empty(lead.get("buildingId")):
            raise StoreError("Cette piste acquise n'a pas d'immeuble : la compléter dans l'application.")
        return self._ensure_project(lead)

    def _link(self, lead: Json) -> Json:
        if not self._app_url or not lead.get("buildingId"):
            return {}
        page = "patrimoine" if lead.get("status") == "acquis" else "prospection/projets"
        return {"lien": f"{self._app_url}#/{page}/{lead['buildingId']}"}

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
            **self._hold(lead),
        }

    @staticmethod
    def _hold(lead: Json) -> Json:
        """Mise en attente (`Opportunity.isOnHold`)."""
        if not on_hold(lead):
            return {}
        return {"en_attente_depuis": lead["onHoldSince"], "motif_attente": lead.get("onHoldReason") or ""}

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
        notes.sort(key=lambda n: str(n.get("date") or ""), reverse=True)
        sheet = (self._store.get("visite", building) if building else None) or {}
        lots = [b for b in self._store.all("bien") if building and b.get("buildingId") == building]
        return {
            "piste_id": lead["id"],
            "immeuble_id": building,
            "etape": model.STATUS.get(lead.get("status"), lead.get("status")),
            **self._hold(lead),
            **_decode(LEAD_FIELDS, lead),
            "derniere_offre": euros(lead.get("offerPriceCents")),
            "visites": lead.get("visits") or [],
            "lots": [{"lot_id": b["id"], "nom": b.get("name"), "surface": b.get("surface")} for b in lots],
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
            # Un ancien scénario n'a pas les champs récents : valeurs par défaut.
            "hypotheses": _decode(
                INPUT_FIELDS, model.blank("simulation")["inputs"] | (sim.get("inputs") or {})
            ),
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
        if etape not in NEW_STATUS:
            raise StoreError("Une nouvelle piste commence à repere, visite ou analyse.")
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
        ours = self._ours("piste", lead["id"], lead)

        def add(type_: str, values: Json) -> None:
            data = {**model.blank(type_), **place, **values, "createdAt": lead["createdAt"]}
            if self._store.create(type_, data) and ours:
                self._register.add(type_, data["id"], data["createdAt"])

        add(
            "immeuble",
            {
                "id": building,
                "name": lead["title"],
                "notes": f"Annonce : {lead['url']}" if lead.get("url") else "",
            },
        )
        count = min(max(lead.get("lotCount") or 1, 1), model.MAX_LOTS)
        for k in range(1, count + 1):
            add(
                "bien",
                {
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

    def update_lead(
        self, piste_id: str, champs: Json, etape: str | None = None, remplacer: bool = False
    ) -> Json:
        values = _encode(LEAD_FIELDS, champs)
        if "dpe" in values:
            values["dpe"] = values["dpe"].upper()
        if values.get("title") == "":
            raise StoreError("Le titre ne peut pas être vide.")
        if not values and etape is None:
            raise StoreError("Rien à modifier.")
        lead = self._writable_lead(piste_id)
        moving = etape is not None and etape != lead.get("status")
        if etape is not None and etape not in EDITABLE_STATUS:
            raise StoreError(
                "« Acquis » se fait dans l'application (« Passer en acquis ») : elle demande la "
                "société, la date d'acte, le prix et les frais."
            )
        if moving and lead.get("status") == "acquis":
            raise StoreError("Ce bien est acquis : son étape ne change plus ici.")
        names = {key: name for name, (key, _) in LEAD_FIELDS.items()}
        money = {key for key, is_money in LEAD_FIELDS.values() if is_money}
        changed: list[str] = []

        def change(p: Json) -> Json:
            diff = {k: v for k, v in values.items() if p.get(k) != v}
            show = lambda k, v: euros(v) if k in money else v  # noqa: E731
            conflicts = [
                f"{names[k]} : « {show(k, p[k])} » → « {show(k, v)} »"
                for k, v in diff.items()
                if not _empty(p.get(k))
            ]
            # Revenir d'une offre, d'un compromis ou d'un abandon.
            if moving and p.get("status") not in NEW_STATUS:
                conflicts.append(f"etape : « {model.STATUS.get(p['status'])} » → « {model.STATUS[etape]} »")
            self._keep_users_data("piste", p, {**p, **diff})
            self._guard(conflicts, remplacer)
            # Autre personne : l'app la rattache à la bonne fiche de l'annuaire.
            if "contactName" in diff:
                diff["contactId"] = None
            changed.extend(names[k] for k in diff if k in names)
            return {**p, **diff}

        lead = self._store.update("piste", lead["id"], change)
        if moving:
            lead = self._set_status(lead, etape)
            changed.append("etape")
        else:
            self._sync_building(lead)
        out: Json = {"champs_modifies": changed, **self._summary(lead), **self._link(lead)}
        if "nombre_lots" in changed:
            out["a_savoir"] = "Les lots eux-mêmes ne changent pas : genre lot de save_data."
        return out

    def _sync_building(self, lead: Json) -> None:
        """Nom, adresse et étape reportés sur l'immeuble du projet
        (`ProjectStore.syncBuilding`)."""
        building = self._store.get("immeuble", lead["buildingId"])
        if building is None or building.get("status") not in PROJECT_STATUS or lead["status"] == "acquis":
            return
        buying = lead["status"] in ("offre", "compromis")
        self._store.update(
            "immeuble",
            building["id"],
            lambda b: {
                **b,
                "name": lead["title"],
                "status": "acquisition" if buying else "prospection",
                **{k: lead.get(k) or "" for k in ("address", "postalCode", "city")},
            },
        )

    def _set_status(self, lead: Json, status: str) -> Json:
        """Change l'étape, et ouvre le suivi d'achat dès l'offre
        (`ProjectStore.setStatus`)."""
        stamp = self._stamp()
        # Abandonner met fin à l'attente.
        ended = {"onHoldSince": None, "onHoldReason": ""} if status == "abandonne" else {}
        lead = self._store.update(
            "piste", lead["id"], lambda p: {**p, "status": status, "statusChangedAt": stamp, **ended}
        )
        self._sync_building(lead)
        building = self._store.get("immeuble", lead["buildingId"])
        if status not in ("offre", "compromis") or building is None or building["status"] not in PROJECT_STATUS:
            return lead
        today = self._now().date().isoformat()
        followed = next(
            (a for a in self._store.all("acquisition") if a.get("buildingId") == building["id"]), None
        )
        if followed is None:
            done = ("offre",) if status == "offre" else ("offre", "compromis")
            blank = model.blank("acquisition")
            price = building.get("purchasePriceCents")
            self._store.create(
                "acquisition",
                {
                    **blank,
                    "id": self._new_id(),
                    "buildingId": building["id"],
                    "opportunityId": lead["id"],
                    "priceCents": lead.get("offerPriceCents") if price is None else price,
                    "agent": lead.get("contactName") or "",
                    "steps": [{**s, "doneDate": today} if s["kind"] in done else s for s in blank["steps"]],
                    "createdAt": stamp,
                },
            )
        elif status == "compromis":

            def check(a: Json) -> Json:
                return {
                    **a,
                    "steps": [
                        {**s, "doneDate": s.get("doneDate") or today} if s["kind"] == "compromis" else s
                        for s in self._steps(a)
                    ],
                }

            self._store.update("acquisition", followed["id"], check)
        return lead

    @staticmethod
    def _steps(acquisition: Json) -> list[Json]:
        """Tous les jalons d'un achat, dans l'ordre, même ceux jamais touchés."""
        known = {s["kind"]: s for s in acquisition.get("steps") or []}
        return [{**s, **known.get(s["kind"], {})} for s in model.blank("acquisition")["steps"]]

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
        if building is None or building.get("status") in PROJECT_STATUS:
            raise StoreError("Immeuble introuvable au patrimoine : voir list_works (pour un projet : piste_id).")
        return building

    def add_notes(
        self,
        notes: list[Json],
        piste_id: str | None = None,
        immeuble_id: str | None = None,
        chantier_id: str | None = None,
        contact_id: str | None = None,
        lot_id: str | None = None,
        locataire_id: str | None = None,
        emprunt_id: str | None = None,
        societe_id: str | None = None,
    ) -> Json:
        subjects = {
            "chantier": chantier_id,
            "contact": contact_id,
            "lot": lot_id,
            "locataire": locataire_id,
            "emprunt": emprunt_id,
            "societe": societe_id,
        }
        if sum(map(bool, (piste_id, immeuble_id, *subjects.values()))) > 1:
            raise StoreError("Une note concerne un seul élément : donner un seul identifiant.")
        lead = self._writable_lead(piste_id) if piste_id else None
        # Mêmes clés que NoteTarget dans l'app.
        target: Json = {"buildingId": None, "subjectType": None, "subjectId": None}
        if lead:
            target["buildingId"] = lead["buildingId"]
        elif immeuble_id:
            target["buildingId"] = self._building(immeuble_id)["id"]
        for subject, given in subjects.items():
            if not given:
                continue
            item = self._store.get(SUBJECTS[subject], uid_of(given, f"{subject}_id"))
            if item is None:
                raise StoreError(f"Aucun élément du genre {subject} avec cet identifiant.")
            target = {
                "buildingId": item.get("buildingId"),
                "subjectType": subject,
                "subjectId": item["id"],
            }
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
                if remarques is not None:
                    out["notes"] = remarques.strip()
                if lines:
                    out["rentLines"] = lines
                elif given.get("monthlyRentCents") not in (None, s["inputs"].get("monthlyRentCents")):
                    out["rentLines"] = []  # le détail ne correspond plus au total
                self._keep_users_data("simulation", s, out)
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
        # Comme dans l'app : en SCI à l'IS, revendre quand l'impôt commence.
        inputs["resaleAtFirstTax"] = True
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
