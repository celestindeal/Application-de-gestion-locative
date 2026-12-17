# Refonte : de l'app de quittances à l'outil de gestion d'une SCI

Document de conception (décembre 2026). Il fixe la cible — modèle de données,
architecture du code, navigation et ergonomie — et l'ordre de construction.
Chaque phase est livrée sur `test`, validée, puis passée en prod.

## 1. Le constat

L'app actuelle est bâtie autour d'un seul geste : « Paiement reçu → quittance ».
Ce qui bloque pour la suite :

| Aujourd'hui | Problème |
| --- | --- |
| `Property` = un logement isolé | Pas d'immeuble, pas de lots, pas de propriétaire (SCI) |
| `LandlordSettings` unique | Un seul bailleur : impossible d'avoir plusieurs SCI |
| 5 onglets fixes (Accueil, Biens, Locataires, Quittances, Paramètres) | Aucune place pour prospection, travaux, compta, juridique |
| `BackupService`, `SyncService`, `providers.dart` listent les entités à la main | Chaque nouvelle entité = 4 fichiers à modifier, oubli facile |
| `lib/models/` global + `lib/features/` | Les modules ne sont pas autonomes |
| Aucun fichier (photo, PDF reçu) | EDL, devis, factures, actes impossibles |

Ce qui est bon et qu'on garde : montants en centimes, JSON stable avec UUID,
`Repository<T>`, synchro générique (le serveur stocke n'importe quel type dans
`donnees`), Riverpod sans codegen, go_router, PWA.

## 2. Le modèle métier cible

### 2.1 Qui possède quoi

```
Société (SCI IR, SCI IS, SARL de famille, nom propre / LMNP)
 ├─ Associés (parts, comptes courants)
 ├─ Comptes bancaires, emprunts
 └─ Immeubles (un « immeuble » peut être une maison seule)
     └─ Lots (appartement, studio, parking, cave, local commercial)
         └─ Baux → Locataires, Loyers, Quittances, EDL
```

- **`Company`** (société) : raison sociale, forme, régime fiscal (IR/IS),
  SIREN, siège, date de clôture d'exercice, gérant. Remplace `LandlordSettings`
  comme « bailleur » des quittances. Les réglages Gmail restent globaux.
- **`Building`** (immeuble) : adresse, société propriétaire, statut de cycle
  de vie, données d'acquisition, copropriété ou monopropriété.
- **`Property` devient le lot** : on garde la classe, le store `properties` et le
  code de synchro `bien` (aucune clé renommée), on ajoute `buildingId`.
  Migration : un immeuble créé automatiquement par bien existant.

### 2.2 Le fil rouge : le cycle de vie d'un immeuble

Un même dossier traverse toutes les phases, sans ressaisie :

```
 Repéré → Visité → Analysé → Offre → Compromis → Acte signé → Travaux → En location → (Vendu)
 └──────── Prospection ────────┘ └──── Acquisition ────┘ └ Chantier ┘ └ Gestion locative ┘
```

- **`Opportunity`** (piste) : annonce (lien, prix, surface, DPE), visites,
  contacts (agent), note, photos, simulations. Rattachée à une
  **`SearchMandate`** (recherche : objectif, budget, villes, rendement visé).
- **Piste = projet** (décembre 2026) : dès sa création, la piste a son
  `Building` (+ lots) à l'étape Prospection, hors patrimoine ; « Passer en
  acquis » le fait entrer au patrimoine de la société choisie. Le lien
  piste ↔ immeuble reste → on compare toujours le **prévisionnel**
  (simulation) au **réel** (compta). Voir [CYCLE_DE_VIE.md](CYCLE_DE_VIE.md).
- **`Acquisition`** : jalons (offre, compromis, conditions suspensives, accord
  de prêt, acte), intervenants (notaire, banque, courtier), frais réels.
- **`Loan`** (emprunt) : capital, taux, durée, assurance, différé → échéancier
  calculé, réutilisé par la simulation et par la compta.

### 2.3 Rentabilité (moteur de calcul pur, testé)

`lib/domain/finance/` — aucune dépendance Flutter, couverture de tests élevée.

- Entrées : prix, frais de notaire/agence, travaux, mobilier, financement,
  loyers par lot, vacance, charges (TF, PNO, copro, gestion, entretien, CFE),
  régime fiscal (micro-foncier, réel, LMNP réel, IS avec amortissements par
  composants).
