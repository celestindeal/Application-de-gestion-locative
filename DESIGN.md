# DESIGN.md

Règles visuelles de l'application. Tout nouvel écran les suit ; en cas de
doute, copier un écran existant (l'Accueil et Immeubles & lots font référence).

**Ressenti** : calme, clair, léger, précis. Un outil ouvert tous les jours : le
contenu avant la décoration.

## Où c'est défini

Tout est dans `lib/core/ui/`, importé par `core/ui/ui.dart`. **Aucune couleur,
taille de texte, marge ni arrondi en dur dans un écran** : s'il manque une
valeur, l'ajouter au thème ou à un composant.

| Fichier | Contenu |
|---|---|
| `theme.dart` | `AppColors` (`context.colors`), textes (`context.text`), `AppSpace`, `AppSize`, `AppMotion`, `AppTheme` |
| `tokens.dart` | couleur de marque, largeurs de page, `context.isWide`, `context.hasColumns` |
| `app_icons.dart` | `AppIcons` : toutes les icônes |
| `page.dart` | structure des pages et sections |
| `rows.dart` | lignes, statuts, montants, menus, tableaux |
| `indicators.dart` | chiffres clés, progression, étapes, note |
| `form_fields.dart` | champs de formulaire |
| `widgets.dart` | états vides, chargement, titres, aides, messages, confirmations |

## Couleurs

- Fond blanc, barre latérale gris très clair, gris **neutres** (pas bleutés).
- Un seul accent (`accent`, #1F4E79) : action principale, onglet et rubrique
  courants, progression.
- `ok`, `warn`, `bad` (vert, orange, rouge) : **uniquement des statuts**, ou un
  chiffre qui signale un problème. Jamais pour décorer, ni pour distinguer des
  catégories ou des modules.
- Un statut a toujours un texte : `StatusText` (pastille + mot), jamais la
  couleur seule.
- Mode sombre : les mêmes noms de couleurs, valeurs dans `AppColors.dark`.

## Typographie

Police **Inter** (les PDF restent en Roboto).

| Usage | Style |
|---|---|
| Titre de page, 26 px semi-gras | posé par `PageScaffold` |
| Chiffre clé, 18 px semi-gras | `titleLarge`, posé par `MetricsLine` |
| Titre de section, 16 px semi-gras | `titleMedium`, posé par `AppSection` / `SectionTitle` |
| Nom d'une ligne, 14 px medium | `titleSmall` |
| Texte, 14 px | `bodyMedium` |
| Secondaire, 13 px gris | `bodySmall` |

Montants **alignés à droite**, en chiffres tabulaires (`AmountText`,
`AmountStack`, `AppCell` numérique, ou `AppTheme.tabular`).

## Espacement et conteneurs

- Multiples de 4 px, par `AppSpace` (4, 8, 12, 16, 24 ; 40 entre sections).
- Plus d'air **entre** les sections que **dans** les sections.
- **Pas de carte par défaut** : on sépare par l'espace ou un filet. `AppCard`
  est réservée aux objets qu'on déplace ou compare (kanban de prospection).
- Coins de 6 px, 8 px pour les menus et fenêtres. Ombres : menus et fenêtres
  seulement.

## Pages

- `PageScaffold` partout : titre, fil d'Ariane, actions discrètes, `primary`,
  onglets, contenu.
- **Une seule action pleine par écran** (`PrimaryAction` ou un `FilledButton`).
  Les autres : `OutlinedButton`, `TextButton`, icône ou menu `AppMenuButton`.
  Suppression et actions rares dans le menu « … » ou en icône discrète.
- Pas de bouton flottant. Formulaire : un seul « Enregistrer », dans l'en-tête
  fixe, pas de second en bas.
- Boutons et champs : 32 px à la souris, 44 px au doigt (fait par le thème).
- Ne pas répéter ailleurs les indicateurs de l'Accueil.
- Onglets en texte, sans icône.
- Écran vide : `EmptyState`, avec l'action qui permet de commencer.

## Listes et tableaux

- `AppListRow` pour une liste (titre, sous-titre, statut, montant), `AppRow`
  pour une ligne sur mesure, `AppDataTable` pour un tableau de chiffres.
- `AppSum` pour un total et les montants qui le composent : tout ce qui compte
  dans le total y figure, valeurs estimées comprises.
- Lignes denses, séparées par un filet, survol visible si on peut cliquer.
- Colonnes alignées d'une ligne à l'autre (`AppSize.statusColumn`,
  `AppSize.amountColumn`).
- Le kanban occupe toute la largeur de l'écran ; une colonne vide se réduit à
  son titre grisé et laisse la place aux colonnes remplies.

## Icônes et mouvement

- Une seule famille, **Lucide** en traits fins, par `AppIcons`, 16 px (20 px dans
  la barre du bas). Jamais `Icons.` ni émoji.
- Transitions de 150 ms (`AppMotion.fast`), pas d'onde Material.

## Largeurs

| Largeur | Comportement |
|---|---|
| < 900 px (iPhone) | barre du bas, sections et colonnes empilées |
| ≥ 900 px | barre latérale |
| ≥ 1200 px | sections côte à côte (`SideBySide`) |

Dans une page, la largeur **disponible** décide (`LayoutBuilder` avec
`AppSize.narrowContent` / `wideContent`), pas celle de l'écran.

## Interdits

`Card`, `FloatingActionButton`, `Icons.`, `Color(0x…)`, `Colors.` (sauf
`transparent`), `fontSize:` et `BorderRadius.circular(6)` dans un écran ;
couleur par module ; plusieurs boutons pleins côte à côte ; carte dans une carte.

## Vérifier

- `flutter test test/ecrans_test.dart` ouvre chaque écran à 375, 700, 950 et
  1440 px (débordements, cartes, boutons flottants) et cherche les valeurs en
  dur. **Ajouter toute nouvelle page à `_routes`**.
- `flutter run -d chrome --web-port 8080 -t tool/apercu_design.dart` : l'app
  avec des données fictives (`tool/demo_data.dart`), sans toucher à la vraie base.
- Regarder aussi l'écran en mode sombre et sur iPhone.
