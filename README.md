# Gestion locative

Application web (Flutter) de gestion locative, utilisable sur ordinateur et sur iPhone
sans passer par les stores (application web installable / PWA).

**Version actuelle** : sociétés (SCI, nom propre), immeubles et lots, locataires et
baux, puis, en un clic sur « Paiement reçu », enregistrer le loyer du mois et envoyer
automatiquement la quittance PDF (au nom de la société propriétaire) depuis son
propre compte Gmail. Prochaines étapes : prospection et rentabilité, acquisition,
travaux, comptabilité (voir [docs/REFONTE.md](docs/REFONTE.md)).

## Version en ligne

| Environnement | Branche | Adresse |
| --- | --- | --- |
| **Prod** (usage quotidien) | `main` | <https://celestindeal.github.io/Application-de-gestion-locative/> |
| **Test** (validation des nouveautés) | `test` | <https://celestindeal.github.io/Application-de-gestion-locative/test/> |

Chaque nouveauté est d'abord déployée en **test** (mention « TEST », données
séparées de la prod). Une fois validée, la branche `test` est fusionnée dans `main`
et part en prod. Publication automatique par GitHub Actions
(`.github/workflows/deploy.yml`). Le code est public, mais **aucune donnée** n'est
sur GitHub : biens, locataires et quittances restent dans le navigateur de chaque
appareil.

## Démarrer en local