- Sorties : rendements brut / net / net-net, cash-flow mensuel avant et après
  impôt, effort d'épargne, TRI et VAN sur N années avec revente, tableau
  d'amortissement du prêt.
- Plusieurs **scénarios** par piste (prix négocié, autre financement…), comparés
  côte à côte.

### 2.4 Travaux

- **`WorkProject`** (chantier) sur un immeuble ou des lots : budget, dates,
  statut.
- **`WorkItem`** (poste / lot de travaux par corps d'état) : tâches planifiées
  (début, fin, dépendances, artisan) → **planning Gantt**, avancement.
- **`Quote`** / **`Invoice`** (devis, factures artisans) : comparaison de devis,
  budget prévu / engagé / payé, retenue de garantie.
- **Journal de chantier** : notes datées avec photos, réserves à lever.

### 2.5 Gestion locative (existant, étendu)

- Bail : type (nu, meublé, mobilité, commercial, parking), garants, dépôt,
  révision IRL (indice de référence, date), génération du **bail PDF**.
- **États des lieux** (`Inspection`) : pièces → éléments → état + photos,
  comparaison entrée/sortie, PDF, retenues sur dépôt.
- Loyers et quittances (inchangé), **relances d'impayés**, **régularisation
  annuelle des charges**, **candidats** (dossiers de location).
- **Interventions** (demande locataire → artisan → facture).

### 2.6 Comptabilité

Recommandation : **partie double sous le capot, saisie simple à l'écran**.

- **`JournalEntry`** + lignes (compte du plan comptable, montant, lot/immeuble
  analytique). L'utilisateur ne voit que des « opérations » ; les écritures
  sont générées automatiquement par les événements métier : loyer encaissé,
  facture d'artisan payée, échéance de prêt (capital / intérêts / assurance),
  appel de copro, taxe foncière.
- **Banque** : import CSV/OFX, rapprochement avec les opérations prévues.
- **Restitutions** : compte de résultat par immeuble et par société, aides à la
  **2072** (SCI IR) ou à la liasse IS (amortissements, bilan simplifié), **FEC**
  pour l'expert-comptable, export CSV.

### 2.7 Vie de la société

Associés et répartition des parts, comptes courants d'associés, **assemblées
générales** (convocation, PV PDF), registre, **calendrier des échéances**
(2072 en mai, CFE, TF, clôture, AG d'approbation), coffre juridique (statuts,
Kbis, actes).

### 2.8 Briques transverses (utilisées par tous les modules)

| Brique | Rôle |
| --- | --- |
| **Annuaire** (`Contact`) | Artisans, notaires, agents, banquiers, syndics, comptable — rôle + spécialités |
| **Documents** (`Document` + fichier) | Rattachés à n'importe quel élément ; stockés sur le serveur, cache local |
| **Tâches & échéances** (`Task`) | Une seule liste « À faire » alimentée par tous les modules |
| **Journal** (`Note`) | Historique daté d'un immeuble, d'un chantier, d'un locataire |

Rattachement générique : `subjectType` + `subjectId` (ex. `building` / uuid).

## 3. Architecture du code

### 3.1 Arborescence

```
lib/
  app/            démarrage, thème, routeur, coque de navigation
  core/
    ui/           système de design (composants partagés, voir §4.4)
    format.dart   Money, Dates (inchangés)
    platform/     code navigateur (imports conditionnels)
  data/           Repository, Sembast, synchro, sauvegarde — génériques
  domain/         calculs purs : finance/, location/ (prorata, IRL), compta/
  modules/
    shared/       annuaire, documents, tâches, journal
    societes/     sociétés, associés, AG, échéances
    patrimoine/   immeubles, lots, fiche immeuble (hub)
    prospection/  recherches, pistes, visites, simulations
    acquisition/  jalons, emprunts
    travaux/      chantiers, devis, planning, journal de chantier
    location/     baux, locataires, loyers, quittances, EDL, IRL, charges
    compta/       opérations, banque, rapports, exports
    parametres/
  services/       Gmail, PDF communs
```

Chaque module : `models/`, `data/` (providers), `ui/`, et un fichier
`<module>_module.dart` qui le **déclare**.

### 3.2 Déclaration d'un module (fin des listes à la main)

```dart
class AppModule {
  final String id;                 // 'travaux'
  final String label;              // 'Travaux'
  final IconData icon;
  final List<EntityType> entities; // stores, synchro, sauvegarde
  final List<RouteBase> routes;
  final List<HubTab> buildingTabs; // onglets ajoutés à la fiche immeuble
  final List<DashboardCard> cards; // cartes de l'accueil
}

class EntityType<T extends Entity> {
  final String store;      // 'work_projects'
  final String syncCode;   // 'chantier' (valeur du champ type sur le serveur)
  final String prefix;     // 2 caractères pour les nouveaux types
  final T Function(Map<String, Object?>) fromJson;
}
```

Un registre `modules = [...]` alimente automatiquement : les repositories et la
synchro (`SyncType` devient une table construite depuis le registre — les
5 codes existants sont conservés), la **sauvegarde JSON** (toutes les entités,
`formatVersion: 2`, lecture du v1 conservée), le routeur, la navigation, la
fiche immeuble et l'accueil. Ajouter une entité = la déclarer à un seul endroit.

Identifiants serveur : les types existants gardent leur lettre (`b`, `l`, `c`,
`p`, `s`) ; les nouveaux prennent un préfixe de 2 caractères commençant par un
chiffre (`0a`, `0b`…) pour ne jamais entrer en collision.

### 3.3 Données

- `Repository<T>` gagne `watchWhere(field, value)` et `watchById(id)` : un écran
  « lots de l'immeuble X » ne charge plus tout.
- Providers `family` par identifiant (`buildingProvider(id)`,
  `lotsOfBuildingProvider(id)`).
- **Migrations** versionnées (`data/migrations/`), exécutées au démarrage et
  idempotentes (la 1re : un immeuble + la société « Nom propre » par bien
  existant, infos bailleur recopiées dans la société).
- **Fichiers** : nouvelle collection PocketBase `fichiers` (champ fichier,
  `subjectType/subjectId`), compression des photos avant envoi, cache local
  IndexedDB pour consulter hors ligne. Version du module serveur à augmenter.
- **Périmètre** : un sélecteur global « Toutes les sociétés / SCI X » filtre
  listes, tableaux de bord et compta (provider `scopeProvider`).

### 3.4 Tests

- `domain/` : tests unitaires exhaustifs (finance, prorata, IRL, écritures).
- Registre : un test vérifie que chaque `EntityType` a un `syncCode` et un
  préfixe uniques et qu'il est bien couvert par la sauvegarde (aller-retour JSON).
- Migrations : test sur une base v1 en mémoire.

## 4. Ergonomie et design

### 4.1 Principes

1. **L'immeuble est le centre.** Tout se retrouve depuis sa fiche ; les
   modules transverses (Travaux, Location, Compta) sont des vues « tous
   immeubles confondus » des mêmes données.
2. **Une seule liste « À faire »** sur l'accueil : loyers à encaisser, quittances,
   échéances fiscales, tâches de chantier, jalons d'achat, révisions IRL.
3. **Le geste quotidien reste en un clic** (« Paiement reçu » ne bouge pas).
4. **Ordinateur = productivité** (tableaux, vue liste + détail côte à côte,
   raccourcis) ; **iPhone = terrain** (visite, photo de chantier, EDL, encaissement).

### 4.2 Navigation

Ordinateur — barre latérale à sections, repliable :

```
┌──────────────────────┬───────────────────────────────────────────────┐
│ [SCI Les Tilleuls ▾] │  Patrimoine › 12 rue Victor Hugo      [⌕ Ctrl+K]│
│                      │ ┌───────────────────────────────────────────┐ │
│  Accueil             │ │ Repéré ✓ Acheté ✓ Travaux ● Location ○    │ │
│                      │ └───────────────────────────────────────────┘ │
│ PROJETS              │  Synthèse | Lots | Travaux | Location |        │
│  Prospection         │  Finances | Documents | Journal                │
│                      │                                               │
│  Travaux             │  ┌ Loyers/mois ┐ ┌ Cash-flow ┐ ┌ Vacance ┐    │
│                      │  └─────────────┘ └───────────┘ └─────────┘    │
│ PATRIMOINE           │                                               │
│  Immeubles & lots    │  Lots                                         │
│  Location            │  ┌──────┬────────┬──────────┬────────┐        │
│                      │  │ Lot  │ Type   │ Locataire│ Loyer  │        │
│ SOCIÉTÉ              │  └──────┴────────┴──────────┴────────┘        │
│  Comptabilité        │                                               │
│  Juridique & AG      │                                               │
│                      │                                               │
│  Annuaire  Documents │                                               │
│  Paramètres          │                                               │
└──────────────────────┴───────────────────────────────────────────────┘
```

iPhone — barre du bas à 5 entrées : **Accueil · Patrimoine · Location ·
Travaux · Plus** (Plus = Prospection, Compta, Juridique, Annuaire,
Documents, Paramètres). Le menu Acquisitions a disparu : le suivi d'achat est
l'onglet *Achat* du projet. Bouton **+** contextuel (photo de chantier, visite,
paiement, dépense).

