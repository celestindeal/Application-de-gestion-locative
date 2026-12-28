"""Travaux, tâches, annuaire et suppression (en plus de la prospection).

Garanties (testées dans tests/test_suivi.py) :
- les factures sont des dépenses : montrées ici, saisies avec save_data ;
- on ne supprime que ce que Claude a créé (`model.created_here`), et jamais si
  un élément saisi dans l'application en dépend.
"""

from __future__ import annotations

from typing import Any

from . import model
from .champs import DELETABLE, title
from .store import DEVICE, Json, StoreError
from .tools import (
    NEW_STATUS,
    PROJECT_STATUS,
    SUBJECTS,
    on_hold,
    Prospection,
    _decode,
    _empty,
    _encode,
    _key,
    euros,
    uid_of,
)

WORK_FIELDS: dict[str, tuple[str, bool]] = {
    "nom": ("name", False),
    "etape": ("status", False),
    "budget": ("budgetCents", True),
    "imprevus_pct": ("contingencyPct", False),
    "debut": ("startDate", False),
    "fin": ("endDate", False),
    "description": ("description", False),
}

ITEM_FIELDS: dict[str, tuple[str, bool]] = {
    "nom": ("name", False),
    "corps_metier": ("trade", False),
    "contact_id": ("contactId", False),
    "debut": ("startDate", False),
    "fin": ("endDate", False),
    "avancement": ("progress", False),
    "budget": ("budgetCents", True),
    "quantite": ("quantity", False),
    "unite": ("unit", False),
    "prix_unitaire": ("unitPriceCents", True),
    "remarques": ("notes", False),
}

QUOTE_FIELDS: dict[str, tuple[str, bool]] = {
    "libelle": ("label", False),
    "montant": ("amountCents", True),
    "date": ("date", False),
    "validite": ("dueDate", False),
    "reference": ("reference", False),
    "contact_id": ("contactId", False),
    "poste_id": ("taskId", False),
    "statut": ("status", False),
    "remarques": ("notes", False),
}

CONTACT_FIELDS: dict[str, tuple[str, bool]] = {
    "nom": ("name", False),
    "entreprise": ("company", False),
    "role": ("role", False),
    "corps_metier": ("trades", False),
    "telephone": ("phone", False),
    "email": ("email", False),
    "adresse": ("address", False),
    "remarques": ("notes", False),
}

NOTE_FIELDS: dict[str, tuple[str, bool]] = {
    "texte": ("text", False),
    "type": ("kind", False),
    "date": ("date", False),
    "echeance": ("dueDate", False),
}

# Supprimés avec leur parent, dans cet ordre, comme dans l'app
# (ProjectStore.deleteProject) : l'immeuble avant la piste.
_ORDER = (
    "simulation",
    "tache",
    "devis_facture",
    "chantier",
    "note",
    "visite",
    "acquisition",
    "bien",
    "immeuble",
    "piste",
)
_CHILDREN: dict[str, tuple[str, ...]] = {
    "piste": _ORDER,
    "chantier": ("tache", "devis_facture", "note"),
}


