"""Lire et écrire n'importe quelle donnée de l'app (list_data, save_data…).

Garanties (testées dans tests/test_donnees.py) :
- tout champ est contrôlé (champs.py), et les règles des formulaires de l'app
  sont appliquées : prorata d'un loyer, dépense complète ou non, écriture
  équilibrée, exercice clos… ;
- ce qui est définitif le reste : écriture validée, exercice clos, dépense
  comptabilisée ;
- une valeur déjà saisie n'est remplacée que si `remplacer` est demandé, et une
  information saisie par l'utilisateur n'est jamais effacée ;
- on ne supprime que ce que Claude a créé.
"""

from __future__ import annotations

import calendar
import json
from collections.abc import Callable
from datetime import date
from typing import Any

from . import champs, model
from .champs import FIELDS, GENRE_OF, GENRES, Encoder, empty, euros, public, title
from .store import Json, StoreError
from .suivi import Suivi
from .tools import PROJECT_STATUS as _PROJECT
from .tools import _key, uid_of

_OWN_TOOL = {
    "piste": "create_lead",
    "simulation": "save_scenario",
    "chantier": "save_work",
    "tache": "save_work_items",
    "devis_facture": "save_quote",
    "contact": "save_contact",
    "note": "add_notes",
}

# Jamais écrits, ou jamais créés, avec le motif.
_READ_ONLY = {
    "ecriture": "une écriture validée est définitive ; elle se valide et se corrige dans l'application.",
    "justificatif": "un justificatif se joint dans l'application, avec son fichier.",
    "visite": "utiliser fill_visit_sheet.",
}
_NO_CREATE = {
    **{t: f"utiliser {tool} pour en créer." for t, tool in _OWN_TOOL.items()},
    "alerte_justifiee": "une alerte se justifie dans l'application.",
    "charge": "ancien format, remplacé par le genre depense.",
}

_BY_APP = "l'application s'en charge."
_FROZEN: dict[str, dict[str, str]] = {
    "piste": {
        "status": "utiliser update_lead (etape).",
        "statusChangedAt": _BY_APP,
        "buildingId": _BY_APP,
    },
    "simulation": {
        k: "utiliser save_scenario." for k in ("inputs", "rentLines", "opportunityId", "buildingId", "updatedAt")
    },
    "tache": {"projectId": "un poste ne change pas de chantier."},
    "devis_facture": {"projectId": "un devis ne change pas de chantier.", "kind": "une facture est une dépense."},
    "chantier": {"buildingId": "un chantier ne change pas d'immeuble."},
    "note": {
        **{k: "utiliser add_notes pour une note ailleurs." for k in ("buildingId", "subjectType", "subjectId")},
        "files": "une photo ou un document se joint dans l'application.",
    },
    "paiement": {
        "propertyId": "c'est le lot du bail.",
        "receiptNumber": "numéroté automatiquement.",
        "sentAt": "la quittance s'envoie dans l'application.",
        "sentTo": "la quittance s'envoie dans l'application.",
    },
    "depense": {
        "state": "déduit de ce qui est rempli.",
        "receiptIds": "un justificatif se joint dans l'application.",
        "recurringId": _BY_APP,
        "expectedFile": _BY_APP,
        "legacyType": _BY_APP,
        "legacyId": _BY_APP,
    },
    "brouillard": {
        k: _BY_APP for k in ("fiscalYear", "number", "origin", "originId", "reversesId", "validatedAt")
    },
    "comptabilite": {"openingDone": "vrai dès que les soldes de départ sont équilibrés."},
}
# Font partie de l'identifiant : figés une fois l'élément créé.
_IDENTITY: dict[str, tuple[str, ...]] = {
    "exercice": ("companyId", "year"),
    "operation_pret": ("loanId", "kind"),
    "etat_des_lieux": ("leaseId", "kind"),
    "ligne_releve": ("companyId", "account", "date", "amountCents"),
    "brouillard": ("companyId",),
    "acquisition": ("buildingId", "opportunityId"),
}
# Même identifiant qu'un autre élément.
_SHARED_ID = {"comptabilite": "societe", "liste_controle": "bien"}

