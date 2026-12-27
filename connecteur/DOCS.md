# Gestion locative (connecteur Claude)

Permet à Claude (web, ordinateur, iPhone) de lire et de compléter la
**prospection** de l'app : pistes, carnet de notes, grille de visite, scénarios.
Il n'a accès ni aux locataires, ni aux baux, ni aux dépenses, ni à la
comptabilité, et il ne peut rien supprimer.

## Réglages (onglet Configuration)

| Option | Valeur |
|---|---|
| Clé de synchronisation TEST | la même que `cle_test` du module *Gestion locative* |
| Jeton secret TEST | 32 caractères minimum, à fabriquer (voir docs/CONNECTEUR_CLAUDE.md) |
| Clé et jeton PROD | vides pour l'essai ; sans eux, la prod est hors d'atteinte |
| Nom Tailscale | `gestion-locative-claude` |

## Adresse à coller dans Claude

`https://gestion-locative-claude.<réseau>.ts.net/mcp/<jeton>`

Le journal affiche l'adresse sans le jeton, qui n'est jamais journalisé.

## Urgence

Onglet **Info › Arrêter** : Claude n'a plus aucun accès. L'app et ses données
continuent de fonctionner normalement.