Prérequis : [Flutter](https://docs.flutter.dev/get-started/install) (stable).

```bash
flutter pub get
```

**Développement** (rechargement à chaud, dans Chrome) — garder le port 8080, c'est celui
déclaré chez Google pour Gmail :

```bash
flutter run -d chrome --web-port 8080
```

**Version compilée** (plus rapide) :

```bash
flutter build web
```

```bash
dart run tool/serve.dart
```

puis ouvrir <http://localhost:8080>.

Première utilisation : suivre le guide « Pour bien démarrer » de l'accueil, et
[configurer Gmail](docs/CONFIGURATION_GMAIL.md) (une seule fois, gratuit).

## Utilisation

1. **Paramètres** : nom et adresse du bailleur (en-tête des quittances), Gmail.
2. **Sociétés** (facultatif) : vos SCI, avec leur gérant (signataire des quittances).
   Sans société, le patrimoine est « en nom propre ».
3. **Immeubles & lots** → *Ajouter un immeuble* → onglet *Lots* → *Ajouter un lot* →
   sur la fiche du lot, *Nouveau bail* (locataire(s), loyer hors charges, provision
   pour charges, date de début). Une maison seule = un immeuble à un lot.
4. **Accueil** (ou **Location › Loyers**) : chaque mois, cliquez **Paiement reçu** → la quittance part par mail.
   - L'icône ⚙ à côté permet de saisir un autre montant ou une autre date. Un montant
     inférieur au dû génère un **reçu de paiement partiel** (et non une quittance,
     conformément à la loi du 6 juillet 1989).
   - Le menu ⋮ d'un loyer payé permet de voir, télécharger, renvoyer la quittance ou
     annuler le paiement.
5. **Location › Quittances** : historique complet, groupé par année. Le sélecteur de
   société (barre latérale, ou « Plus » sur iPhone) filtre tous les écrans.

**Tâches et notes** : tout ce qu'il reste à faire, écrit par vous ou déduit par
l'app (loyers en retard, lots à relouer, chantiers, achats, factures), et toutes
les notes. On en ajoute depuis cet onglet ou depuis chaque fiche : piste,
immeuble, lot, locataire, chantier, emprunt, société, contact.

Projets (de la recherche à la mise en location) :

6. **Prospection** : recherches (objectif, secteur, budget, rendement visé) et
   pistes en tableau Kanban (glisser une carte d'une étape à l'autre ; appui long
   sur iPhone). **Chaque piste est un projet** : un immeuble et ses lots sont
   créés dès la saisie, hors patrimoine. La page du projet regroupe :
   *Projet* (avancement, **notes** avec photos, appels et choses à faire, grille
   de visite, résumé de l'étude, annonce), *Lots*, *Achat* (jalons de l'offre à
   l'acte, échéances calculées depuis le compromis, prix, frais, intervenants),
   *Emprunts*, *Travaux* envisagés (**chiffrage** poste par poste, planning,
   devis) et *Rentabilité* (plusieurs scénarios **comparés**, prix maximum à
   offrir, effet d'un changement d'hypothèse, **simulateur** : rendements,
   cash-flow avant/après impôt, TRI). Les projets se comparent entre eux dans
   Prospection › *Comparer*.
7. **Passer en acquis** (bouton du projet, colonne « Acquis » du Kanban ou jalon
   « Acte signé ») : choix de la société, date d'acte, prix et frais. L'immeuble
   rejoint le patrimoine avec tout ce qui a été saisi, ses travaux apparaissent
   dans **Travaux** (planning recalé sur l'acte si besoin). Détails :
   [docs/CYCLE_DE_VIE.md](docs/CYCLE_DE_VIE.md).
8. **Emprunts** : prêts réels, capital restant dû, tableau d'amortissement.
9. **Travaux** : chantiers avec planning (Gantt sur ordinateur), devis et factures
   (accepter, facturer, payer) et budget prévu / engagé / payé par corps de métier.
10. **Annuaire** : artisans, notaire, banque, courtier… (appel et e-mail en un clic).
11. Onglet *Rentabilité* de l'immeuble : simulation (prévu) comparée au réel.

## Données

Chaque appareil garde ses données dans le navigateur (l'app marche sans
réseau), et les **partage via le serveur de la Raspberry Pi** une fois relié
(*Paramètres › Synchronisation*, avec la clé de la base). Prod et test ont
**deux bases séparées** sur le serveur. Installation, fonctionnement et
entretien : [docs/SERVEUR.md](docs/SERVEUR.md).

**Paramètres → Exporter une sauvegarde** reste disponible (fichier JSON), en
plus des sauvegardes automatiques du serveur (docs/SERVEUR.md § 5).

## Utiliser l'application sur iPhone

L'iPhone doit accéder à l'application via une adresse **HTTPS** (exigence de Google
pour la connexion Gmail et de Safari pour l'installation). La version GitHub Pages
ci-dessus convient. Autres options :

| Option | Coût | Remarques |
| --- | --- | --- |
| Raspberry Pi (Caddy + nom de domaine ou Tailscale) | Gratuit | Cible finale, accueillera aussi la base partagée |
| Cloudflare Pages / Netlify / Firebase Hosting | Gratuit | Hébergement de `build/web`, dépôt privé possible |
| GitHub Pages | Gratuit | Nécessite un dépôt public (le code ne contient aucune donnée personnelle) |

Ensuite, dans Safari : **Partager → Sur l'écran d'accueil**. L'application s'ouvre en
plein écran comme une app native. Ne pas oublier d'ajouter l'adresse HTTPS aux
« Origines JavaScript autorisées » côté Google.

## Architecture

L'application évolue vers l'outil de gestion complet d'une SCI (recherche de
biens, achat, travaux, location, comptabilité, vie sociale). Conception et feuille
de route : [docs/REFONTE.md](docs/REFONTE.md).

```
lib/
  main.dart              Démarrage : base locale, SDK Google, ProviderScope
  app/                   Thème, routeur, navigation, registre des modules (modules.dart)
  core/                  Formats (€, %, dates), accès fichiers web
  domain/finance/        Calculs purs : prêt, rentabilité, fiscalité, TRI
    ui/                  Système de design (voir DESIGN.md) : thème, pages, lignes, champs
  data/                  Repository<T>, EntityType, Sembast, synchronisation, sauvegarde
  services/              Gmail (OAuth navigateur + API REST), construction MIME
  modules/
    entities.dart        Liste de toutes les entités (stockage + synchro + sauvegarde)
    accueil/             Tableau de bord
    taches/              Tâches et notes de toute l'application
    prospection/         Recherches, pistes (Kanban), simulateur de rentabilité
    acquisition/         Suivi de l'achat (jalons, prix, intervenants)
    travaux/             Chantiers, planning, devis et factures, budget
    financement/         Emprunts et tableaux d'amortissement
    annuaire/            Contacts professionnels
    societes/            Sociétés (SCI, nom propre), périmètre affiché
    patrimoine/          Immeubles, lots, fiche immeuble à onglets
    location/            Loyers, locataires, baux, quittances
    parametres/          Bailleur, Gmail, synchronisation, sauvegarde
test/                    Tests unitaires (montants, baux, quittances, synchro, registre, migration)
tool/serve.dart          Petit serveur statique pour build/web
```

Choix structurants :

- **Modules déclarés** : chaque module fournit son entrée de navigation, ses routes
  et ses onglets de fiche immeuble ; ajouter un module ne touche pas aux autres.
- **Entités déclarées** (`EntityType`) : une entité ajoutée à `modules/entities.dart`
  est stockée, synchronisée et sauvegardée sans autre code.
- **Société › Immeuble › Lot** : les anciens « biens » sont devenus des lots, rangés
  automatiquement dans un immeuble en nom propre.
- **Montants en centimes (int)**, **modèles JSON** à identifiants UUID, stables et
  rétro-compatibles.
