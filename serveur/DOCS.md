# Gestion locative : serveur de données

Ce module garde les données de l'app de gestion locative (biens, locataires,
baux, paiements, paramètres du bailleur) et les partage entre tous les
appareils et utilisateurs. Pour un même élément, la modification la plus
récente gagne.

Il contient **deux bases complètement séparées** :

| Base | Adresse publique | Utilisée par |
| --- | --- | --- |
| PROD | `https://gestion-locative.<réseau>.ts.net` | l'app de tous les jours |
| TEST | `https://gestion-locative.<réseau>.ts.net:8443` | l'app de test (bandeau TEST) |

## Mise en route

1. Onglet **Configuration** : saisissez deux clés **différentes**, `cle_prod`
   et `cle_test` (20 caractères minimum : lettres, chiffres, tirets).
   Enregistrez.
2. Onglet **Info** : activez **Démarrage au boot** et **Chien de garde**, puis
   **Démarrer**. Ouvrez l'onglet **Journal**.
3. Au premier démarrage, un lien `https://login.tailscale.com/…` s'affiche.
   Ouvrez-le et connectez-vous avec votre compte Tailscale.
4. Si un lien pour **Funnel** s'affiche, ouvrez-le et acceptez, puis
   **redémarrez le module**.
5. Le journal affiche les deux adresses. Dans l'app (prod, puis test) :
   Paramètres › Synchronisation, vérifiez l'adresse, collez la clé
   correspondante, puis **Connecter**.

## Alertes d'annonces (facultatif)

Le module peut relever une boîte mail **dédiée** aux alertes immobilières et
ranger les mails dans l'app (Prospection › Annonces).

1. Créez une boîte mail réservée à cet usage (par exemple Gmail) et activez la
   validation en deux étapes.
2. Créez un **mot de passe d'application** (compte Google › Sécurité).
3. Onglet **Configuration** du module : `courrier_adresse`,
   `courrier_mot_de_passe`, et `courrier_base` (`test` pour essayer, puis
   `prod`). Enregistrez et redémarrez.
4. Sur chaque site, créez une alerte vers cette adresse.

La boîte est relevée toutes les 30 minutes (10 derniers jours, 20 mails à la
fois). Rien n'y est effacé ; un mail relevé y devient « lu ». Dans l'app, les
mails sont effacés après 90 jours. Aucun lien de mail n'est ouvert.

## Bon à savoir

- **Données** : stockées sur cette machine (`/data/pb_prod` et `/data/pb_test`),
  incluses dans les **sauvegardes de Home Assistant**.
- **Sécurité** : sans la clé, le serveur ne montre et n'accepte rien. La clé
  n'est pas dans le code de l'app (site public) : elle est saisie sur chaque
  appareil. Personne ne peut supprimer de données depuis l'app (une
  suppression est seulement un marquage). Seul le site celestindeal.github.io
  peut appeler le serveur depuis un navigateur.
- **Tableau de bord PocketBase** : `https://<adresse>/_/` (prod) et
  `https://<adresse>:8443/_/` (test). Créez tout de suite un compte
  administrateur sur chacun (lien affiché dans le journal), avec un mot de
  passe solide : les adresses sont publiques.
- **Le module se surveille seul** : toutes les 3 minutes, il teste ses deux
  adresses depuis Internet. Après 2 échecs, il recrée Funnel ; après 4, il
  s'arrête et le chien de garde le relance.
- **Si le module est arrêté**, l'app continue de fonctionner : chaque appareil
  garde ses changements et les envoie quand le serveur revient.
