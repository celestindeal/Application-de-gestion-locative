# CLAUDE.md

Application Flutter **web uniquement** (PWA) de gestion de patrimoine immobilier
(SCI, immeubles, lots, location…), en français. Utilisateur : propriétaire
bailleur, usage personnel sur PC et iPhone (Safari).
Voir README.md, **DESIGN.md** (règles visuelles, à respecter pour tout écran),
**docs/REFONTE.md** pour l'architecture cible et la feuille de
route par phases (phase 0 « fondations » faite), et **docs/CYCLE_DE_VIE.md**
pour le parcours piste → projet → patrimoine et le modèle de données visé
(agenda, fiscalité, compta).

## Commandes

- `flutter analyze` — doit rester à 0 problème.
- `flutter test` — tests unitaires (VM, base Sembast en mémoire).
- `dart format lib test`
- `flutter run -d chrome --web-port 8080` — le port 8080 est déclaré comme origine
  OAuth chez Google ; ne pas en changer.
- `flutter build web` puis `dart run tool/serve.dart` — version compilée sur :8080.

## Environnements et processus de livraison (à respecter)

- **test** = branche `test` → https://celestindeal.github.io/Application-de-gestion-locative/test/
- **prod** = branche `main` → https://celestindeal.github.io/Application-de-gestion-locative/
- Chaque nouveau développement est commité sur `test` et poussé : l'utilisateur
  le valide sur l'URL de test. Ne jamais pousser directement sur `main`.
- Quand l'utilisateur valide, mettre en prod : `git checkout main`,
  `git merge --ff-only test`, `git push`, puis revenir sur `test`.
- Un push sur l'une ou l'autre branche republie les deux (workflow
  `.github/workflows/deploy.yml`) ; suivre le run avec `gh run list`.
- `--dart-define=APP_ENV=test` : base IndexedDB séparée (`gestion_locative_test`)
  et mention « TEST » (`lib/core/env.dart`). Les deux environnements partagent le
  domaine github.io, donc la même origine OAuth Google.

## Serveur de données (Raspberry Pi) — voir docs/SERVEUR.md

- Module Home Assistant `serveur/` (slug `gestion_locative`) : deux PocketBase
  séparés, PROD (port 443 public, `/data/pb_prod`) et TEST (port 8443,
  `/data/pb_test`), une clé chacun. Toute modification du module : augmenter
  `version` dans `serveur/config.yaml`.
- App : base locale + file d'attente (`lib/data/sync/`). Les repositories des
  providers sont des `SyncedRepository` : toute écriture passe par eux pour être
  envoyée. Le serveur stocke n'importe quel type : rien à y changer pour une
  nouvelle entité.
- La clé n'est jamais dans le code ni le build (site public) : saisie par
  appareil dans Paramètres › Synchronisation (`SyncConfig`, store `device`).

## Conventions

- Interface, messages, commentaires et noms de routes en **français**.
  Identifiants de code (classes, variables, clés JSON) en **anglais**.
- Montants toujours en **centimes (`int`)** ; affichage via `Money.format`,
  saisie via `Money.parse` (`lib/core/format.dart`).
- Dates de jour sérialisées en `yyyy-MM-dd` (`Dates.isoDate`), horodatages en ISO 8601.
- Chaque entité implémente `Entity` (`id` UUID v4 + `toJson`/`fromJson`). Le JSON est
  le futur format d'échange avec le serveur Raspberry Pi : ajouter des champs avec
  valeur par défaut dans `fromJson`, ne jamais renommer/supprimer une clé sans migration.
- **Modules** : `lib/modules/<module>/` (`models/`, `ui/`, `<module>_providers.dart`,
  `<module>_module.dart`). Le module se déclare (`AppModule` : entrée de
  navigation, routes, onglets de la fiche immeuble) et s'ajoute à `appModules`
  dans `lib/app/modules.dart` ; le routeur et la navigation en découlent.
  Onglets de la fiche immeuble triés par `BuildingTab.order` (Synthèse 0, Projet 5,
  Lots 10, Achat 20, Emprunts 30, Travaux 40, Location 50, Dépenses 55, Rentabilité 60) ;
  `?onglet=` = libellé en minuscules. Chaque onglet dit s'il apparaît pendant un
  projet (`inProject`) et/ou au patrimoine (`inPortfolio`, défaut), plus
  `visibleWhen`.
