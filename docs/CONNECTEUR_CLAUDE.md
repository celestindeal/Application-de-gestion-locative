# Connecteur Claude : écrire dans l'app depuis Claude

Un projet Claude peut lire et compléter toutes les données de l'app. Il ne
supprime que ce qu'il a lui-même créé.
Le connecteur est un conteneur à part (`connecteur/`), sur la même
Raspberry Pi que le serveur de données : l'installer, l'arrêter ou le mettre à
jour ne touche ni aux bases ni à l'app.

**Il est relié à la prod uniquement** (depuis le 27 décembre 2026) : tout ce que
Claude écrit arrive dans les vraies données. Il n'a pas la clé de test.

```
Claude (serveurs d'Anthropic) ──HTTPS 443──▶ Tailscale Funnel
   https://gestion-locative-claude.<réseau>.ts.net/mcp/<jeton>
                                   │
                                   ▼
   module « connecteur Claude » ──clé de synchro──▶ base PROD
                                                        │ synchronisation
                                                        ▼
                                                  app sur PC et iPhone
```

## Ce que Claude peut faire

| Outil | Rôle |
|---|---|
| `list_leads`, `get_lead` | lire les pistes, leurs notes, visites et scénarios |
| `create_lead` | créer une piste, son projet et ses lots ; refuse les doublons |
| `update_lead` | compléter la fiche et changer l'étape (sauf Acquis) |
| `add_notes` | notes, appels, idées, choses à faire, sur n'importe quel élément |
| `fill_visit_sheet` | grille de visite et documents à demander |
| `save_scenario` | hypothèses d'un scénario ; l'app calcule la rentabilité |
| `list_notes`, `update_note` | tâches et notes de toute l'app ; marquer une tâche faite |
| `list_works`, `get_work` | chantiers, postes, devis et factures |
| `save_work`, `save_work_items`, `save_quote` | chantier, postes chiffrés, devis reçus |
| `list_contacts`, `save_contact` | annuaire ; refuse les doublons |
| `list_data`, `get_data` | chercher et lire **tout le reste** |
| `describe_data`, `save_data` | connaître les champs d'un genre, puis créer ou compléter |
| `delete_item` | supprimer ce que Claude a créé, et rien d'autre |

« Tout le reste » : sociétés, immeubles, lots, locataires, baux, loyers, listes
de contrôle et états des lieux, dépenses et modèles récurrents, emprunts et
échéances, suivi d'achat, comptabilité (réglages, écritures au brouillard,
immobilisations, exercices, relevés bancaires).

**Données personnelles** : Claude voit donc les noms, coordonnées et dates de
naissance des locataires, quand la demande le conduit à lire ces fiches.

### Ce qui protège vos données

- Chaque valeur est contrôlée (nombre, date, choix, élément cité existant) et
  suit les règles des formulaires : prorata d'un loyer, numéro de quittance,
  dépense à compléter ou validée, écriture équilibrée, exercice clos…
- Une information déjà saisie n'est **remplacée** que si Claude le demande
  explicitement (`remplacer`), ce que ses consignes lui interdisent de faire sans
  votre accord.
- Une information que **vous** avez saisie n'est jamais **effacée** : ni un champ
  vidé, ni une ligne retirée d'une liste. Cela se fait dans l'app.

### Ce qui se fait seulement dans l'app

- « Passer en acquis » (l'app demande la société, la date d'acte et les frais) ;
- joindre une photo, un PDF ou un justificatif ;
- envoyer une quittance : un loyer enregistré par Claude n'envoie aucun mail ;
- valider ou annuler une écriture, clore un exercice, annuler une dépense ;
- les réglages de l'app (Gmail).

### Ce qu'il peut supprimer

