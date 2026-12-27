# Connecteur Claude : écrire dans l'app depuis Claude

Un projet Claude peut lire et compléter directement dans l'app la prospection,
les travaux, les tâches et l'annuaire.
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
| `update_lead` | compléter la fiche ; étapes Repéré, Visité, Analysé |
| `add_notes` | notes, appels, idées, choses à faire |
| `fill_visit_sheet` | grille de visite et documents à demander |
| `save_scenario` | hypothèses d'un scénario ; l'app calcule la rentabilité |
| `list_notes`, `update_note` | tâches et notes de toute l'app ; marquer une tâche faite |
| `list_works`, `get_work` | chantiers, postes et devis |
| `save_work`, `save_work_items`, `save_quote` | chantier, postes chiffrés, devis reçus |
| `list_contacts`, `save_contact` | annuaire ; refuse les doublons |
| `delete_item` | supprimer ce que Claude a créé, et rien d'autre |

Il ne peut pas : joindre une photo ou un PDF, passer une piste à Offre,
Compromis, Acquis ou Abandonné, ni modifier un bien acquis. Une information déjà
saisie n'est remplacée que si Claude le demande explicitement (`remplacer`), ce
que ses consignes lui interdisent de faire sans votre accord.

**Hors d'accès** : patrimoine, location, dépenses et factures, sociétés, emprunts
et comptabilité. Seule exception, pour situer un chantier ou une tâche : le nom
et la ville des immeubles et le nom des lots, en lecture. Les notes sur un
locataire, un emprunt ou une société ne lui sont pas montrées.

### Ce qu'il peut supprimer

Seulement ce que **Claude a créé** : piste, note, scénario, chantier, poste,
devis, contact. La marque est dans l'identifiant de l'élément (UUID de version 8,
que l'app ne fabrique jamais) : elle tient même si vous le modifiez ensuite.

- Une piste part avec son projet, un chantier avec ses postes et ses devis.
- **Refusé** si vous y avez rattaché quelque chose : une note, une photo, un lot,
  une facture, un emprunt…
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

**Qui a l'adresse complète peut lire et compléter vos pistes.**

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