_REQUIRED: dict[str, tuple[str, ...]] = {
    "societe": ("name", "kind"),
    "immeuble": ("name", "companyId", "status"),
    "bien": ("name", "buildingId"),
    "locataire": ("lastName",),
    "bail": ("propertyId", "tenantIds", "startDate", "rentCents"),
    "paiement": ("leaseId", "year", "month", "paymentDate"),
    "liste_controle": ("content",),
    "etat_des_lieux": ("leaseId", "kind", "date", "content"),
    "emprunt": ("label", "principalCents", "annualRatePct", "years", "startDate"),
    "operation_pret": ("loanId", "date", "principalCents"),
    "depense": ("companyId", "supplier", "invoiceDate", "totalCents", "lines"),
    "modele_recurrent": ("companyId", "supplier", "amountCents", "everyMonths", "startDate", "line"),
    "recherche": ("name",),
    "acquisition": ("buildingId",),
    "comptabilite": ("regime", "startDate"),
    "brouillard": ("companyId", "date", "label", "lines"),
    "immobilisation": ("companyId", "account", "label", "valueCents", "acquiredOn"),
    "exercice": ("companyId", "year"),
    "ligne_releve": ("companyId", "account", "date", "amountCents", "label"),
}
_DUPLICATE: dict[str, tuple[str, ...]] = {
    "societe": ("name",),
    "immeuble": ("name", "city"),
    "bien": ("name", "buildingId"),
    "locataire": ("firstName", "lastName"),
    "paiement": ("leaseId", "year", "month"),
    "emprunt": ("label", "companyId"),
    "depense": ("companyId", "invoiceDate", "totalCents"),
    "modele_recurrent": ("companyId", "supplier", "amountCents"),
    "recherche": ("name",),
    "acquisition": ("buildingId",),
    "brouillard": ("companyId", "date", "label"),
    "immobilisation": ("companyId", "label", "valueCents"),
}
_DATE: dict[str, str] = {
    "bail": "startDate",
    "paiement": "paymentDate",
    "etat_des_lieux": "date",
    "emprunt": "startDate",
    "operation_pret": "date",
    "depense": "invoiceDate",
    "charge": "date",
    "devis_facture": "date",
    "note": "date",
    "ecriture": "date",
    "brouillard": "date",
    "immobilisation": "acquiredOn",
    "ligne_releve": "date",
}
_LINKED_ROWS = {
    "depense": "depense",
    "loyer": "paiement",
    "depot": "bail",
    "echeance": "operation_pret",
}
_PLACE = {"name", "address", "postalCode", "city"}


