# Connecteur Claude : écrire dans l'app depuis Claude

Un projet Claude peut créer des pistes et les compléter directement dans l'app.
Le connecteur est un module Home Assistant à part (`connecteur/`), sur la même
Raspberry Pi que le serveur de données : l'installer, l'arrêter ou le mettre à
jour ne touche ni aux bases ni à l'app.

```
Claude (serveurs d'Anthropic) ──HTTPS 443──▶ Tailscale Funnel
   https://gestion-locative-claude.<réseau>.ts.net/mcp/<jeton>
                                   │
                                   ▼
   module « connecteur Claude » ──clé de synchro──▶ base TEST (ou PROD)
                                                        │ synchronisation
                                                        ▼
                                                  app sur PC et iPhone
```

## Ce que Claude peut faire

| Outil | Rôle |
|---|---|
| `list_leads`, `get_lead` | lire les pistes, leurs notes, visites et scénarios |
| `create_lead` | créer une piste, son projet et ses lots ; refuse les doublons |
| `update_lead` | compléter la fiche ; étapes Repéré, Visité, Analysé |
| `add_notes` | notes, appels, idées, choses à faire |
| `fill_visit_sheet` | grille de visite et documents à demander |
| `save_scenario` | hypothèses d'un scénario ; l'app calcule la rentabilité |

Il ne peut pas : supprimer, joindre une photo ou un PDF, passer une piste à
Offre, Compromis, Acquis ou Abandonné, modifier un bien acquis, ni lire ou
écrire autre chose que la prospection. Une information déjà saisie n'est
remplacée que si Claude le demande explicitement (`remplacer`), ce que ses
consignes lui interdisent de faire sans votre accord.

## Installation (une fois)

### 1. Fabriquer le jeton

Dans PowerShell sur le PC, puis à garder dans le gestionnaire de mots de passe :

```powershell
$b = New-Object byte[] 32; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b); [Convert]::ToBase64String($b).TrimEnd('=').Replace('+','-').Replace('/','_')
```

**Qui a l'adresse complète peut lire et compléter vos pistes.**

### 2. Installer le module

1. Home Assistant › **Paramètres › Modules › Boutique › ⋮ › Rechercher des mises
   à jour**. Le dépôt est déjà déclaré pour le serveur : le module **Gestion
   locative (connecteur Claude)** apparaît. **Installer**.
2. Onglet **Configuration** : *Clé de synchronisation TEST* (la même que
   `cle_test` du module Gestion locative) et *Jeton secret TEST*. Laisser les
   deux réglages PROD vides. **Enregistrer**.
3. Onglet **Info** : activer **Démarrage au boot** et **Chien de garde**, puis
   **Démarrer**.
4. Onglet **Journal** : ouvrir le lien `https://login.tailscale.com/…` pour
   relier ce nouveau nom à votre compte. Si un lien pour autoriser Funnel
   s'affiche, l'ouvrir puis redémarrer le module. Attendre
   « Connecteur prêt ».
5. Vérifier : `https://gestion-locative-claude.<réseau>.ts.net/sante` affiche
   `ok`.

### 3. Relier Claude

Sur <https://claude.ai>, depuis un ordinateur :

1. **Paramètres › Connecteurs › Ajouter un connecteur personnalisé**.
2. Nom : `Gestion locative (TEST)`. Adresse :
   `https://gestion-locative-claude.<réseau>.ts.net/mcp/<jeton>`. Sans connexion
   (« No sign in »).
3. L'activer dans le projet de recherche immobilière. Pour les outils qui
   écrivent, garder la demande d'accord à chaque fois, au moins au début.

Dans les instructions du projet, on peut ajouter :

> Quand une recherche sur un bien est terminée, range-la dans l'application avec
> le connecteur Gestion locative : cherche d'abord si la piste existe, puis
> complète-la ou crée-la, avec des notes courtes, une par sujet.

## Passer en prod

Après validation de l'essai, et une fois le carnet de notes et la grille de
visite en prod (sinon l'app de prod ne les affiche pas) :

1. Fabriquer un **autre** jeton, le mettre avec `cle_prod` dans les deux réglages
   PROD du module, redémarrer.
2. Dans Claude, ajouter un second connecteur `Gestion locative` avec ce jeton,
   puis retirer celui de test.

## Entretien

- **Changer le jeton** : réglage du module, redémarrer, puis retirer et rajouter
  le connecteur dans Claude (son adresse ne se modifie pas).
- **Développement** : ce que le connecteur sait de l'app (champs, étapes, points
  de visite) est dans `connecteur/gestion_mcp/app_model.json`, écrit depuis le
  code de l'app. `test/connecteur_test.dart` échoue s'il n'est plus à jour :

  ```bash
  CONNECTOR_MODEL=write flutter test test/connecteur_test.dart
  ```

  puis augmenter `version` dans `connecteur/config.yaml`.
- **Tests** (Python 3.12, dans un environnement hors du Drive) :
  `pip install -r requirements-dev.txt`, puis `python -m pytest` dans
  `connecteur/`. Si les éléments écrits changent volontairement :
  `CONNECTOR_SAMPLES=write python -m pytest`, puis le test Flutter ci-dessus.
  Le workflow `connecteur.yml` rejoue tout contre un vrai PocketBase.
