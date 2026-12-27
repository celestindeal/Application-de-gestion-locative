"""Serveur MCP « Gestion locative » (transport Streamable HTTP).

Accès, comme le connecteur mail : https://<hôte>/mcp/<JETON>, ou /mcp avec
l'en-tête « Authorization: Bearer <JETON> ». Le jeton désigne la base (test ou
prod) ; chacune a son propre serveur MCP, qui ne connaît que sa clé. Toute
autre adresse renvoie 404, sauf /sante (surveillance du module).

Journal : nom de l'outil, base et durée — jamais le contenu, la clé ni le jeton.
"""

from __future__ import annotations

import datetime as dt
import hmac
import logging
import sys
import time
from collections import deque
from contextlib import AsyncExitStack
from functools import partial
from typing import Annotated, Any, Literal

import anyio
from mcp.server.fastmcp import FastMCP
from mcp.server.fastmcp.exceptions import ToolError
from mcp.server.transport_security import TransportSecuritySettings
from mcp.types import ToolAnnotations
from pydantic import BaseModel, ConfigDict, Field

from . import model
from .config import Base, Config, ConfigError, load_config
from .store import Store, StoreError
from .tools import EDITABLE_STATUS, Prospection

log = logging.getLogger("gestion_mcp")

APP_URL = "https://celestindeal.github.io/Application-de-gestion-locative/"

INSTRUCTIONS = """\
Application de gestion locative de l'utilisateur, partie prospection : les
biens qu'il envisage d'acheter (« pistes »), le carnet de notes, la grille de
visite et les scénarios de rentabilité de chacun.
Démarche : list_leads d'abord, pour compléter une piste existante au lieu d'en
créer une autre ; get_lead avant de compléter ; sinon create_lead. Puis
add_notes, fill_visit_sheet et save_scenario selon ce qui est connu.
N'écrire que ce qui est établi : ne pas inventer un montant, une surface ou un
DPE ; laisser vide, et noter l'incertitude ou la source dans une note.
Ranger une recherche en plusieurs notes courtes, une par sujet (marché, loyers,
urbanisme, points à vérifier…), en texte brut : l'application n'affiche pas le
Markdown. Une chose à faire est une note de type aFaire.
Un refus « déjà saisi » protège le travail de l'utilisateur : lui demander, ne
jamais passer remplacer=true de soi-même.
Montants en euros, dates AAAA-MM-JJ. Rien ne peut être supprimé ici, et ni les
locataires ni la comptabilité ne sont accessibles. Ce que l'utilisateur doit
voir apparaît dans l'application en une trentaine de secondes."""

READ = ToolAnnotations(readOnlyHint=True, destructiveHint=False, idempotentHint=True, openWorldHint=False)
ADD = ToolAnnotations(readOnlyHint=False, destructiveHint=False, idempotentHint=False, openWorldHint=False)
EDIT = ToolAnnotations(readOnlyHint=False, destructiveHint=True, idempotentHint=True, openWorldHint=False)

Euros = Annotated[float, Field(ge=0, le=100_000_000)]
Percent = Annotated[float, Field(ge=0, le=100)]
Text = Annotated[str, Field(max_length=500)]
LongText = Annotated[str, Field(max_length=20_000)]


class _Input(BaseModel):
    # Une clé inconnue est une erreur, pas une information perdue en silence.
    model_config = ConfigDict(extra="forbid")