class Donnees(Suivi):
    # -- Lecture -----------------------------------------------------------

    def describe_data(self, genre: str) -> Json:
        type_ = GENRES[genre]
        frozen = _FROZEN.get(type_, {})
        out: Json = {"genre": genre, "champs": champs.describe(FIELDS[type_], frozenset({*frozen, "createdAt"}))}
        if why := _READ_ONLY.get(type_):
            return {**out, "ecriture": f"impossible : {why}"}
        if why := _NO_CREATE.get(type_):
            out["creation"] = f"pas avec save_data : {why}"
        elif type_ in _REQUIRED:
            out["obligatoires"] = [public(k, FIELDS[type_][k]) for k in _REQUIRED[type_]]
        if owner := _SHARED_ID.get(type_):
            out["element_id"] = f"toujours donné : c'est celui du genre {GENRE_OF[owner]}."
        if frozen:
            out["champs_automatiques"] = {
                public(k, FIELDS[type_][k]): why for k, why in frozen.items() if k in FIELDS[type_]
            }
        return out

    def list_data(
        self,
        genre: str,
        filtres: Json | None = None,
        recherche: str = "",
        du: date | None = None,
        au: date | None = None,
        limite: int = 50,
        debut: int = 0,
    ) -> Json:
        type_ = GENRES[genre]
        fields = FIELDS[type_]
        names = {public(k, s): k for k, s in fields.items()}
        wanted: Json = {}
        for name, value in (filtres or {}).items():
            if (key := names.get(name)) is None:
                raise StoreError(f"Filtre inconnu : « {name} ». Champs : {', '.join(names)}.")
            wanted[key] = champs.cents(value) if fields[key]["type"] == "montant" and value is not None else value
        day = _DATE.get(type_)
        if (du or au) and not day:
            raise StoreError("Ce genre n'a pas de date pour filtrer.")

        def keep(e: Json) -> bool:
            for key, value in wanted.items():
                mine = e.get(key)
                if not (value in mine if isinstance(mine, list) else mine == value):
                    return False
            when = str(e.get(day) or "") if day else ""
            if (du and when < du.isoformat()) or (au and when > au.isoformat()):
                return False
            text = _key(json.dumps(e, ensure_ascii=False)) if words else ""
            return all(w in text for w in words)

        words = _key(recherche).split()
        found = [e for e in self._store.all(type_) if keep(e)]
        found.sort(key=lambda e: str(e.get(day or "createdAt") or ""), reverse=True)
        page = found[debut : debut + limite]
        abandoned = self._abandoned() if "buildingId" in fields and page else set()
        shown = []
        for e in page:
            row = {"element_id": e["id"], **self._brief(type_, e)}
            if e.get("buildingId") in abandoned:
                row["piste_abandonnee"] = True
            shown.append(row)
        out: Json = {"total": len(found), "elements": shown, "noms": self._names(type_, page)}
        if debut + limite < len(found):
            out["suite"] = f"recommencer avec debut={debut + limite}"
        return out

    @staticmethod
    def _brief(type_: str, data: Json) -> Json:
        """Ce qui est rempli, sans les détails volumineux."""
        blank = model.blank(type_)
        out = {}
        for key, spec in FIELDS[type_].items():
            value = data.get(key)
            if empty(value) or value == blank.get(key) or key == "createdAt":
                continue
            shown = champs.decode(spec, value)
            if isinstance(shown, (list, dict)) and len(json.dumps(shown, ensure_ascii=False)) > 600:
                shown = f"{len(shown)} élément(s), voir get_data"
            elif isinstance(shown, str) and len(shown) > 300:
                shown = shown[:300] + "…"
            out[public(key, spec)] = shown
        return out

    def _names(self, type_: str, elements: list[Json]) -> dict[str, str]:
        """Le nom des éléments cités, pour ne pas avoir à les relire un à un."""
        wanted: dict[str, set[str]] = {}

        def walk(spec: Json, value: Any) -> None:
            if value in (None, ""):
                return
            if spec["type"] == "lien":
                wanted.setdefault(spec["vers"], set()).add(value)
            elif spec["type"] == "liste":
                for v in value:
                    walk(spec["de"], v)
            elif spec["type"] == "objet":
                for k, s in spec["champs"].items():
                    walk(s, value.get(k))

        for e in elements:
            walk({"type": "objet", "champs": FIELDS[type_]}, e)
        return {
            e["id"]: title(t, e)
            for t, ids in wanted.items()
            for e in self._store.all(t)
            if e["id"] in ids
        }

    def get_data(self, genre: str, element_id: str) -> Json:
        type_, uid = GENRES[genre], uid_of(element_id, "element_id")
        data = self._store.get(type_, uid)
        if data is None:
            raise StoreError("Élément introuvable : voir list_data.")
        ours, data = self._ours(type_, uid, data), champs.complete(type_, data)
        return {
            "genre": genre,
            "element_id": uid,
            "cree_par_claude": ours,
            "champs": champs.decode_fields(FIELDS[type_], data),
            "noms": self._names(type_, [data]),
        }

    # -- Écriture ----------------------------------------------------------

    def save_data(
        self,
        genre: str,
        champs_: Json,
        element_id: str | None = None,
        remplacer: bool = False,
        autoriser_doublon: bool = False,
    ) -> Json:
        type_ = GENRES[genre]
        if why := _READ_ONLY.get(type_):
            raise StoreError(f"Genre {genre} : {why}")
        if not champs_:
            raise StoreError("Rien à enregistrer.")
        uid = uid_of(element_id, "element_id") if element_id else None
        old = self._store.get(type_, uid) if uid else None
        owner = _SHARED_ID.get(type_)
        if owner:
            if uid is None:
                raise StoreError(f"Donner element_id : celui du genre {GENRE_OF[owner]}.")
            if old is None and self._store.get(owner, uid) is None:
                raise StoreError(f"Aucun élément du genre {GENRE_OF[owner]} avec cet identifiant.")
        elif uid and old is None:
            raise StoreError("Élément introuvable : voir list_data.")

        frozen = {**_FROZEN.get(type_, {}), "createdAt": _BY_APP}
        if old is not None:
            frozen |= {k: "il identifie l'élément, en créer un autre." for k in _IDENTITY.get(type_, ())}
        elif why := _NO_CREATE.get(type_):
            raise StoreError(f"Genre {genre} : {why}")
        base = old if old is not None else {**model.blank(type_), "id": uid or ""}
        encoder = Encoder(type_)
        given = encoder.fields(champs_, base, frozen)
        for link, target in sorted(encoder.links):
            if self._store.get(link, target) is None:
                raise StoreError(f"Aucun élément du genre {GENRE_OF[link]} avec l'identifiant {target}.")

        if old is None:
            return self._create(type_, genre, base, given, autoriser_doublon)
        return self._update(type_, genre, old, given, remplacer)

    def _create(self, type_: str, genre: str, base: Json, given: Json, twin: bool) -> Json:
        missing = [public(k, FIELDS[type_][k]) for k in _REQUIRED[type_] if empty(given.get(k))]
        if missing:
            raise StoreError(f"Il manque : {', '.join(missing)}. Rien n'a été enregistré.")
        data = {**base, **given}
        if not data["id"]:
            data["id"] = self._identity(type_, data)
        if "createdAt" in data:
            data["createdAt"] = self._stamp()
        data = self._apply_rules(type_, data, given, None)
        if not twin and (known := self._twin(type_, data)):
            raise StoreError(
                f"Un élément semblable existe déjà : « {title(type_, known)} » (element_id "
                f"{known['id']}). Le compléter ; si l'utilisateur confirme que c'est autre chose, "
                "recommencer avec autoriser_doublon=true."
            )
        marked = model.created_here(data["id"])
        if not self._store.create(type_, data, restore=not marked):
            raise StoreError(f"Existe déjà (element_id {data['id']}) : le compléter.")
        if not marked:
            self._register.add(type_, data["id"], data["createdAt"])
        self._after(type_, data)
        return {"cree": True, "genre": genre, "element_id": data["id"], **self._remarks(type_, data)}

    def _update(self, type_: str, genre: str, old: Json, given: Json, remplacer: bool) -> Json:
        uid = old["id"]

        old = champs.complete(type_, old)

        def change(stored: Json) -> Json:
            current = champs.complete(type_, stored)
            data = self._apply_rules(type_, {**current, **given}, given, current)
            self._protect(type_, current, data, given, remplacer)
            return stored if data == current else data

        data = champs.complete(type_, self._store.update(type_, uid, change))
        changed = [public(k, s) for k, s in FIELDS[type_].items() if data.get(k) != old.get(k)]
        if changed:
            self._after(type_, data)
        return {"genre": genre, "element_id": uid, "champs_modifies": changed, **self._remarks(type_, data)}

    def _protect(self, type_: str, old: Json, new: Json, given: Json, remplacer: bool) -> None:
        """Ce qui est déjà saisi : le remplacer se demande, l'effacer se fait
        dans l'application (sauf pour ce que Claude a créé)."""
        # Un budget de poste se recalcule quand on donne quantité et prix.
        keys = given.keys() | ({"budgetCents"} if type_ == "tache" else set())
        fields = {k: s for k, s in FIELDS[type_].items() if k in keys}
        replaced, erased = champs.changes(fields, old, new, model.blank(type_))
        self._keep_users_data(type_, old, {**old, **{k: new[k] for k in fields}})
        self._guard([*replaced, *(f"{e} : effacé" for e in erased)], remplacer)

    def _identity(self, type_: str, d: Json) -> str:
        if type_ == "exercice":
            return model.closing_id(d["companyId"], d["year"])
        if type_ == "operation_pret" and d["kind"] == "echeance":
            return model.installment_id(d["loanId"], d["date"])
        if type_ == "etat_des_lieux":
            return model.inspection_id(d["leaseId"], d["kind"])
        if type_ == "ligne_releve":
            return model.bank_line_id(d["companyId"], d["account"], d["date"], d["amountCents"])
        return self._new_id()

    def _twin(self, type_: str, data: Json) -> Json | None:
        if type_ == "bail":
            ends = lambda b: b.get("endDate") or "9999"  # noqa: E731
            return next(
                (
                    b
                    for b in self._store.all("bail")
                    if b.get("propertyId") == data["propertyId"]
                    and b["startDate"] <= ends(data)
                    and data["startDate"] <= ends(b)
                ),
                None,
            )
        keys = _DUPLICATE.get(type_)
        if not keys:
            return None
        same = lambda e: tuple(_key(e.get(k)) for k in keys)  # noqa: E731
        return next(
            (e for e in self._store.all(type_) if same(e) == same(data) and e.get("state") != "annulee"), None
        )

    # -- Règles des formulaires de l'app ------------------------------------

    def _apply_rules(self, type_: str, data: Json, given: Json, old: Json | None) -> Json:
        """Complète et contrôle un élément avant de l'enregistrer."""
        self._places(type_, data)
        rule: Callable[[Json, Json, Json | None], None] | None = getattr(self, f"_rule_{type_}", None)
        if rule:
            rule(data, given, old)
        return data

    def _places(self, type_: str, data: Json) -> None:
        """Lot, immeuble et société doivent aller ensemble."""
        rows = [data, *(r for r in data.get("lines") or [] if isinstance(r, dict))]
        if isinstance(data.get("line"), dict):
            rows.append(data["line"])
        company = data.get("companyId") if type_ in (
            "depense", "modele_recurrent", "immobilisation", "brouillard"
        ) else None
        for row in rows:
            if row.get("propertyId") and "buildingId" in row:
                lot = self._need("bien", row["propertyId"])
                if row["buildingId"] is None:
                    row["buildingId"] = lot.get("buildingId")
                elif row["buildingId"] != lot.get("buildingId"):
                    raise StoreError("Ce lot n'est pas dans cet immeuble : rien n'a été enregistré.")
            if row.get("general") and row.get("buildingId"):
                raise StoreError("Une ligne est soit générale, soit sur un immeuble.")
            if company and row.get("buildingId"):
                building = self._need("immeuble", row["buildingId"])
                if building.get("companyId") not in ("", company):
                    raise StoreError("Cet immeuble appartient à une autre société : rien n'a été enregistré.")

    def _need(self, type_: str, uid: str) -> Json:
        found = self._store.get(type_, uid)
        if found is None:
            raise StoreError(f"Aucun élément du genre {GENRE_OF[type_]} avec l'identifiant {uid}.")
        return champs.complete(type_, found)

    @staticmethod
    def _named(data: Json, key: str = "name") -> None:
        if empty(data.get(key)):
            raise StoreError("Le nom ne peut pas être vide.")

    def _rule_societe(self, data: Json, given: Json, old: Json | None) -> None:
        self._named(data)
        before = old["kind"] if old else None
        if data["kind"] != before and "personal" in (data["kind"], before):
            raise StoreError("Le patrimoine en nom propre est une fiche unique, créée par l'application.")
        if old and data["fiscalYearEndMonth"] != old["fiscalYearEndMonth"] and self._closed(data["id"]):
            raise StoreError("Un exercice est clos : le mois de clôture ne change plus.")

    def _rule_immeuble(self, data: Json, given: Json, old: Json | None) -> None:
        self._named(data)
        project = bool(old) and old["status"] in _PROJECT
        if project:
            if data["status"] != old["status"]:
                raise StoreError("Ce bien est un projet : son étape se change avec update_lead.")
            if any(k in _PLACE and v != old[k] for k, v in given.items()):
                raise StoreError("Ce bien est un projet : son nom et son adresse se changent avec update_lead.")
        elif data["status"] in _PROJECT:
            raise StoreError("Pour un bien à acheter, créer une piste (create_lead).")
        elif not data["companyId"]:
            raise StoreError("Un immeuble du patrimoine a une société propriétaire.")

    def _rule_bien(self, data: Json, given: Json, old: Json | None) -> None:
        self._named(data)
        if not data["buildingId"]:
            raise StoreError("Un lot est dans un immeuble.")

    def _rule_locataire(self, data: Json, given: Json, old: Json | None) -> None:
        self._named(data, "lastName")
        if data["email"] and "@" not in data["email"]:
            raise StoreError("Adresse mail invalide.")

    def _rule_bail(self, data: Json, given: Json, old: Json | None) -> None:
        if not data["tenantIds"]:
            raise StoreError("Un bail a au moins un locataire.")
        data["tenantIds"] = list(dict.fromkeys(data["tenantIds"]))
        self._dates(data["startDate"], data["endDate"])

    @staticmethod
    def _period(lease: Json, year: int, month: int) -> tuple[date, date, float]:
        """Jours du mois couverts par le bail, et leur part du mois."""
        days = calendar.monthrange(year, month)[1]
        first, last = date(year, month, 1), date(year, month, days)
        start = max(first, date.fromisoformat(lease["startDate"]))
        end = min(last, date.fromisoformat(lease["endDate"])) if lease.get("endDate") else last
        if start > end:
            raise StoreError("Le bail ne couvre pas ce mois : rien n'a été enregistré.")
        return start, end, ((end - start).days + 1) / days

    def _rule_paiement(self, data: Json, given: Json, old: Json | None) -> None:
        if old:
            return
        lease = self._need("bail", data["leaseId"])
        year, month = data["year"], data["month"]
        start, end, share = self._period(lease, year, month)
        for key in ("rentCents", "chargesCents"):
            if key not in given:
                full = lease[key]
                data[key] = full if share == 1 else int(full * share + 0.5)
        if "paidCents" not in given:
            data["paidCents"] = data["rentCents"] + data["chargesCents"]
        data["propertyId"] = lease["propertyId"]
        data["periodStart"] = data["periodStart"] or start.isoformat()
        data["periodEnd"] = data["periodEnd"] or end.isoformat()
        numbers = [0]
        for p in self._store.all("paiement"):
            head, _, tail = str(p.get("receiptNumber") or "").partition("-")
            if head == str(year) and tail.isdigit():
                numbers.append(int(tail))
        data["receiptNumber"] = f"{year}-{max(numbers) + 1:03d}"

    def _rule_etat_des_lieux(self, data: Json, given: Json, old: Json | None) -> None:
        lease = self._need("bail", data["leaseId"])
        if data["propertyId"] not in ("", lease["propertyId"]):
            raise StoreError("Ce lot n'est pas celui du bail.")
        data["propertyId"] = lease["propertyId"]

    def _rule_emprunt(self, data: Json, given: Json, old: Json | None) -> None:
        self._named(data, "label")
        if data["principalCents"] <= 0:
            raise StoreError("Donner le capital emprunté.")

    def _rule_operation_pret(self, data: Json, given: Json, old: Json | None) -> None:
        if old and old["kind"] == "echeance" and data["date"][:7] != old["date"][:7]:
            raise StoreError("Une échéance ne change pas de mois : en créer une autre.")
        if data["kind"] == "deblocage" and (data["interestCents"] or data["insuranceCents"]):
            raise StoreError("Un déblocage n'a ni intérêts ni assurance : ils vont dans l'échéance.")

    @staticmethod
    def _missing(data: Json) -> list[str]:
        """Ce qui manque à une dépense, comme `Expense.missing`."""
        lines = data["lines"]
        blank = lambda k: not str(data.get(k) or "").strip()  # noqa: E731
        tests = (
            (not data["companyId"], "l'entité"),
            (blank("supplier"), "le fournisseur"),
            (data["totalCents"] == 0, "le montant"),
            (any(r["category"] is None for r in lines), "la catégorie"),
            (any(not r["general"] and r["buildingId"] is None for r in lines), "le bien"),
            (
                not lines or sum(r["amountCents"] for r in lines) != data["totalCents"],
                "une ventilation égale au total",
            ),
            (data["paymentDate"] is not None and data["payer"] is None, "le moyen de paiement"),
            (data["payer"] == "personne" and blank("payerName"), "la personne qui a payé"),
            (
                not data["receiptIds"] and blank("noReceiptReason"),
                "le justificatif (ou le motif de son absence)",
            ),
            (
                any(r["category"] == "deplacements" for r in lines) and blank("notes"),
                "la date, le trajet et le motif du déplacement (en notes)",
            ),
        )
        return [label for test, label in tests if test]

    def _rule_depense(self, data: Json, given: Json, old: Json | None) -> None:
        state = (old or {}).get("state")
        if state == "comptabilisee":
            raise StoreError("Dépense comptabilisée : annuler d'abord son écriture dans l'application.")
        if state == "annulee":
            raise StoreError("Dépense annulée : la rétablir d'abord dans l'application.")
        if data["openingLineId"] and "openingLineId" in given:
            self._opening_line(data)
        data["state"] = "aCompleter" if self._missing(data) else "validee"

    def _opening_line(self, data: Json) -> None:
        book = self._store.get("comptabilite", data["companyId"]) or {}
        if all(line["id"] != data["openingLineId"] for line in book.get("opening") or []):
            raise StoreError("Solde de départ introuvable dans la comptabilité de cette société.")

    def _rule_modele_recurrent(self, data: Json, given: Json, old: Json | None) -> None:
        self._named(data, "supplier")
        self._dates(data["startDate"], data["endDate"])

    def _rule_tache(self, data: Json, given: Json, old: Json | None) -> None:
        self._named(data)
        self._measure(data, given)
        self._dates(data["startDate"], data["endDate"])

    def _rule_chantier(self, data: Json, given: Json, old: Json | None) -> None:
        self._named(data)
        self._dates(data["startDate"], data["endDate"])

    def _rule_note(self, data: Json, given: Json, old: Json | None) -> None:
        self._named(data, "text")
        if data["kind"] != "aFaire" and (given.get("dueDate") or given.get("doneDate")):
            raise StoreError("Une échéance ne va qu'avec le type aFaire.")

    def _rule_contact(self, data: Json, given: Json, old: Json | None) -> None:
        if empty(data["name"]) and empty(data["company"]):
            raise StoreError("Un contact doit garder un nom ou une entreprise.")

    def _rule_devis_facture(self, data: Json, given: Json, old: Json | None) -> None:
        quote = data["kind"] == "devis"
        if quote != (data["status"] in model.QUOTE_STATUS):
            raise StoreError("Cette étape ne va pas avec un devis." if quote else "Cette étape est celle d'un devis.")

    def _rule_piste(self, data: Json, given: Json, old: Json | None) -> None:
        self._named(data, "title")
        if given.get("offer") and "offerPriceCents" not in given:
            data["offerPriceCents"] = data["offer"]["priceCents"]
        # Autre personne : l'app la rattache à la bonne fiche de l'annuaire.
        if "contactName" in given and "contactId" not in given and data["contactName"] != old["contactName"]:
            data["contactId"] = None
        if given.get("mainSimulationId"):
            if all(s["id"] != data["mainSimulationId"] for s in self._scenarios(data)):
                raise StoreError("Ce scénario n'est pas celui de cette piste.")

    def _rule_acquisition(self, data: Json, given: Json, old: Json | None) -> None:
        if "steps" in given:
            # On ne donne que les jalons qui changent.
            rows = {s["kind"]: s for s in given["steps"]}
            before = self._steps(old or {})
            data["steps"] = [
                {**s, **{k: v for k, v in rows.get(s["kind"], {}).items() if not empty(v)}} for s in before
            ]
        building = self._need("immeuble", data["buildingId"])
        if building["status"] in _PROJECT and self._step_done(data, "acte"):
            raise StoreError("L'acte signé fait entrer le bien au patrimoine : utiliser « Passer en acquis » dans l'application.")

    @staticmethod
    def _step_done(data: Json, kind: str) -> bool:
        return any(s["kind"] == kind and s["doneDate"] for s in data["steps"])

    # Comptabilité

    def _closed(self, company: str) -> set[int]:
        return {
            e["fiscalYear"]
            for e in self._store.all("ecriture")
            if e.get("companyId") == company and e.get("origin") == "cloture"
        }

    def _book(self, company: str) -> Json:
        book = self._store.get("comptabilite", company)
        if book is None:
            raise StoreError("Cette société n'a pas encore de comptabilité : la créer d'abord (genre comptabilite).")
        return book

    def _rule_comptabilite(self, data: Json, given: Json, old: Json | None) -> None:
        kind = self._need("societe", data["id"])["kind"]
        allowed = {"personal": "lmnpReel", "sciIs": "sciIs"}.get(kind)
        if data["regime"] != allowed:
            raise StoreError("L'application ne tient la comptabilité que du nom propre (lmnpReel) et d'une SCI à l'IS (sciIs).")
        if "opening" in given:
            gap = sum(r["debitCents"] - r["creditCents"] for r in data["opening"])
            data["openingDone"] = gap == 0

    def _rule_brouillard(self, data: Json, given: Json, old: Json | None) -> None:
        company = self._need("societe", data["companyId"])
        if data["date"] < self._book(company["id"])["startDate"]:
            raise StoreError("Date antérieure au début de la comptabilité.")
        day = date.fromisoformat(data["date"])
        year = day.year + (day.month > company["fiscalYearEndMonth"])
        if {year, data["fiscalYear"] if old else year} & self._closed(company["id"]):
            raise StoreError(f"L'exercice {year} est clos.")
        lines = data["lines"]
        if len(lines) < 2:
            raise StoreError("Une écriture a au moins deux lignes.")
        for r in lines:
            if (r["debitCents"] == 0) == (r["creditCents"] == 0):
                raise StoreError("Chaque ligne est soit au débit, soit au crédit.")
            if not (r["account"].isdigit() and len(r["account"]) == 6):
                raise StoreError("Un compte a six chiffres, ex. 615200.")
        debit, credit = (sum(r[k] for r in lines) for k in ("debitCents", "creditCents"))
        if debit != credit:
            raise StoreError(f"Écriture déséquilibrée : débit {euros(debit)} €, crédit {euros(credit)} €.")
        data |= {"fiscalYear": year, "origin": "manuelle", "originId": data["id"]}

    def _rule_immobilisation(self, data: Json, given: Json, old: Json | None) -> None:
        self._named(data, "label")
        self._book(data["companyId"])
        land = data["account"] == "211500"
        if land:
            data |= {"years": 0, "annualCents": None, "priorCents": 0}
        elif not data["years"]:
            raise StoreError("Donner la durée d'amortissement (years).")
        if (data["disposedOn"] is None) != (data["disposal"] is None):
            raise StoreError("Une sortie a une date (disposedOn) et un motif (disposal).")
        if data["priorCents"] > data["valueCents"]:
            raise StoreError("Les amortissements déjà comptés dépassent la valeur.")
        if data["openingLineId"] and "openingLineId" in given:
            self._opening_line(data)
        for s in data["sources"]:
            if s["line"] >= len(self._need("depense", s["expenseId"])["lines"]):
                raise StoreError("Ligne de dépense introuvable (la première est 0).")
        free = {"label", "notes", "disposedOn", "disposal", "salePriceCents", "disposalReason"}
        if old and any(data[k] != old[k] for k in given.keys() - free):
            if any(t == "ecriture" for t, _ in self._store.references(old["id"])):
                raise StoreError("Des écritures sont validées : le plan d'amortissement ne change plus.")

    def _rule_exercice(self, data: Json, given: Json, old: Json | None) -> None:
        book = self._book(data["companyId"])
        closed = data["year"] in self._closed(data["companyId"])
        if closed and given.keys() - {"allocation", "companyId", "year"}:
            raise StoreError("Exercice clos : il ne change plus.")
        if given.get("allocation") and not (closed and book["regime"] == "sciIs"):
            raise StoreError("Le résultat s'affecte une fois l'exercice clos, pour une SCI à l'IS.")

    def _rule_ligne_releve(self, data: Json, given: Json, old: Json | None) -> None:
        for link in data["links"] if "links" in given else ():
            type_ = _LINKED_ROWS.get(link["kind"])
            uid = uid_of(link["id"], "id")
            if type_ is None:
                known = any(uid == e.get("originId") for t in ("brouillard", "ecriture") for e in self._store.all(t))
            else:
                known = self._store.get(type_, uid) is not None
            if not known:
                raise StoreError(f"Aucun élément à relier avec l'identifiant {uid}.")

    # -- Suites d'un enregistrement -----------------------------------------

    def _after(self, type_: str, data: Json) -> None:
        if type_ == "piste" and data.get("buildingId"):
            self._sync_building(data)
        if type_ == "acquisition":
            self._follow_steps(data)

    def _follow_steps(self, data: Json) -> None:
        """La piste suit les jalons (`ProjectStore.onStepsChanged`)."""
        lead = next((p for p in self._store.all("piste") if p.get("buildingId") == data["buildingId"]), None)
        order = list(model.STATUS)
        target = next((s for s in ("compromis", "offre") if self._step_done(data, s)), None)
        if lead is None or target is None or lead["status"] in ("acquis", "abandonne"):
            return
        if order.index(lead["status"]) < order.index(target):
            self._set_status(lead, target)

    def _remarks(self, type_: str, data: Json) -> Json:
        if type_ == "depense":
            missing = self._missing(data)
            return {"a_completer": missing} if missing else {"etat": "validée"}
        if type_ == "paiement":
            return {
                "loyer_du": euros(data["rentCents"]),
                "charges_dues": euros(data["chargesCents"]),
                "recu": euros(data["paidCents"]),
                "quittance": data["receiptNumber"],
                "a_savoir": "La quittance n'est pas envoyée : cela se fait dans l'application.",
            }
        if type_ == "comptabilite" and not data["openingDone"]:
            return {"a_savoir": "Les soldes de départ ne sont pas équilibrés : l'application ne les reprend pas."}
        if type_ == "brouillard":
            return {"a_savoir": "Écriture au brouillard : l'utilisateur la valide dans l'application."}
        if type_ == "modele_recurrent" and data["automatic"]:
            return {"a_savoir": "L'application enregistrera seule chaque échéance, y compris celles déjà passées."}
        return {}

    # -- Suppression -------------------------------------------------------

    def _refuse_deletion(self, type_: str, data: Json) -> None:
        why = None
        if type_ == "paiement" and data.get("sentAt"):
            why = "la quittance a été envoyée au locataire"
        elif type_ == "depense" and data.get("receiptIds"):
            why = "l'utilisateur y a joint un justificatif"
        elif type_ == "depense" and data.get("state") == "comptabilisee":
            why = "cette dépense est comptabilisée"
        elif type_ in ("exercice", "brouillard"):
            year = data["year" if type_ == "exercice" else "fiscalYear"]
            why = "l'exercice est clos" if year in self._closed(data["companyId"]) else None
        elif type_ == "comptabilite":
            for t in ("ecriture", "brouillard", "immobilisation", "exercice", "ligne_releve"):
                if any(e.get("companyId") == data["id"] for e in self._store.all(t)):
                    why = f"elle est utilisée ({model.TYPE_LABELS[t]})"
                    break
        elif type_ == "acquisition":
            lead = next((p for p in self._store.all("piste") if p.get("buildingId") == data["buildingId"]), None)
            if lead and lead["status"] in ("offre", "compromis", "acquis"):
                why = "l'achat est en cours ou fait"
        if why:
            raise StoreError(f"Suppression refusée : {why}.")