- Calculs financiers purs dans `lib/domain/finance/` (prêt, rentabilité,
  fiscalité, TRI), testés dans `test/finance_test.dart`. Jours calendaires :
  `DateUtils.addDaysToDate` / `DateTime(y, m, d + n)`, jamais `Duration(days:)`
  (décalage d'une heure au changement d'heure).
- Listes déroulantes de formulaire : `AppDropdown` (`core/ui/form_fields.dart`).
- Mise en page côte à côte : tester `MediaQuery.sizeOf(context).width >= 1200`
  (la barre latérale prend de la place) ; `context.isWide` (≥ 900) sert à la
  navigation et au tactile.
- **Nouvelle entité** : classe `Entity` + constante `EntityType` à côté de la
  classe (store, `SyncType(code, préfixe)`), ajoutée à `allEntityTypes`
  (`lib/modules/entities.dart`). Stockage, synchro et sauvegarde JSON sont alors
  automatiques. Préfixe serveur des nouveaux types : chiffre + lettre ; pris :
  `0a` à `0y` (voir `allEntityTypes`), `0z` (morceaux de fichiers), `1a` à
  `1j`, prochain libre `1k`.
  Ajouter un échantillon dans `test/patrimoine_test.dart` (aller-retour JSON).
  Ne jamais changer un store, un code ou un préfixe existant.
- Provider typé d'un repository : `final xRepositoryProvider = typedRepository(xType);`.
  Accès aux données uniquement via ces providers — jamais Sembast dans un écran.
- Patrimoine : `Company` (société, nom propre = `Company.personalId`) › `Building`
  (immeuble, avec étape du cycle de vie) › `Property` (= le **lot** ; nom de
  classe, store `properties` et code `bien` historiques conservés). Un lot sans
  immeuble est rangé automatiquement (`lot_migration.dart`, ids déterministes).
- **Projets** : une piste (`Opportunity`) a dès sa création son immeuble et ses
  lots, à l'étape `prospection`/`acquisition` = `Building.isProject` : hors
  patrimoine (filtré par `portfolioBuildingsProvider` / `scoped…`), société
  vide possible (`hasCompany`). Page `/prospection/projets/:id` (`ProjectPage`),
  la fiche `/patrimoine/:id` redirige si besoin ; liens via `buildingPath(b)`.
  Transitions dans `prospection/project_service.dart` (`ProjectStore` :
  `createProject`, `setStatus`, `acquire`, `deleteProject`, `migrate`) — ne pas
  sauvegarder une piste ou une étape d'immeuble à la main. Le suivi d'achat
  (`acquisition/`) n'est plus un module de navigation : son onglet *Achat* est
  déclaré par la prospection.
  Projet **abandonné** : rien n'est supprimé, mais ses données (simulations,
  emprunts, travaux, achat) sont masquées hors de sa fiche : lister via
  `activeSimulationsProvider`, `projectBuildingsProvider`,
  `abandonedBuildingIdsProvider` (`prospection_providers.dart`).