Seulement ce que **Claude a créé**, quel que soit le genre. La marque est dans
l'identifiant de l'élément (UUID de version 8, que l'app ne fabrique jamais) :
elle tient même si vous le modifiez ensuite. Quelques éléments ont un identifiant
imposé (échéance de prêt, exercice, état des lieux, liste de contrôle, ligne de
relevé, réglages comptables, immeuble et lots d'une piste) : ceux de Claude sont
notés dans `crees-prod.json`, à côté de `options.json`.

- Une piste part avec son projet, un chantier avec ses postes et ses devis.
- **Refusé** si autre chose en dépend (un bail avec des loyers…), si vous y avez
  joint un fichier, si la quittance est partie, si la dépense est comptabilisée
  ou l'exercice clos.
- Si vous avez modifié l'élément depuis, Claude doit vous demander une
  confirmation.
- Ce que Claude a créé avant la version 1.1.0 n'a pas la marque : ces
  identifiants sont dans `crees_prod`, dans `options.json`.
- Une suppression ne s'annule pas dans l'app : il faut repartir de la sauvegarde
  de la nuit (docs/SERVEUR.md § 5).

## Installation (une fois)

### 1. Fabriquer le jeton

Dans PowerShell sur le PC, puis à garder dans le gestionnaire de mots de passe :

```powershell
$b = New-Object byte[] 32; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b); [Convert]::ToBase64String($b).TrimEnd('=').Replace('+','-').Replace('/','_')
```

**Qui a l'adresse complète peut lire et compléter toutes vos données**, celles des
locataires comprises : la traiter comme un mot de passe.

### 2. Démarrer le conteneur

Sur la Raspberry Pi, dans `/srv/applis` (voir docs/SERVEUR.md § 4) :

1. Écrire `donnees/connecteur-locatif/options.json` : `cle_prod` (la même que
   celle du serveur), `jeton_prod`, `adresse_prod`, `nom_tailscale`
   (`gestion-locative-claude`), `limite_par_minute` (60). Laisser `cle_test` et
   `jeton_test` vides : sans eux, la base de test est inaccessible.
2. `sudo docker compose --profile connecteur up -d --build connecteur-locatif`.
3. `sudo docker compose --profile connecteur logs -f connecteur-locatif` :
   ouvrir le lien `https://login.tailscale.com/…` avec le même compte que le
   serveur, puis attendre « Connecteur prêt ».
4. Vérifier : `https://gestion-locative-claude.<réseau>.ts.net/sante` affiche
   `ok`.

### 3. Relier Claude

Sur <https://claude.ai>, depuis un ordinateur :

1. **Paramètres › Connecteurs › Ajouter un connecteur personnalisé**.
2. Nom : `Gestion locative`. Adresse :
   `https://gestion-locative-claude.<réseau>.ts.net/mcp/<jeton>`. Sans connexion
   (« No sign in »).
3. L'activer dans le projet de recherche immobilière. Pour les outils qui
   écrivent, garder la demande d'accord à chaque fois, au moins au début.

Dans les instructions du projet, on peut ajouter :

> Quand une recherche sur un bien est terminée, range-la dans l'application avec
> le connecteur Gestion locative : cherche d'abord si la piste existe, puis
> complète-la ou crée-la, avec des notes courtes, une par sujet.

## Entretien

- **Changer le jeton** : `jeton_prod` dans `options.json`, redémarrer, puis retirer et rajouter
  le connecteur dans Claude (son adresse ne se modifie pas).
- **Développement** : ce que le connecteur sait de l'app (genre de chaque champ,
  étapes, points de visite) est dans `connecteur/gestion_mcp/app_model.json`, écrit depuis le
  code de l'app. `test/connecteur_test.dart` échoue s'il n'est plus à jour :

  ```bash
  CONNECTOR_MODEL=write flutter test test/connecteur_test.dart
  ```

  puis augmenter `version` dans `connecteur/config.yaml`. Un champ ou un type
  nouveau est reconnu tout seul (`test/connecteur_modele.dart`) ; le test échoue
  s'il faut préciser ses choix ou l'élément qu'il désigne. Les règles propres à un
  genre sont dans `connecteur/gestion_mcp/donnees.py`.
- **Tests** (Python 3.12, dans un environnement hors du Drive) :
  `pip install -r requirements-dev.txt`, puis `python -m pytest` dans
  `connecteur/`. Si les éléments écrits changent volontairement :
  `CONNECTOR_SAMPLES=write python -m pytest`, puis le test Flutter ci-dessus.
  Le workflow `connecteur.yml` rejoue tout contre un vrai PocketBase.