class Champs(_Input):
    titre: Text | None = Field(None, description="Nom court, ex. « Immeuble 4 lots rue Victor Hugo ».")
    lien_annonce: Annotated[str, Field(max_length=2000)] | None = Field(None, description="Adresse web de l'annonce.")
    adresse: Text | None = Field(None, description="Numéro et rue seulement.")
    code_postal: Annotated[str, Field(pattern=r"^\d{5}$")] | None = None
    ville: Text | None = None
    prix_affiche: Euros | None = Field(None, description="Prix de l'annonce en euros, frais d'agence inclus.")
    surface: Annotated[float, Field(gt=0, le=100_000)] | None = Field(None, description="Surface totale en m².")
    nombre_lots: Annotated[int, Field(ge=1, le=200)] | None = Field(None, description="Nombre de logements ou locaux.")
    loyer_mensuel_actuel: Euros | None = Field(
        None, description="Loyers déjà encaissés par mois, hors charges, tous lots confondus. Pas une estimation."
    )
    dpe: Annotated[str, Field(pattern=r"^[A-Ga-g]$")] | None = Field(None, description="Classe énergie, A à G.")
    contact_nom: Text | None = Field(None, description="Agent, agence ou vendeur.")
    contact_telephone: Text | None = None
    remarques: LongText | None = Field(
        None, description="Résumé en quelques lignes. Le détail va dans le carnet (add_notes)."
    )


class NouvelleNote(_Input):
    texte: Annotated[str, Field(min_length=1, max_length=20_000)] = Field(
        description="Texte brut ; la première ligne sert de titre dans les listes."
    )
    type: Literal[tuple(model.NOTE_KINDS)] = Field("note", description="note, appel, idee ou aFaire (chose à faire).")
    date: dt.date | None = Field(None, description="Jour de la note ; aujourd'hui par défaut.")
    echeance: dt.date | None = Field(None, description="Pour aFaire seulement.")


class PointVisite(_Input):
    cle: Literal[tuple(model.VISIT_POINTS)]
    etat: Literal[tuple(model.CHECK_STATES)] | None = Field(
        None, description="Seulement si le point a été constaté ; sinon une remarque suffit."
    )
    remarque: Annotated[str, Field(max_length=2000)] | None = None


class DocumentDemande(_Input):
    cle: Literal[tuple(model.DOCUMENTS)]
    etat: Literal[tuple(model.DOCUMENT_STATES)]


class Hypotheses(_Input):
    prix: Euros | None = Field(None, description="Prix d'achat étudié. Par défaut : le prix affiché de la piste.")
    frais_notaire: Euros | None = Field(None, description="Si non donné : estimés par l'application.")
    frais_agence: Euros | None = Field(None, description="Seulement s'ils s'ajoutent au prix.")
    travaux: Euros | None = None
    mobilier: Euros | None = None
    frais_bancaires: Euros | None = Field(None, description="Dossier, garantie, courtier.")
    apport: Euros | None = None
    taux_pret_pct: Percent | None = None
    duree_pret_ans: Annotated[int, Field(ge=1, le=40)] | None = None
    assurance_pret_pct: Percent | None = None
    loyer_mensuel: Euros | None = Field(None, description="Total mensuel hors charges, tous lots.")
    vacance_pct: Percent | None = None
    taxe_fonciere: Euros | None = Field(None, description="Par an.")
    assurance_annuelle: Euros | None = Field(None, description="Assurance du propriétaire, par an.")
    charges_copro: Euros | None = Field(None, description="Non récupérables, par an.")
    gestion_pct: Percent | None = None
    entretien_annuel: Euros | None = None
    autres_charges: Euros | None = Field(None, description="Par an.")
    regime: Literal[tuple(model.REGIMES)] | None = Field(
        None, description=" ; ".join(f"{k} = {v}" for k, v in model.REGIMES.items())
    )
    tranche_impot_pct: Percent | None = None
    hausse_loyers_pct: Percent | None = None
    hausse_charges_pct: Percent | None = None
    valorisation_pct: Annotated[float, Field(ge=-20, le=20)] | None = None
    duree_detention_ans: Annotated[int, Field(ge=1, le=50)] | None = None
    part_terrain_pct: Percent | None = None


class LoyerLogement(_Input):
    logement: Annotated[str, Field(min_length=1, max_length=200)]
    surface: Annotated[float, Field(gt=0)] | None = None
    loyer_mensuel: Euros


PisteId = Annotated[str, Field(description="Identifiant donné par list_leads ou create_lead.")]
Remplacer = Annotated[
    bool,
    Field(description="true seulement si l'utilisateur a accepté de remplacer ce qui est déjà saisi."),
]
Etape = Literal[EDITABLE_STATUS]