- **Annonces** (onglet *Annonces* de la prospection) : `Listing` est distincte
  de la piste ; « À visiter » crée la piste sans ressaisie
  (`ListingStore.promote`, `listing_service.dart`). L'application **n'appelle
  jamais un site d'annonces** : `PublicHttpClient` refuse tout hôte hors de
  `publicServiceHosts`, et `test/annonces_test.dart` contrôle les imports de
  `package:http`. Une valeur inconnue vaut null (ou vide), jamais 0 ; l'origine
  de chaque valeur est dans `Listing.origins`, et un import ne remplace une
  saisie que si l'utilisateur coche (`logic/listing_import.dart`, format
  `annonce-v1`). Téléphones et e-mails retirés du texte (`withoutContacts`).
  Zone : `logic/zone.dart`, calcul pur sur `TravelTable` (temps de l'IGN,
  calculés une fois par point de départ) ; bouger le curseur ne fait aucun appel
  réseau. Une annonce est enregistrée d'abord, située ensuite : une panne note
  « à refaire ». Point de départ et communes : `ProspectSettings`, sans valeur
  personnelle dans le code (fichier d'import dans `tests/reels/`).
- **Étude d'une annonce** : `logic/listing_reader.dart` lit le texte par
  mots-clés (dictionnaire `listing_catalog.dart`, modifiable :
  `StudySettings.dictionary`), à chaque enregistrement (`ListingStore.save`) ;
  il ne remplit que l'inconnu et ne remet jamais un élément retiré
  (`removedFindings`). `logic/study.dart` (`ListingAnalysis`) calcule tout à la
  volée : scénarios A/B/C, prix maximum, score, avis. Seuls les choix de
  l'utilisateur sont enregistrés (`Listing.study`) ; « Figer » y copie les
  hypothèses. Une donnée manquante sort du score, elle ne vaut pas 0.
  Formules : `domain/finance/quick_study.dart` (`test/etude_annonce_test.dart`).
  Réglages : `StudyParam` (une ligne par réglage, l'écran en découle). L'avis de
  l'outil ne change jamais l'étape choisie. Loyers ANIL : `OpenDataService`
  (API tabulaire de data.gouv.fr), identifiants à renouveler chaque année,
  mention `PublicRents.credit` obligatoire.
- **Doublons et mails d'alerte** : `logic/listing_merge.dart` propose, ne
  réunit jamais seul (`maybeSame`, `mergeListings`). Les mails arrivent par le
  module du serveur (`serveur/pb_hooks/courrier.pb.js`, IMAP par `curl` toutes
  les 30 min, décodage dans `courrier.js`, sans dépendance : test
  `node tool/test_courrier.mjs`) sous le type `courrier`. `MailImporter`
  (lancé par `app.dart` après une synchronisation réussie) en fait des annonces
  avec `logic/mail_reader.dart` : lecteurs Leboncoin et Jinka, écrits d'après de
  vrais mails (`tests/reels/mails`, hors Git), jamais devinés. Au moindre doute
  l'annonce n'est pas lue ; un mail incomplet ou d'un autre site reste « à
  lire » (`ReceivedMail.others`, `MailPage`). Lecteur modifié : augmenter
  `mailReaderVersion`. Même numéro d'annonce = même fiche, une saisie n'est
  jamais remplacée. Tests : `test/mails_annonces_test.dart`.
  Partage depuis un téléphone : `…/?texte=` (`web/index.html`).
- **Ventes réelles** (DVF) : `MarketSales`, une fiche par commune, relue tous
  les six mois (`ListingStore.loadMarket`). `logic/market.dart` (Dart pur,
  `test/marche_test.dart`) : `groupSales` regroupe les lignes par mutation et ne
  garde que les ventes d'un seul logement ; `marketFor` élargit dans un ordre
  fixe et dit toujours ce qui a été élargi. Trop peu de ventes : pas de repère,
  jamais une estimation.
- **Urbanisme et risques** : `Listing.checks` (zone du PLU par l'IGN, risques
  par Géorisques, `LandService`), valables pour un lieu (`checksKey`) et refaits
  après six mois ou à la demande (`ListingStore.checkPlace`). `logic/urban.dart`
  (Dart pur, `test/urbanisme_test.dart`) lit le zonage : le rouge vient
  **seulement** d'une `CommuneRule` « confirmée par écrit », jamais d'une
  déduction ; position approximative = toutes les zones possibles, sans
  choisir. Règles par commune : `StudySettings.rules`, saisies ou importées,
  aucune dans le code. Dates limites du DPE : `domain/dpe_rules.dart`, commune
  avec le bail.
- **Préparer, comparer, apprendre** (annonces) : `logic/visit_prep.dart`
  (questions à l'agent tirées des trous de la fiche, dossier Drive proposé,
  résumé de l'étude rangé dans le carnet à la création de la piste),
  `logic/listing_compare.dart` (deux à quatre annonces ; refus par mois). Dart
  pur, `test/preparation_visite_test.dart`.
- **Analyse d'un projet** : `ProjectNote` (carnet : note, appel, idée, à faire ;
  photos et PDF dans `FileStore`), saisies sur la page de la piste (onglet
  *Projet*, `NotesView(building:)`, à côté de l'étude), et `VisitSheet` (grille de visite, id =
  immeuble, points dans `prospection/logic/visit_catalog.dart`, clés stables).
  Un projet a plusieurs scénarios (`Simulation`) ; le retenu est
  `Opportunity.mainSimulationId`, toujours premier de
  `simulationsOfBuildingProvider` : ne pas trier les scénarios ailleurs.
  Comparaison : `logic/comparison.dart` ; prix maximum et « et si » :
  `domain/finance/analysis.dart` (Dart pur, `test/analyse_test.dart`).
- **Chiffrage des travaux** : un `WorkTask` mesuré = quantité × prix unitaire
  (`measuredCents`), aléas = `WorkProject.contingencyPct`, total =
  `WorkProject.plannedCents`. `travaux/works_catalog.dart` donne des
  fourchettes TTC **indicatives**, toujours affichées comme telles. Un scénario
  qui reprend un chiffrage garde l'id des chantiers (`workProjectIds`) ; un
  montant devenu périmé est signalé, jamais changé tout seul.
- **Dépenses** (`lib/modules/depenses/`) : `Expense` est la seule source des
  charges et des factures (les devis restent des `WorkExpense`). Les anciens
  écrans lisent des **vues** : `chargesProvider` et `workExpensesProvider`
  (`logic/expense_views.dart`) mêlent dépenses et anciens éléments pas encore
  repris (`stored…Provider`). Toute création passe par `/depenses/nouvelle`
  (`expenseFormUrl`). Reprise lancée par l'utilisateur
  (`expense_migration.dart` : rapport avant/après, retour arrière, originaux
  conservés) ; une dépense reprise ou importée s'annule, ne se supprime pas.
  **Récurrentes** : `RecurringExpense.automatic` s'enregistre seule à chaque
  échéance (`RecurringService`, lancé par `app.dart` après une synchronisation
  réussie, jamais hors ligne). Id fixe et une échéance par mois au plus ; ce qui
  ressemble à une saisie manuelle ou tombe dans un exercice clos attend un avis
  (`dueOccurrences`). Pas pour un crédit : voir `LoanOperation`.
  Seuils fiscaux : table datée `domain/compta/fiscal_rules.dart`, jamais en dur.
  Une règle fiscale non prévue bloque avec un message, on ne l'invente pas.
- **Comptabilité** (`lib/modules/comptabilite/`) : le **brouillard** n'est jamais
  stocké, il est recalculé depuis les sources par `buildLedger`
  (`logic/ledger_build.dart`, Dart pur : dépenses, loyers, dépôts, emprunts,
  soldes de départ). Seules les écritures **validées** sont stockées
  (`JournalEntry`, type `ecriture`, `appendOnly` : ni modification ni
  suppression ; `check` refuse une écriture déséquilibrée à l'enregistrement).
  Valider et annuler passent par `LedgerService` et exigent le serveur : le
  numéro donne un identifiant fixe (`slotId`) que le serveur ne crée qu'une
  fois, donc numérotation continue même à deux appareils. On corrige par
  contre-passation. Un cas non couvert devient un `LedgerIssue` (onglet
  *À traiter*), jamais une écriture supposée ; l'app propose, l'utilisateur
  décide. Plan de comptes : `domain/compta/accounts.dart`. Réglages et soldes de
  départ : `AccountingBook` (id = société). Une dépense qui règle une dette de
  départ porte `Expense.openingLineId`.
- **Immobilisations et clôture** : `FixedAsset` (composant, durée, dépenses
  d'origine ou solde de départ repris) ; plan calculé par `DepreciationPlan`
  (`domain/compta/depreciation.dart` : différence de deux cumuls, année de
  360 jours, dernière annuité à zéro). Les dépenses immobilisées attendent leur
  **mise en service** (`logic/commissioning.dart`). `FiscalClosing` (un par
  entité et par exercice) ne garde que les choix de l'utilisateur ; dotations,
  régularisations, reprises et à-nouveaux sont recalculés
  (`logic/closing_build.dart`, partie de `ledger_build.dart`), les contrôles
  sont dans `closing_checks.dart`. Un exercice est **clos** par une écriture
  sans ligne `EntryOrigin.cloture` qui prend le dernier numéro
  (`LedgerService.close`) : jamais de réouverture, une correction est datée de
  l'exercice ouvert. Une règle fiscale `enAttente` interdit la clôture.
- **Résultat fiscal LMNP** : calcul pur `domain/compta/lmnp_tax.dart`
  (`computeLmnp`), alimenté par `logic/fiscal_build.dart` (`fiscalYears` : chaque
  année part des reports de la précédente, reports de départ et foyer dans
  `AccountingBook`, choix de l'année dans `FiscalClosing`). Distinct du résultat
  comptable : aucun plafond fiscal ne touche une écriture. La clôture le fige
  dans `JournalEntry.data['lmnp']`. La part d'amortissement refusée se répartit
  entre les biens selon BOI-BIC-AMT-20-40-10-20 § 100. Cession, LMP : bloqués.
  Règles annoncées (2027) : simulées via `FiscalRules.find`, clôture refusée.
  `LedgerSources.forecastUntil` ajoute les amortissements d'une année dont la
  clôture n'est pas commencée (estimation).
- **SCI à l'IS** : calcul pur `domain/compta/is_tax.dart` (`computeIs`, seuil au
  prorata, déficits sans limite de durée), alimenté par `logic/sci_build.dart`
  (`LedgerBuild.sciYears`), qui produit aussi en fin d'exercice la CRL
  (635800/447000), les intérêts des comptes d'associés et l'impôt
  (695000/444000) ; payer l'IS ou la CRL solde la dette, ce n'est pas une charge.
  Associés, capital versé et exonérations de CRL dans `AccountingBook` ; taux,
  ajustements et décision de l'assemblée (`ResultAllocation`) dans
  `FiscalClosing`. L'affectation est une écriture datée de l'assemblée, exigée
  avant de clore l'exercice suivant, refusée au-delà du distribuable. Figé dans
  `JournalEntry.data['is']`. Procès-verbal : `minutes_text.dart`. Écran :
  `ui/sci_tabs.dart`. Une règle ne s'affiche que pour son régime
  (`FiscalRules.concerns`).
- **Liasse et dossier annuel** : cases par millésime dans
  `domain/compta/tax_forms.dart` (à revérifier chaque année sur les formulaires
  officiels ; clé stable, seul le code change), remplies par
  `logic/tax_return.dart` (un compte sans case est signalé). FEC : `fec.dart`.
  États PDF, tableurs et ZIP : `annual_report.dart`. Écran
  `/comptabilite/:id/fiscal?annee=&onglet=`.
- **Relevés bancaires** : `BankLine` (id fixe par compte, jour, montant et
  rang), importées d'un CSV ou OFX (`logic/bank_import.dart`), rapprochées des
  saisies par `logic/bank_match.dart`. Une ligne ne crée **jamais** d'écriture :
  elle porte seulement des liens (`BankLink`), et l'utilisateur confirme. Dans
  le doute, rien n'est proposé. Compte personnel (108000) : par défaut, seules
  les lignes reconnues sont gardées. Écrans `/comptabilite/:id/releve` (et
  `/import`).
- **Simulations** (`logic/simulate.dart`, onglet *Simulation* de la page
  fiscale) : les hypothèses s'ajoutent à une copie des sources, puis tout passe
  par `buildLedger` ; aucun calcul fiscal à part, rien n'est enregistré.
- **Lecture des tickets** : `web/lecture.js` (Tesseract, PDF.js) lit le document
  dans le navigateur, appelé par `FileIO.readText` ; outils pris sur jsDelivr,
  version figée et empreinte SHA-256 contrôlée (changer l'une impose l'autre).
  `depenses/logic/receipt_text.dart` en tire des propositions qui n'écrasent
  jamais une saisie.
- **Échéances réelles** des prêts : `LoanOperation` (une par prêt et par mois,
  id fixe `monthId`) ; la compta n'utilise qu'elles, jamais le tableau
  théorique (`Loan.expected`, celui de la banque s'il est collé).
- **Justificatifs** : `FileStore` (`lib/data/files/`, base IndexedDB à part),
  envoyés par morceaux au serveur après la synchro (type `fichier`, jamais
  relu par la synchro). La sauvegarde JSON ne contient pas les fichiers.
- **Données réelles** (journaux, FEC, spécifications) : `tests/reels/`, ignoré
  par Git, le dépôt est public. Tests : `flutter test tests/reels`.
- Périmètre : `scopeProvider` (société choisie dans la navigation) ; utiliser les
  providers `scoped…` pour les listes et chiffres.
- **UI : suivre DESIGN.md** (règles visuelles, composants, interdits), à lire
  avant de créer ou modifier un écran. Composants dans `lib/core/ui/`
  (`import '…/core/ui/ui.dart'`), thème unique `theme.dart`, aucune valeur en dur
  dans un écran. Toute nouvelle page s'ajoute à `routes` de
  `test/commun/ecrans.dart`. Aperçu avec données fictives : `tool/apercu_design.dart`.
- État : Riverpod 3 (`Provider`, `StreamProvider`, `Notifier`, `ConsumerWidget`). Pas de codegen.
- Navigation : go_router, `StatefulShellRoute` (une branche par module). Barre
  latérale à rubriques ≥ 900 px, barre du bas + « Plus » sur iPhone. Les
  anciennes adresses (`/biens`, `/locataires`, `/quittances`) sont redirigées.
- Code dépendant du navigateur (`package:web`, `dart:js_interop`) uniquement derrière
  un import conditionnel (`*_stub.dart` / `*_web.dart`) pour que `flutter test` tourne
  sur la VM.
- Après tout `await`, vérifier `context.mounted` avant d'utiliser le `BuildContext`.

## Pièges connus

- **Popups bloquées** (fenêtre Google, nouvel onglet PDF) : elles doivent être ouvertes
  pendant le clic. Ne rien `await` de lent avant `GmailService.accessToken` (passer les
  paramètres déjà en mémoire via `current:`) ni avant `FileIO.openInNewTab`.
- **PDF** : les polices standard (Helvetica) n'ont pas le symbole €. On embarque Roboto
  (`assets/fonts/`, licence Apache 2.0) chargée via `rootBundle`.
- Quittance vs reçu : paiement partiel ⇒ « reçu », jamais « quittance » (loi 89-462, art. 21).
- **Contrat de bail** (`lib/modules/location/lease_document/`) : suit le contrat
  type officiel (décret 2015-587, annexes 1 vide / 2 meublé, version dans
  `LeaseRules.contractTypeVersion`, imprimée en pied de page). `lease_check.dart`
  contrôle tout (⛔ bloque la génération, ⚠️ avertit) ; `lease_text.dart` produit
  un `DocFile` rendu en PDF et RTF (`doc_model.dart`). Ne jamais laisser un champ
  obligatoire vide (bloquer, ou « Néant ») ; clause résolutoire recopiée mot pour
  mot. Rubriques où le contrat type admet « Néant » : proposé dans les
  formulaires, imprimé si vide avec un simple avertissement
  (`LeaseDocData.neantDefaults`) ; bâtiment, escalier, étage, porte
  facultatifs (omis si vides). Le formulaire des clauses propose des valeurs
  (paiement, signature, IRL, bail précédent du lot : `previousLease`). Données : `Property.leaseInfo`, `Building.leaseInfo`, `Lease.contract`.
  Notice d'information (arrêté du 29 mai 2015) : texte officiel non modifié
  dans `assets/lease/notice_information.txt` (balisage en tête du fichier),
  jointe à la fin du bail ; sans elle, génération bloquée. L'inventaire du
  mobilier n'est pas imprimé avec le bail (voir États des lieux) : le bail y
  renvoie, et le contrôle de la liste minimale lit
  `LeaseDocData.minimalFurniturePresent`. Trimestre IRL : `irl.dart`.
  Baux de test : `LEASE_SAMPLES_DIR=tests/baux flutter test test/lease_contract_test.dart`.
- **États des lieux** (`lib/modules/location/inspection/`) : document séparé du
  bail (décret 2016-382). `InspectionList` (id = lot, page `/lots/:id/controle`)
  = pièces, éléments, clés, compteurs, gardés d'un locataire à l'autre ; les
  meubles restent dans `Property.leaseInfo.furniture`, saisis sur la même page.
  `Inspection` (une entrée et une sortie par bail, `idFor`) = copie de la liste
  avec les états constatés, page `…/bail/:leaseId/etat-des-lieux?type=` ; la
  reprise d'une liste modifiée est demandée par l'utilisateur, jamais
  automatique. La sortie reprend les lignes de l'entrée (`InspectionItem.key`)
  pour comparer. Texte : `inspection_text.dart` (état vide = lettres à entourer
  à la main). Import de documents existants : `inspection_import.dart`, format
  dans docs/IMPORT_ETATS_DES_LIEUX.md. Exemples : `INSPECTION_SAMPLES_DIR=<dossier> flutter test
  test/etat_des_lieux_test.dart`.
- **Dossiers de présentation PDF** (`lib/modules/dossiers/`) : société,
  immeuble, projet (dossier de financement). Contenu en Dart pur
  (`report_text.dart`, testé dans `test/dossiers_test.dart`), rendu par
  `report_pdf.dart`, bouton `ReportExportButton`. Ni notes personnelles ni noms
  de locataires. Exemples à relire (et `sauvegarde.json` à restaurer dans
  l'app) : `REPORT_SAMPLES_DIR=<dossier> flutter test test/dossiers_test.dart`.
  Roboto n'a pas l'espace U+202F de `Money.format` : dans un mot, elle
  s'affiche en carré (voir `reportWords`).
- **Offre d'achat** (`lib/modules/prospection/offer/`, page
  `/prospection/projets/:id/offre`) : termes embarqués dans `Opportunity.offer`
  (`PurchaseOffer`, pas une entité), enregistrés par `ProjectStore.recordOffer`
  (prix de l'offre, passage à « Offre »). Texte en Dart pur (`offer_text.dart`,
  `DocFile` du bail : PDF et RTF), testé dans `test/offre_test.dart` ; exemple :
  `OFFER_SAMPLES_DIR=<dossier> flutter test test/offre_test.dart`. Montants en
  lettres : `NumberWords` (`core/number_words.dart`). `Money.format` contient
  U+202F (absente de Roboto, carré dans un PDF) : `renderPdf` (bail, offre)
  la remplace par U+00A0 (`pdfSafeBlock`), les quittances passent par
  `pdfMoney` / `pdfText` (`receipt_pdf.dart`). Tout nouveau texte de PDF
  rendu en Roboto doit passer par l'un d'eux.
- Sauvegarde JSON (`BackupService`, format v2) : générée depuis `allEntityTypes`,
  le format v1 reste lisible. Rien à faire par entité, sauf la déclarer.
- Bailleur (quittances, baux) : le propriétaire de l'immeuble. Une société est
  signée par son gérant ; en nom propre, c'est la personne de la fiche
  « Nom propre » (`Company.personalId`, nom dans `managerName`, voir
  `Company.landlordName`). Les Paramètres ne portent plus l'identité du
  bailleur (seulement Gmail) ; l'ancienne y est déplacée une fois
  (`landlord_migration.dart`). `ReceiptIssuer.resolve`.
- Le projet est dans un dossier Google Drive : `build/` et `.dart_tool/` y sont
  synchronisés (lent). Ne pas s'inquiéter de fichiers verrouillés pendant un build.