class Suivi(Prospection):
    # -- Commun ------------------------------------------------------------

    def _change(
        self,
        type_: str,
        uid: str,
        fields: dict[str, tuple[str, bool]],
        values: Json,
        remplacer: bool,
        finish=lambda data, given: data,
    ) -> tuple[Json, list[str]]:
        """Complète un élément. Une valeur saisie (ni vide, ni celle par
        défaut) n'est remplacée que si `remplacer` est demandé."""
        blank = model.blank(type_)
        names = {key: (name, money) for name, (key, money) in fields.items()}
        changed: list[str] = []

        def change(old: Json) -> Json:
            diff = {k: v for k, v in values.items() if old.get(k) != v}
            show = lambda k, v: euros(v) if names[k][1] else v  # noqa: E731
            self._guard(
                [
                    f"{names[k][0]} : « {show(k, old[k])} » → « {show(k, v)} »"
                    for k, v in diff.items()
                    if not _empty(old.get(k)) and old[k] != blank.get(k)
                ],
                remplacer,
            )
            changed[:] = [names[k][0] for k in diff]
            new = finish({**old, **diff}, values)
            self._keep_users_data(type_, old, {**new, **self._undone(type_, old)})
            return new

        return self._store.update(type_, uid, change), changed

    @staticmethod
    def _undone(type_: str, old: Json) -> Json:
        """Remettre une tâche « à faire » n'efface rien de saisi."""
        return {"doneDate": old.get("doneDate")} if type_ == "note" else {}

    def _add(self, type_: str, values: Json) -> Json:
        data = {**model.blank(type_), **values, "id": self._new_id(), "createdAt": self._stamp()}
        if not self._store.create(type_, data):
            raise StoreError("Identifiant déjà pris : recommencer.")
        return data

    def _check_contact(self, contact_id: str | None) -> None:
        if contact_id and self._store.get("contact", uid_of(contact_id, "contact_id")) is None:
            raise StoreError("Contact introuvable : voir list_contacts.")

    @staticmethod
    def _dates(start: Any, end: Any) -> None:
        if start and end and end < start:
            raise StoreError("La fin est avant le début : rien n'a été enregistré.")

    def _abandoned(self) -> set[str]:
        """Immeubles des pistes abandonnées : masqués hors de leur fiche."""
        return {
            p["buildingId"]
            for p in self._store.all("piste")
            if p.get("status") == "abandonne" and p.get("buildingId")
        }

    def _shelved(self) -> set[str]:
        """Avec celles en attente : masquées aussi des listes générales."""
        held = {p["buildingId"] for p in self._store.all("piste") if on_hold(p) and p.get("buildingId")}
        return held | self._abandoned()

    # -- Tâches et notes ---------------------------------------------------

    def list_notes(self, tout: bool = False) -> Json:
        names = {t: {e["id"]: e for e in self._store.all(t)} for t in ("immeuble", *SUBJECTS.values())}
        shelved = self._shelved()
        shown, hidden = [], 0
        for n in self._store.all("note"):
            if not tout and (n.get("kind") != "aFaire" or n.get("doneDate")):
                continue
            if n.get("buildingId") in shelved:
                hidden += 1
                continue
            shown.append(n)
        shown.sort(key=lambda n: str(n.get("date") or ""), reverse=True)
        shown.sort(key=lambda n: str(n.get("dueDate") or "9999"))

        def about(n: Json) -> str:
            building = names["immeuble"].get(n.get("buildingId") or "", {}).get("name")
            subject = n.get("subjectType")
            if not subject:
                return building or ("général" if not n.get("buildingId") else "élément supprimé")
            type_ = SUBJECTS.get(subject, subject)
            item = names.get(type_, {}).get(n.get("subjectId") or "")
            label = title(type_, item) if item else "élément supprimé"
            return f"{subject} : {label}" + (f" ({building})" if building else "")

        out: Json = {"notes": [{**self._show_note(n), "concerne": about(n)} for n in shown]}
        if hidden:
            out["non_affichees"] = hidden
            out["a_savoir"] = "Elles concernent une piste en attente ou abandonnée : voir get_lead."
        return out

    def update_note(
        self, note_id: str, champs: Json, faite: bool | None = None, remplacer: bool = False
    ) -> Json:
        uid = uid_of(note_id, "note_id")
        note = self._store.get("note", uid)
        if note is None:
            raise StoreError("Note introuvable : voir list_notes ou get_lead.")
        values = _encode(NOTE_FIELDS, champs)
        if values.get("text") == "":
            raise StoreError("Une note ne peut pas être vide.")
        if not values and faite is None:
            raise StoreError("Rien à modifier.")
        today = self._now().date().isoformat()

        def finish(data: Json, given: Json) -> Json:
            task = data.get("kind") == "aFaire"
            if faite is not None and not task:
                raise StoreError("Seule une chose à faire (type aFaire) peut être faite ou non.")
            if given.get("dueDate") and not task:
                raise StoreError("Une échéance ne va qu'avec le type aFaire.")
            if faite is not None:
                data["doneDate"] = (data.get("doneDate") or today) if faite else None
            return data

        note, _ = self._change("note", uid, NOTE_FIELDS, values, remplacer, finish)
        return self._show_note(note)

    # -- Travaux -----------------------------------------------------------

    def _work(self, chantier_id: str) -> Json:
        work = self._store.get("chantier", uid_of(chantier_id, "chantier_id"))
        if work is None:
            raise StoreError("Chantier introuvable : voir list_works.")
        return work

    def _writable_work(self, chantier_id: str) -> Json:
        work = self._work(chantier_id)
        if work.get("buildingId") in self._abandoned():
            raise StoreError("Ce chantier est celui d'une piste abandonnée : il ne se modifie pas ici.")
        return work

    @staticmethod
    def _estimate(work: Json, items: list[Json]) -> int:
        total = sum(t.get("budgetCents") or 0 for t in items)
        return total + int(total * (work.get("contingencyPct") or 0) / 100 + 0.5)

    def _show_work(self, work: Json, items: list[Json], building: Json | None, lot: Json | None) -> Json:
        return {
            "chantier_id": work["id"],
            "immeuble": (building or {}).get("name"),
            "lot": (lot or {}).get("name"),
            **_decode(WORK_FIELDS, work),
            "chiffrage_imprevus_compris": euros(self._estimate(work, items)),
            "nombre_postes": len(items),
        }

    def list_works(self) -> Json:
        buildings = {b["id"]: b for b in self._store.all("immeuble")}
        lots = {b["id"]: b for b in self._store.all("bien")}
        shelved, items = self._shelved(), self._store.all("tache")
        works = [w for w in self._store.all("chantier") if w.get("buildingId") not in shelved]
        works.sort(key=lambda w: str(w.get("createdAt") or ""), reverse=True)
        return {
            "chantiers": [
                self._show_work(
                    w,
                    [t for t in items if t.get("projectId") == w["id"]],
                    buildings.get(w.get("buildingId") or ""),
                    lots.get(w.get("propertyId") or ""),
                )
                for w in works
            ],
            "immeubles": [
                {"immeuble_id": b["id"], "nom": b.get("name"), "ville": b.get("city")}
                for b in buildings.values()
                if b.get("status") not in PROJECT_STATUS
            ],
        }

    def get_work(self, chantier_id: str) -> Json:
        work = self._work(chantier_id)
        items = [t for t in self._store.all("tache") if t.get("projectId") == work["id"]]
        quotes = [
            q
            for q in self._store.all("devis_facture")
            if q.get("projectId") == work["id"] and q.get("kind") == "devis"
        ]
        lot = self._store.get("bien", work["propertyId"]) if work.get("propertyId") else None
        return {
            **self._show_work(work, items, self._store.get("immeuble", work["buildingId"]), lot),
            "postes": [{"poste_id": t["id"], **_decode(ITEM_FIELDS, t)} for t in items],
            "devis": [{"devis_id": q["id"], **_decode(QUOTE_FIELDS, q)} for q in quotes],
            "factures": self._invoices(work["id"]),
            "notes": [
                self._show_note(n)
                for n in self._store.all("note")
                if n.get("subjectType") == "chantier" and n.get("subjectId") == work["id"]
            ],
        }

    def _invoices(self, work_id: str) -> list[Json]:
        """Dépenses rattachées au chantier, et factures de l'ancien format."""
        spent = [
            {
                "genre": "depense",
                "element_id": e["id"],
                "libelle": " — ".join(x for x in (e.get("supplier"), e.get("label")) if x),
                "montant": euros(e.get("totalCents")),
                "date": e.get("invoiceDate"),
                "payee_le": e.get("paymentDate"),
            }
            for e in self._store.all("depense")
            if e.get("workProjectId") == work_id and e.get("state") != "annulee"
        ]
        taken = {e.get("legacyId") for e in self._store.all("depense") if e.get("legacyId")}
        return spent + [
            {
                "genre": "devis",
                "element_id": q["id"],
                "libelle": q.get("label"),
                "montant": euros(q.get("amountCents")),
                "date": q.get("date"),
                "payee_le": q.get("date") if q.get("status") == "paye" else None,
            }
            for q in self._store.all("devis_facture")
            if q.get("projectId") == work_id and q.get("kind") == "facture" and q["id"] not in taken
        ]

    def save_work(
        self,
        champs: Json,
        chantier_id: str | None = None,
        immeuble_id: str | None = None,
        piste_id: str | None = None,
        remplacer: bool = False,
    ) -> Json:
        values = _encode(WORK_FIELDS, champs)
        if values.get("name") == "":
            raise StoreError("Le chantier doit avoir un nom.")
        self._dates(values.get("startDate"), values.get("endDate"))
        if chantier_id:
            if immeuble_id or piste_id:
                raise StoreError("Un chantier existant ne change pas d'immeuble ici.")
            if not values:
                raise StoreError("Rien à modifier.")

            def finish(data: Json, _: Json) -> Json:
                self._dates(data.get("startDate"), data.get("endDate"))
                return data

            uid = self._writable_work(chantier_id)["id"]
            _, changed = self._change("chantier", uid, WORK_FIELDS, values, remplacer, finish)
            return {"chantier_id": uid, "champs_modifies": changed}
        if bool(immeuble_id) == bool(piste_id):
            raise StoreError("Nouveau chantier : donner immeuble_id (patrimoine) ou piste_id (projet), l'un des deux.")
        if _empty(values.get("name")):
            raise StoreError("Le chantier doit avoir un nom.")
        building = (
            self._writable_lead(piste_id)["buildingId"] if piste_id else self._building(immeuble_id)["id"]
        )
        for w in self._store.all("chantier"):
            if w.get("buildingId") == building and _key(w.get("name")) == _key(values["name"]):
                raise StoreError(f"Ce chantier existe déjà ici (chantier_id {w['id']}) : le compléter.")
        work = self._add("chantier", {**values, "buildingId": building})
        return {"cree": True, "chantier_id": work["id"]}

    @staticmethod
    def _measure(data: Json, given: Json) -> Json:
        """Budget = quantité × prix unitaire, comme `WorkTask.measuredCents`."""
        quantity, price = data.get("quantity"), data.get("unitPriceCents")
        if quantity is not None and price is not None:
            budget = int(quantity * price + 0.5)
            if given.get("budgetCents") not in (None, budget):
                raise StoreError(
                    f"« {data['name']} » : le budget donné ne correspond pas à quantité × prix "
                    f"unitaire ({euros(budget)} €). Donner l'un ou l'autre."
                )
            data["budgetCents"] = budget
        return data

    def _keep_budget(self, old: Json, new: Json, remplacer: bool) -> None:
        """Un budget saisi à la main n'est pas recalculé sans le dire."""
        before, after = old.get("budgetCents"), new.get("budgetCents")
        by_hand = old.get("quantity") is None or old.get("unitPriceCents") is None
        if by_hand and before and before != after:
            self._guard([f"budget : « {euros(before)} » → « {euros(after)} »"], remplacer)

    def save_work_items(self, chantier_id: str, postes: list[Json], remplacer: bool = False) -> Json:
        work = self._writable_work(chantier_id)
        known = {t["id"]: t for t in self._store.all("tache") if t.get("projectId") == work["id"]}
        names = {_key(t.get("name")): t["id"] for t in known.values()}
        todo: list[tuple[str | None, Json]] = []
        # Tout est contrôlé avant d'écrire quoi que ce soit.
        for p in postes:
            values = _encode(ITEM_FIELDS, {k: v for k, v in p.items() if k != "poste_id"})
            uid = uid_of(p["poste_id"], "poste_id") if p.get("poste_id") else None
            if uid and uid not in known:
                raise StoreError("Poste introuvable dans ce chantier : voir get_work.")
            if values.get("name") == "" or (not uid and not values.get("name")):
                raise StoreError("Chaque poste doit avoir un nom : rien n'a été enregistré.")
            if not uid and (same := names.get(_key(values["name"]))) is not None:
                raise StoreError(
                    f"Le poste « {values['name']} » existe déjà (poste_id {same or 'donné deux fois'}) : "
                    "le compléter avec son poste_id. Rien n'a été enregistré."
                )
            if not uid:
                names[_key(values["name"])] = ""
            self._check_contact(values.get("contactId"))
            merged = self._measure({**(known.get(uid) or model.blank("tache")), **values}, values)
            if uid:
                self._keep_budget(known[uid], merged, remplacer)
            self._dates(merged.get("startDate"), merged.get("endDate"))
            todo.append((uid, values))
        done = []
        for uid, values in todo:
            if uid:
                item, _ = self._change("tache", uid, ITEM_FIELDS, values, remplacer, self._measure)
            else:
                fresh = self._measure({**model.blank("tache"), **values}, values)
                item = self._add("tache", {**fresh, "projectId": work["id"]})
            done.append({"poste_id": item["id"], "nom": item["name"], "budget": euros(item.get("budgetCents"))})
        return {"postes": done}

    def save_quote(
        self, chantier_id: str, champs: Json, devis_id: str | None = None, remplacer: bool = False
    ) -> Json:
        work = self._writable_work(chantier_id)
        values = _encode(QUOTE_FIELDS, champs)
        self._check_contact(values.get("contactId"))
        if values.get("taskId"):
            item = self._store.get("tache", uid_of(values["taskId"], "poste_id"))
            if item is None or item.get("projectId") != work["id"]:
                raise StoreError("Poste introuvable dans ce chantier : voir get_work.")
        if values.get("label") == "":
            raise StoreError("Le devis doit avoir un libellé.")
        if devis_id:
            uid = uid_of(devis_id, "devis_id")
            quote = self._store.get("devis_facture", uid)
            if quote is None or quote.get("projectId") != work["id"] or quote.get("kind") != "devis":
                raise StoreError("Devis introuvable dans ce chantier : voir get_work.")
            if not values:
                raise StoreError("Rien à modifier.")
            _, changed = self._change("devis_facture", uid, QUOTE_FIELDS, values, remplacer)
            return {"devis_id": uid, "champs_modifies": changed}
        if not values.get("label") or not values.get("amountCents"):
            raise StoreError("Nouveau devis : donner au moins le libellé et le montant TTC.")
        values.setdefault("date", self._now().date().isoformat())
        quote = self._add("devis_facture", {**values, "projectId": work["id"], "kind": "devis"})
        return {"cree": True, "devis_id": quote["id"]}

    # -- Annuaire ----------------------------------------------------------

    def list_contacts(self, recherche: str = "", role: str | None = None) -> Json:
        words = _key(recherche).split()
        found = []
        for c in self._store.all("contact"):
            text = _key(" ".join(str(c.get(k) or "") for k in ("name", "company", "trades", "phone", "email")))
            if all(w in text for w in words) and role in (None, c.get("role")):
                found.append(c)
        found.sort(key=lambda c: _key(c.get("name") or c.get("company")))
        return {"contacts": [{"contact_id": c["id"], **_decode(CONTACT_FIELDS, c)} for c in found]}

    def save_contact(
        self,
        champs: Json,
        contact_id: str | None = None,
        autoriser_doublon: bool = False,
        remplacer: bool = False,
    ) -> Json:
        values = _encode(CONTACT_FIELDS, champs)
        if contact_id:
            uid = uid_of(contact_id, "contact_id")
            self._check_contact(uid)
            if not values:
                raise StoreError("Rien à modifier.")

            def finish(data: Json, _: Json) -> Json:
                if _empty(data.get("name")) and _empty(data.get("company")):
                    raise StoreError("Un contact doit garder un nom ou une entreprise.")
                return data

            _, changed = self._change("contact", uid, CONTACT_FIELDS, values, remplacer, finish)
            return {"contact_id": uid, "champs_modifies": changed}
        if not values.get("name") and not values.get("company"):
            raise StoreError("Donner au moins un nom ou une entreprise.")
        if not autoriser_doublon:
            digits = lambda p: "".join(ch for ch in str(p or "") if ch.isdigit())[-9:]  # noqa: E731
            for c in self._store.all("contact"):
                same_name = all(_key(c.get(k)) == _key(values.get(k)) for k in ("name", "company"))
                same_phone = digits(values.get("phone")) and digits(values.get("phone")) == digits(c.get("phone"))
                same_mail = _key(values.get("email")) and _key(values.get("email")) == _key(c.get("email"))
                if same_name or same_phone or same_mail:
                    raise StoreError(
                        f"Ce contact ressemble à « {c.get('name') or c.get('company')} » "
                        f"(contact_id {c['id']}) : le compléter, ou recommencer avec "
                        "autoriser_doublon=true si l'utilisateur confirme que c'est quelqu'un d'autre."
                    )
        return {"cree": True, "contact_id": self._add("contact", values)["id"]}

    # -- Suppression -------------------------------------------------------

    def delete_item(self, genre: str, element_id: str, confirme: bool = False) -> Json:
        type_, uid = DELETABLE[genre], uid_of(element_id, "element_id")
        root = self._store.record(type_, uid)
        if root is None or root.get("supprime"):
            raise StoreError("Élément introuvable, ou déjà supprimé.")
        data = root["data"]
        if not self._ours(type_, uid, data):
            raise StoreError(
                "Suppression refusée : cet élément n'a pas été créé par Claude. "
                "L'utilisateur peut le supprimer lui-même dans l'application."
            )
        self._refuse_deletion(type_, data)
        chosen: dict[tuple[str, str], Json] = {(type_, uid): root}
        derived: set[str] = set()
        if type_ == "piste":
            if data.get("status") not in (*NEW_STATUS, "abandonne"):
                raise StoreError(
                    f"La piste est à l'étape « {model.STATUS.get(data.get('status'))} » : "
                    "elle se supprime dans l'application."
                )
            building = model.building_id(uid)
            if data.get("buildingId") not in (None, "", building):
                raise StoreError("Cette piste est liée à un autre immeuble : la supprimer dans l'application.")
            derived = {building, *(model.lot_id(uid, k) for k in range(1, model.MAX_LOTS + 1))}
            record = self._store.record("immeuble", building)
            if record and not record.get("supprime"):
                if record["data"].get("status") != "prospection":
                    raise StoreError("Ce bien n'est plus en prospection : le supprimer dans l'application.")
                chosen[("immeuble", building)] = record
        # Même identifiant que sa société, que son lot : on ne peut pas savoir
        # ce qui les cite. Voir _refuse_deletion.
        if type_ not in ("comptabilite", "liste_controle"):
            self._collect(type_, chosen, derived)

        edited = [k for k, r in chosen.items() if r.get("appareil") != DEVICE]
        if edited and not confirme:
            raise StoreError(
                f"Rien n'a été supprimé : {len(edited)} élément(s) sur {len(chosen)} ont été modifiés "
                "dans l'application depuis leur création. Le dire à l'utilisateur ; s'il confirme la "
                "suppression, recommencer avec confirme=true."
            )
        rank = {t: i for i, t in enumerate(_ORDER)}
        for t, u in sorted(chosen, key=lambda k: rank.get(k[0], 0)):
            self._store.delete(t, u)
            self._register.remove(t, u)
        return {"supprime": True, "elements_supprimes": len(chosen)}

    def _refuse_deletion(self, type_: str, data: Json) -> None:
        """Cas propres à un genre (donnees.py)."""

    def _collect(self, type_: str, chosen: dict[tuple[str, str], Json], derived: set[str]) -> None:
        """Ajoute à `chosen` tout ce qui dépend de l'élément à supprimer.
        Refuse si l'utilisateur y a rattaché quelque chose."""
        children = _CHILDREN.get(type_, ())
        queue = list(chosen)
        while queue:
            _, uid = queue.pop()
            for t, u in self._store.references(uid):
                if (t, u) in chosen:
                    continue
                if t not in children:
                    raise StoreError(
                        "Suppression refusée : cet élément est utilisé ailleurs dans l'application "
                        f"({model.TYPE_LABELS.get(t, t)}). L'utilisateur peut le supprimer lui-même."
                    )
                record = self._store.record(t, u)
                if record is None or record.get("supprime"):
                    continue
                # La grille de visite a le même identifiant que l'immeuble : on
                # ne sait pas qui l'a commencée, seulement qui l'a écrite.
                ours = record.get("appareil") == DEVICE if t == "visite" else (
                    self._ours(t, u, record["data"]) or u in derived
                )
                if not ours or (t == "devis_facture" and record["data"].get("kind") != "devis"):
                    raise StoreError(
                        "Suppression refusée : l'utilisateur y a ajouté des informations dans "
                        f"l'application ({model.TYPE_LABELS.get(t, t)}). Il peut la faire lui-même."
                    )
                chosen[(t, u)] = record
                queue.append((t, u))
        if any(r["data"].get("files") for (t, _), r in chosen.items() if t == "note"):
            raise StoreError(
                "Suppression refusée : une photo ou un document est joint à une note. "
                "L'utilisateur peut la supprimer lui-même dans l'application."
            )