# Une écriture à la fois : deux outils appelés en parallèle sur la même piste
# ne s'effacent pas l'un l'autre.
_turn = anyio.CapacityLimiter(1)


async def _run(base: Base, fn, **kwargs) -> Any:
    name = fn.__name__
    start = time.monotonic()
    try:
        result = await anyio.to_thread.run_sync(partial(fn, **kwargs), limiter=_turn)
    except StoreError as exc:
        log.info("%s : %s refusé (%.1f s)", base.name, name, time.monotonic() - start)
        raise ToolError(str(exc)) from None
    except Exception as exc:  # erreur imprévue : son type, jamais le contenu
        log.warning("%s : %s en erreur (%s)", base.name, name, type(exc).__name__)
        raise ToolError(f"Erreur interne du connecteur ({type(exc).__name__}).") from None
    log.info("%s : %s (%.1f s)", base.name, name, time.monotonic() - start)
    return result


def _dump(value: BaseModel | None) -> dict[str, Any]:
    return value.model_dump(exclude_none=True) if value else {}


def _visit_help() -> str:
    points = " ; ".join(f"{k} = {p['libelle']} ({p['aide']})" for k, p in model.VISIT_POINTS.items())
    docs = " ; ".join(f"{k} = {label}" for k, label in model.DOCUMENTS.items())
    return f"Points : {points}. Documents : {docs}."


