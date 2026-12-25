# Cycle de vie d'un bien : de la piste au patrimoine

Document de conception (décembre 2026). Il décrit comment un bien traverse
l'application, de l'annonce repérée jusqu'à la gestion locative. Il fixe aussi
la structure de données visée pour la suite : planning, fiscalité et
comptabilité.

## 1. Le principe : un seul dossier, du début à la fin

Un bien est **un immeuble (`Building`) et ses lots (`Property`) dès le premier
jour**. On ne crée jamais une seconde fiche au moment de l'achat : tout ce qui
est saisi pendant la prospection reste en place. Seule **l'étape** de
l'immeuble décide où il apparaît.

| Étape de la piste (`Opportunity.status`) | Étape de l'immeuble (`Building.status`) | Où on le voit |
| --- | --- | --- |
| Repéré, Visité, Analysé | `prospection` | **Prospection** (projet) |
| Offre, Compromis | `acquisition` | **Prospection** (projet) |
| Abandonné | `prospection` | Prospection, filtre « Abandonnées » |
| Acquis | `travaux` ou `location` | **Patrimoine** (+ Travaux, Location…) |
| — | `vendu` | Patrimoine (sortie) |

`Building.isProject` (étape `prospection` ou `acquisition`) est **le** filtre.
Les providers du patrimoine (`portfolioBuildingsProvider`,
`scopedBuildingsProvider`, `scopedPropertyIdsProvider`) écartent les projets.
Toutes les listes qui en découlent (immeubles, lots, location, charges,
chantiers de la rubrique Travaux, chiffres de l'accueil) les ignorent donc
sans code supplémentaire. Pendant le projet, `Building.companyId` peut rester
vide : la société est choisie au passage en acquis.

## 2. Les transitions

```
 Nouvelle piste ──► immeuble « projet » + N lots (d'après l'annonce)
      │              piste.buildingId = immeuble
      │
      ├─ notes, grille de visite, scénarios, travaux chiffrés (chantiers, devis),
      │  emprunt envisagé, lots détaillés…            (tout sur l'immeuble)
      │
      ├─ Offre ─────► immeuble en `acquisition`, suivi d'achat créé
      ├─ Compromis ─► jalon « Compromis signé » coché (échéances calculées)
      │
      └─ Passer en acquis (bouton, colonne « Acquis » ou jalon « Acte signé »)
            société, date d'acte, prix, frais, étape suivante
            ─► immeuble au patrimoine (`travaux` ou `location`)
            ─► acte coché, piste « Acquis »
            ─► planning des travaux recalé sur l'acte (option)
```

- **Annonce avant la piste** : une annonce (`Listing`) se trie à part
  (nouvelle, à creuser, écartée). « À visiter » crée la piste et son projet
  avec les valeurs déjà connues ; l'annonce garde le lien (`opportunityId`).
  Si la piste est supprimée, l'annonce reste et peut en recréer une.
- **Jalons ↔ piste** : cocher « Offre acceptée » ou « Compromis signé »
  dans l'onglet *Achat* fait avancer la piste ; faire avancer la piste
  jusqu'à « Compromis » coche le jalon (date modifiable).
- **Abandon** : la piste passe en « Abandonné », l'immeuble reste hors
  patrimoine ; « Reprendre le projet » le relance.
- **Suppression d'un projet** : piste, lots, notes, grille de visite,
  simulations, suivi d'achat,
  chantiers (tâches, devis, factures) et emprunts. Refusée pour un immeuble
  du patrimoine.
- Une piste acquise ne revient plus en arrière : son immeuble vit au
  patrimoine.

Code : `lib/modules/prospection/project_service.dart` (`ProjectStore`, sans
interface, testé dans `test/projet_test.dart`) et `ui/project_actions.dart`
(fenêtres).

## 3. L'onglet Achat (ancien menu Acquisitions)

Le menu *Acquisitions* n'existe plus : le suivi d'achat (`Acquisition`) est
l'onglet **Achat** du projet, et il reste visible une fois l'immeuble acquis,
comme historique. Il contient :

- **7 jalons** : offre acceptée, compromis, fin de rétractation (+10 j),
  demandes de prêt (+30 j), accord de prêt (+50 j), levée des conditions
  suspensives (+60 j), acte (+90 j). Chaque jalon a une date prévue (ou estimée
  depuis le compromis), une date de réalisation et des notes. Les retards
  s'affichent en rouge. Le prochain jalon apparaît sur l'onglet *Projet* et
  dans « À suivre » de l'accueil.
- **Prix et frais** : prix net vendeur, frais d'agence et de notaire, dépôt
  de garantie, prêt demandé.
- **Intervenants** : notaire, agence, banque ou courtier.
- Un accès aux **emprunts** de l'immeuble.

## 4. Structure de l'application

| Adresse | Page |
| --- | --- |
| `/prospection` | Annonces à trier, kanban des pistes, comparateur, carnet, recherches, simulations |
| `/prospection/annonces/nouvelle` | Nouvelle annonce (`?texte=` : lien ou texte à reprendre) |
| `/prospection/annonces/:id` | Fiche d'une annonce |
| `/prospection/annonces/carte` | Carte des annonces et de la zone |
| `/prospection/annonces/reglages` | Point de départ, communes, limites |
| `/prospection/pistes/nouvelle` | Nouvelle piste (crée le projet) |
| `/prospection/pistes/:id` | Redirige vers le projet de la piste |
| `/prospection/projets/:immeuble` | **Page projet** |
| `/prospection/projets/:immeuble/visite` | Grille de visite |
| `/prospection/projets/:immeuble/immeuble` | Caractéristiques de l'immeuble |
| `/prospection/projets/:immeuble/lot/…` | Lots du projet |
| `/prospection/achats/:id/modifier` | Prix, frais et intervenants de l'achat |
| `/patrimoine/:immeuble` | Fiche d'un immeuble du patrimoine |

Les deux fiches s'appuient sur les mêmes onglets (`BuildingTab`). Chaque
onglet déclare s'il apparaît pendant le projet (`inProject`), au patrimoine
(`inPortfolio`) et à quelle condition (`visibleWhen`) :

| Onglet | Projet | Patrimoine |
| --- | --- | --- |
| Synthèse (0) | | ✓ |
| Projet (5) : notes et étude | ✓ | ✓ s'il vient d'une piste |
| Lots (10) | ✓ (ouverture en formulaire) | ✓ |
| Achat (20) | ✓ | ✓ |
| Emprunts (30) | ✓ | ✓ |
| Travaux (40) | ✓ (« envisagés ») | ✓ |
| Location (50), Dépenses (55) | | ✓ |
| Rentabilité (60) | ✓ (prévisionnel seul) | ✓ (prévu / réel) |

Chaque fiche renvoie vers l'autre si l'étape ne lui correspond plus. Pour
construire un lien vers un immeuble, utiliser `buildingPath(b, tab: …)`.

**Migration** (au démarrage, hors synchronisation en cours, idempotente,
identifiants déterministes donc sans doublon entre appareils) : chaque piste
sans immeuble reçoit son projet et ses lots. Chaque immeuble en prospection ou
en cours d'achat sans piste (créé avant ce changement) reçoit sa piste.

## 5. Structure de données à long terme

État actuel (✅) et briques à venir (proposées). Préfixes serveur libres :
`1c` et suivants. Tout se rattache à l'immeuble, au lot ou à la société, ce
qui permet de filtrer partout par périmètre.

```
Company ─┬─ FiscalYear* ── JournalEntry* ── lignes (compte, débit/crédit,
         │                                   immeuble/lot analytique, source)
         ├─ BankAccount* ── BankTransaction* (import, rapprochement → écriture)
         ├─ Loan ✅ (échéancier calculé)
         └─ Building ✅ (étape = projet / patrimoine)
              ├─ Opportunity ✅ (piste, visites, annonce) ── Simulation ✅
              ├─ ProjectNote ✅ (carnet) · VisitSheet ✅ (grille de visite)
              ├─ Acquisition ✅ (jalons, prix, frais)
              ├─ Property ✅ (lots) ── Lease ✅ ── RentPayment ✅
              ├─ WorkProject ✅ ── WorkTask ✅ (planning) ── WorkExpense ✅
              ├─ Dépense ✅ (charges et factures)
              ├─ DepreciationPlan* (composants amortissables)
              └─ Document* / Task* (rattachement générique subjectType/subjectId)
```

### 5.1 Planning unifié (agenda)

Un **agenda calculé** plutôt qu'une table de plus : un provider assemble les
échéances de chaque module, avec la même forme (date, titre, sujet, lien,
fait ou non).

- jalons d'achat (`Acquisition`) ✅ ;
- tâches de chantier (`WorkTask`) ✅, factures à payer (`WorkExpense`) ✅ ;
- échéances de prêt (`Loan`) ;
- échéances locatives : révision IRL, fin de bail, régularisation des
  charges ;
- **calendrier fiscal** généré par société selon son régime : 2072 (SCI IR,
  mai), 2044 (nom propre), liasse et acomptes d'IS, CFE (décembre), taxe
  foncière (octobre), AG d'approbation (6 mois après la clôture) ;
- tâches libres : nouvelle entité `Task` (préfixe à prendre) : titre, échéance, fait le,
  `subjectType` / `subjectId`, notes.

Affichage : « À suivre » de l'accueil (déjà en place pour les jalons et les
chantiers), puis une page *Agenda* (mois / liste) et un export iCal.

