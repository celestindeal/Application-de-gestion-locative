# Prospection : trier les annonces

L'application n'ouvre **jamais** un site d'annonces : elle travaille sur ce que
vous collez, partagez ou recevez par mail.

## Ajouter une annonce

| Depuis | Comment |
| --- | --- |
| Ordinateur | *Nouvelle annonce* › *Coller* (lien et texte copiés sur le site) |
| iPhone | Raccourci ci-dessous, ou *Coller* |
| Android | *Partager* › *Gestion locative* (application installée) |
| Claude | *Copier la demande pour Claude*, puis *Importer sa réponse* |
| Mail d'alerte | Boîte dédiée relevée par le module (`serveur/DOCS.md`) |

### Raccourci iPhone

App **Raccourcis** › **+** :

1. *Recevoir* **Texte** et **URL** de la **feuille de partage**.
2. *Encoder l'URL* : entrée du raccourci.
3. *Ouvrir l'URL* :
   `https://celestindeal.github.io/Application-de-gestion-locative/?texte=`
   suivi du résultat de l'étape 2.

Le raccourci ouvre Safari, pas l'icône de l'écran d'accueil : sur iPhone, les
deux gardent leurs données à part. Connectez aussi Safari à la synchronisation
(Paramètres › Synchronisation) pour retrouver l'annonce partout.

## Lire l'étude

- **Prix max** : le prix à ne pas dépasser pour le rendement **et** le cash-flow
  visés, avec le meilleur scénario.
- **A. Tel quel** est toujours affiché : la différence avec les autres
  scénarios repose sur un potentiel non vérifié.
- **Score** : ramené aux données connues. Une donnée inconnue n'est jamais
  comptée comme un zéro.
- **Avis** : une aide. Votre choix (*À visiter*, *À creuser*, *Écarter*) n'est
  jamais changé par un recalcul.
- **Figer l'étude** : elle garde ses hypothèses même si vous changez les
  réglages ensuite.

Tout est avant impôt et sert à trier, pas à décider d'un achat.

## Urbanisme, risques et marché

- **Zone du PLU** : lue chez l'IGN au point de l'adresse. Avec la rue seule,
  toutes les zones possibles autour s'affichent ; choisissez la bonne quand
  vous la connaissez.
- **Règles par commune** (Réglages › *Règles par commune*) : ce que vous avez lu
  ou demandé. Seule une règle « Confirmée par écrit » peut écarter un bien.
- **Prix face au marché** : ventes réelles (DVF). Le repère dit combien de
  ventes il utilise et ce qu'il a fallu élargir.
- **Préparer la visite** : questions tirées de ce que la fiche ne dit pas. « À
  visiter » les range dans le carnet de la piste, avec les chiffres du jour.

Une panne d'un service laisse l'annonce enregistrée : relancez le contrôle
depuis la fiche.

## Mails d'alerte lus automatiquement

Les alertes de vente de Leboncoin et de Jinka deviennent des annonces toutes
seules, après la synchronisation. Une annonce déjà connue est mise à jour (prix,
date), jamais créée deux fois.

- Ces mails ne détaillent pas tout : au plus 5 annonces chez Leboncoin et 3 chez
  Jinka dans ceux étudiés. Le mail reste alors « à lire », avec le nombre
  d'annonces restantes et un bouton vers le site.
- Un mail d'un autre site reste « à lire » : l'annonce se crée à la main.
- Jinka ne donne ni le type de bien ni le numéro de l'annonce. Le même bien vu
  sur deux sites est proposé en doublon, jamais réuni seul.
- L'application prévient si un site se tait depuis 10 jours, ou si ses trois
  derniers mails n'ont rien donné.

## Pas de service payant

Décision du 25/12/2026 : aucune API d'annonces payante. L'application n'utilise
que des services publics gratuits, ce que vous collez, et les alertes gratuites
des sites reçues par mail. Le reste se cherche à la main sur les sites.