def build_mcp(base: Base, store: Store | None = None) -> FastMCP:
    app_url = APP_URL + ("test/" if base.is_test else "")
    tools = Prospection(store or Store(base), app_url)
    notice = (
        "\nATTENTION : base de TEST, séparée des vraies données de l'utilisateur."
        if base.is_test
        else ""
    )
    mcp = FastMCP(
        "Gestion locative (TEST)" if base.is_test else "Gestion locative",
        instructions=INSTRUCTIONS + notice,
        stateless_http=True,
        json_response=True,
        log_level="WARNING",
        # L'accès est protégé par le jeton ; le nom d'hôte vu derrière
        # Tailscale Funnel peut varier (même choix que le connecteur mail).
        transport_security=TransportSecuritySettings(enable_dns_rebinding_protection=False),
    )

    @mcp.tool(
        title="Lister les pistes",
        annotations=READ,
        description=(
            "Liste les biens suivis en prospection : identifiant, titre, étape, adresse, prix, "
            "surface, lien. À appeler avant de créer une piste."
        ),
    )
    async def list_leads(
        inclure_terminees: Annotated[bool, Field(description="Aussi les pistes acquises ou abandonnées.")] = False,
    ) -> dict[str, Any]:
        return await _run(base, tools.list_leads, inclure_terminees=inclure_terminees)

    @mcp.tool(
        title="Lire une piste",
        annotations=READ,
        description=(
            "Tout ce qui est saisi sur une piste : fiche, visites, lots, carnet de notes, grille de "
            "visite et hypothèses des scénarios (les résultats de rentabilité sont calculés par "
            "l'application et ne sont pas disponibles ici)."
        ),
    )
    async def get_lead(piste_id: PisteId) -> dict[str, Any]:
        return await _run(base, tools.get_lead, piste_id=piste_id)

    @mcp.tool(
        title="Créer une piste",
        annotations=ADD,
        description=(
            "Crée une piste avec son projet et ses lots. Refuse si une piste semblable existe (même "
            "annonce, même adresse ou même titre). Seul le titre est obligatoire : laisser vide ce "
            "qui n'est pas connu."
        ),
    )
    async def create_lead(
        champs: Champs,
        etape: Annotated[Etape, Field(description="repere, visite (déjà visité) ou analyse.")] = "repere",
        autoriser_doublon: Annotated[
            bool, Field(description="true seulement si l'utilisateur confirme que c'est un autre bien.")
        ] = False,
    ) -> dict[str, Any]:
        return await _run(
            base, tools.create_lead, champs=_dump(champs), etape=etape, autoriser_doublon=autoriser_doublon
        )

    @mcp.tool(
        title="Compléter une piste",
        annotations=EDIT,
        description=(
            "Complète la fiche d'une piste ; ne donner que les champs à écrire. Un champ déjà "
            "rempli autrement est refusé sans remplacer=true. Offre, compromis, achat et abandon se "
            "font dans l'application."
        ),
    )
    async def update_lead(
        piste_id: PisteId,
        champs: Champs = Champs(),
        etape: Etape | None = None,
        remplacer: Remplacer = False,
    ) -> dict[str, Any]:
        return await _run(
            base, tools.update_lead, piste_id=piste_id, champs=_dump(champs), etape=etape, remplacer=remplacer
        )

    @mcp.tool(
        title="Ajouter des notes",
        annotations=ADD,
        description=(
            "Ajoute des notes au carnet d'une piste, ou au carnet général sans piste_id. Une note "
            "identique déjà présente n'est pas ajoutée deux fois."
        ),
    )
    async def add_notes(
        notes: Annotated[list[NouvelleNote], Field(min_length=1, max_length=30)],
        piste_id: Annotated[str | None, Field(description="Piste concernée ; sans : note générale.")] = None,
    ) -> dict[str, Any]:
        return await _run(base, tools.add_notes, notes=[_dump(n) for n in notes], piste_id=piste_id)

    @mcp.tool(
        title="Remplir la grille de visite",
        annotations=EDIT,
        description=(
            "Complète la grille de visite d'une piste (état constaté ou point à vérifier) et le suivi "
            "des documents à demander au vendeur. Le reste de la grille ne change pas. " + _visit_help()
        ),
    )
    async def fill_visit_sheet(
        piste_id: PisteId,
        points: list[PointVisite] | None = None,
        documents: list[DocumentDemande] | None = None,
        remplacer: Remplacer = False,
    ) -> dict[str, Any]:
        return await _run(
            base,
            tools.fill_visit_sheet,
            piste_id=piste_id,
            points=[_dump(p) for p in points or []],
            documents=[_dump(d) for d in documents or []],
            remplacer=remplacer,
        )

    @mcp.tool(
        title="Enregistrer un scénario",
        annotations=EDIT,
        description=(
            "Crée un scénario de rentabilité sur une piste, d'après des hypothèses ; l'application "
            "calcule le résultat. La réponse liste les hypothèses non données, à signaler à "
            "l'utilisateur. Avec scenario_id et remplacer=true : modifie un scénario existant."
        ),
    )
    async def save_scenario(
        piste_id: PisteId,
        nom: Annotated[str, Field(min_length=1, max_length=200, description="Ex. « Prix négocié, colocation ».")],
        hypotheses: Hypotheses,
        detail_loyers: Annotated[
            list[LoyerLogement] | None,
            Field(max_length=200, description="Loyer visé par logement ; leur total est le loyer mensuel."),
        ] = None,
        remarques: LongText | None = None,
        scenario_id: Annotated[str | None, Field(description="Seulement pour modifier un scénario existant.")] = None,
        remplacer: Remplacer = False,
    ) -> dict[str, Any]:
        return await _run(
            base,
            tools.save_scenario,
            piste_id=piste_id,
            nom=nom,
            hypotheses=_dump(hypotheses),
            detail_loyers=[_dump(r) for r in detail_loyers or []],
            remarques=remarques,
            scenario_id=scenario_id,
            remplacer=remplacer,
        )

    return mcp


# --------------------------------------------------------------------------
# Contrôle d'accès, choix de la base et limitation de débit
# --------------------------------------------------------------------------