Planning de travaux dans un projet : les dates saisies avant l'achat sont des
hypothèses. Le passage en acquis propose de **recaler tout le planning** sur
l'acte, en jours calendaires. Ensuite : dépendances entre tâches
(`WorkTask.dependsOn`), réception et réserves.

### 5.2 Fiscalité

- `FiscalYear` (préfixe à prendre) : exercice d'une société (début, fin, régime IR / IS /
  micro / réel, clôturé ou non). Il borne la compta et les déclarations.
- `DepreciationPlan` (préfixe à prendre) : pour l'IS et le LMNP, répartition du prix
  (terrain non amortissable, gros œuvre, façade, installations, agencements,
  mobilier) et durée de chaque composant. Calculs purs dans
  `lib/domain/finance/` (comme `tax.dart`).
- Qualification fiscale des travaux, à porter par `WorkExpense` (champ à
  ajouter, avec valeur par défaut) : entretien ou réparation (déductible),
  amélioration, construction ou agrandissement (non déductible à l'IR,
  immobilisé à l'IS). Cette qualification fait le lien entre Travaux, Compta
  et la 2072.
- Déficit foncier reportable suivi par exercice.

### 5.3 Comptabilité

Partie double sous le capot, saisie simple à l'écran (voir REFONTE §2.6) :

- ✅ `AccountingBook` (`0q`) : réglages et soldes de départ d'une entité (LMNP au
  réel ou SCI à l'IS ; les autres régimes sont refusés).
- ✅ `JournalEntry` (`0r` validées, `0s` manuelles au brouillard) : date,
  journal, lignes (compte, débit, crédit, immeuble et lot), **origine**
  (dépense, loyer, dépôt, échéance de prêt). Le brouillard est recalculé, jamais
  stocké ; une écriture validée est numérotée et figée.
- ✅ `LoanOperation` (`0t`) : échéances réellement prélevées et déblocages.
- ✅ `FixedAsset` (`0u`) : immobilisation, plan d'amortissement, sortie.
- ✅ `FiscalClosing` (`0v`) : préparation de la clôture (régularisations
  écartées ou ajoutées, soldes de la banque) ; l'exercice est clos par une
  écriture de clôture, sans retour possible.
- ✅ Résultat fiscal LMNP : limite d'amortissement, amortissements différés et
  déficits suivis par année, liasse préparatoire case par case (2033-A à C),
  FEC et dossier annuel (PDF, tableurs, ZIP). SCI : impôt, contribution
  sur les revenus locatifs, comptes d'associés, affectation du résultat.
- ✅ `BankLine` (`0w`) : ligne de relevé importée (CSV ou OFX), reliée aux
  dépenses, loyers, dépôts et échéances. Elle vérifie, elle ne crée jamais
  d'écriture. Lecture des tickets et simulations fiscales : voir CLAUDE.md.
- À l'acte, `Acquisition` produit l'écriture d'immobilisation (prix, frais).
  Chaque `WorkExpense` payée produit une charge ou une immobilisation selon
  sa qualification. Chaque `RentPayment` produit un produit.
- Restitutions : résultat par immeuble et par société, prévisionnel
  (`Simulation`) comparé au réel, 2072 / liasse IS, FEC.

### 5.4 Documents

`Document` (`0n`) : fichier stocké sur le serveur (collection PocketBase
dédiée), rattaché par `subjectType` / `subjectId`. Exemples : devis PDF d'un
`WorkExpense`, compromis et acte d'une `Acquisition`, diagnostics d'un
`Building`, photos de visite d'une `Opportunity`. Pendant la prospection, ce
sont les pièces du projet. Elles suivent l'immeuble au patrimoine, puisque
c'est le même.

### 5.5 Ordre de construction proposé

1. **Documents** : devis et diagnostics joints au projet dès la prospection.
2. **Agenda et tâches** : échéances de tous les modules et calendrier fiscal.
3. **Comptabilité** : écritures générées, banque, rapprochement.
4. **Fiscalité** : exercices, amortissements, aides aux déclarations.

Règles à garder : ajouter des champs avec valeur par défaut, ne jamais
renommer de clé ni de store, déclarer chaque nouvelle entité dans
`allEntityTypes`.