### 4.3 Écrans clés

- **Accueil** : sélecteur de période + chiffres clés (loyers encaissés / attendus,
  cash-flow, vacance, budget travaux), liste « À faire », derniers événements.
- **Prospection** : tableau Kanban des pistes par étape (glisser-déposer sur
  ordinateur), carte de chaque piste avec prix, rendement simulé, note.
- **Simulateur** : formulaire à gauche, résultats en direct à droite (sur iPhone :
  onglets Hypothèses / Résultats), comparaison de scénarios.
- **Chantier** : budget prévu / engagé / payé, Gantt (ordinateur) ou liste par
  semaine (iPhone), journal photo.
- **Location** : loyers du mois (l'actuel accueil), baux, locataires, quittances,
  EDL, candidats.
- **Compta** : opérations à catégoriser, rapprochement bancaire, rapports.

### 4.4 Système de design (`lib/core/ui/`)

Thème Material 3 conservé (bleu `#1F4E79`), une couleur par phase du cycle de
vie (prospection, acquisition, travaux, location) utilisée dans les puces et la
frise. Composants communs à créer une fois :

`PageScaffold` (titre, fil d'Ariane, actions, largeur max) · `MasterDetail` ·
`ResponsiveTable` (tableau sur ordinateur, cartes sur iPhone) · `StatCard` ·
`StatusChip` · `LifecycleStepper` · `KanbanBoard` · `GanttChart` · `Timeline` ·
`EmptyState` · `SectionCard` · champs existants (`MoneyField`, dates…).

## 5. Feuille de route

Phase 0 livrée en décembre 2026 (voir CLAUDE.md pour les conventions qui en
découlent). Reste de la phase 0 à reprendre au fil de l'eau : formulaires lot,
bail et locataire encore sur l'ancien en-tête (sans `PageScaffold`).

Phases 2, 3 et 4 (hors journal photo, qui attend les documents de la phase 1)
et l'annuaire livrés sur `test` le 4 décembre 2026, à valider avant la prod.
Restent à faire : documents et pièces jointes (devis PDF, actes), tâches et
échéances transverses sur l'Accueil (prochain jalon d'achat, tâches de
chantier en retard, factures à payer), emprunts dans le simulateur et la
compta (intérêts déductibles).

Chaque phase est utilisable seule et passe par `test` avant la prod.

| Phase | Contenu | Résultat visible |
| --- | --- | --- |
| **0. Fondations** ✅ | Registre de modules et d'entités (synchro + sauvegarde génériques), nouvelle arborescence, système de design, nouvelle navigation, sociétés + immeubles + migration des biens, quittances au nom de la société | Même usage qu'aujourd'hui, nouvelle coque, plusieurs SCI possibles |
| **1. Transverse** | Annuaire ✅, tâches & échéances, documents (fichiers sur le serveur), journal | Accueil « À faire », pièces jointes partout |
| **2. Prospection** ✅ | Recherches, pistes, visites, Kanban, **simulateur de rentabilité**, onglet Rentabilité (prévu / réel) | Suivi de recherche complet |
| **3. Acquisition** ✅ | Jalons, intervenants, emprunts et échéancier, conversion piste → immeuble | Achat suivi de l'offre à l'acte |
| **4. Travaux** ✅ (sauf journal photo) | Chantiers, devis, factures, budget, planning Gantt, journal photo | Pilotage de chantier |
| **5. Location avancée** | Bail PDF, EDL, IRL, régularisation de charges, impayés, candidats | Gestion locative complète |
| **6. Comptabilité** | Écritures auto, import bancaire, rapprochement, 2072 / IS, FEC | Compta de la SCI |
| **7. Juridique** | Associés, comptes courants, AG et PV, calendrier fiscal | Vie sociale de la SCI |

## 6. Points à trancher

- **Régime des SCI** (IR, IS, les deux ?) : détermine la profondeur de la
  compta (2072 seule, ou bilan + amortissements).
- **Expert-comptable** : si oui, priorité à un export propre (FEC) plutôt qu'à
  une liasse complète dans l'app.
- **Banque** : import de fichiers (gratuit, recommandé) ou agrégateur
  (payant, à éviter au départ).