class Gatekeeper:
    """Devant les serveurs MCP : le jeton choisit la base."""

    def __init__(self, entries, rate_limit_per_minute: int, clock=time.monotonic):
        # entries : (jeton, application ASGI, gestionnaire de sessions)
        self._entries = [(token.encode(), app, sessions) for token, app, sessions in entries]
        self._limit = rate_limit_per_minute
        self._hits: deque[float] = deque()
        self._clock = clock

    @staticmethod
    async def _respond(send, status: int, body: bytes, headers: list | None = None) -> None:
        await send(
            {
                "type": "http.response.start",
                "status": status,
                "headers": [(b"content-type", b"text/plain; charset=utf-8"), *(headers or [])],
            }
        )
        await send({"type": "http.response.body", "body": body})

    def _app_for(self, scope):
        path = scope.get("path", "").rstrip("/").encode("utf-8", errors="replace")
        given = b""
        if path.startswith(b"/mcp/"):
            given = path[len(b"/mcp/") :]
        elif path == b"/mcp":
            header = dict(scope.get("headers", [])).get(b"authorization", b"").strip()
            if header.startswith(b"Bearer "):
                given = header[len(b"Bearer ") :]
        found = None
        for token, app, _ in self._entries:
            if hmac.compare_digest(given, token):
                found = app
        return found

    def _allow_rate(self) -> bool:
        now = self._clock()
        while self._hits and now - self._hits[0] > 60:
            self._hits.popleft()
        if len(self._hits) >= self._limit:
            return False
        self._hits.append(now)
        return True

    async def _lifespan(self, receive, send) -> None:
        await receive()  # lifespan.startup
        async with AsyncExitStack() as stack:
            for _, _, sessions in self._entries:
                await stack.enter_async_context(sessions.run())
            await send({"type": "lifespan.startup.complete"})
            await receive()  # lifespan.shutdown
        await send({"type": "lifespan.shutdown.complete"})

    async def __call__(self, scope, receive, send):
        if scope["type"] == "lifespan":
            return await self._lifespan(receive, send)
        if scope["type"] != "http":
            return None
        if scope.get("path") == "/sante":
            return await self._respond(send, 200, b"ok")
        app = self._app_for(scope)
        if app is None:
            log.info("requête refusée (404)")
            return await self._respond(send, 404, b"Not Found")
        if not self._allow_rate():
            log.warning("trop de requêtes : limite de %d/min atteinte (429)", self._limit)
            return await self._respond(send, 429, b"Too Many Requests", [(b"retry-after", b"30")])
        return await app(dict(scope, path="/mcp", raw_path=b"/mcp"), receive, send)


def build_app(cfg: Config, stores: dict[str, Store] | None = None) -> Gatekeeper:
    entries = []
    for base in cfg.bases:
        mcp = build_mcp(base, (stores or {}).get(base.name))
        app = mcp.streamable_http_app()  # crée le gestionnaire de sessions
        entries.append((base.token, app, mcp.session_manager))
    return Gatekeeper(entries, cfg.rate_limit_per_minute)


def _quiet_libraries() -> None:
    # Les journaux des bibliothèques pourraient contenir des adresses (donc le
    # jeton) ou des contenus : seulement les avertissements.
    for name in ("mcp", "uvicorn", "uvicorn.error", "httpx", "httpcore", "sse_starlette"):
        logging.getLogger(name).setLevel(logging.WARNING)
    logging.getLogger("uvicorn.access").disabled = True


def _setup_logging() -> None:
    try:
        sys.stdout.reconfigure(encoding="utf-8")
    except (AttributeError, ValueError):
        pass
    logging.basicConfig(
        stream=sys.stdout,
        level=logging.INFO,
        format="%(asctime)s %(levelname)s %(message)s",
        datefmt="%Y-%m-%d %H:%M:%S",
    )
    _quiet_libraries()


def main() -> None:
    _setup_logging()
    try:
        cfg = load_config()
    except ConfigError as exc:
        log.error("%s", exc)
        sys.exit(2)
    import uvicorn

    log.info("Bases ouvertes : %s", ", ".join(b.name for b in cfg.bases))
    uvicorn.run(
        build_app(cfg),
        host=cfg.listen_host,
        port=cfg.listen_port,
        access_log=False,  # le journal d'accès contiendrait l'adresse secrète
        log_config=None,
        proxy_headers=False,
        server_header=False,
        timeout_keep_alive=30,
        lifespan="on",
    )
