# Import des états des lieux

Page `/patrimoine/import-etats-des-lieux` (bouton « Importer » de la fiche d'un
lot). Lit un ou plusieurs lots au format `etat-des-lieux-v1`, un objet JSON par
lot, produits par un assistant à partir des documents existants.

Champs : `format`, `lot` (`nom`, `immeuble`, `adresse`, `meuble`…), `pieces`
(`nom`, `elements`), `meubles` (`obligatoire` = nom de `MinimalFurniture`),
`cles`, `compteurs` (`numero`), `etats_des_lieux` (`type` entree/sortie, `date`,
`locataires`, `fait_a`, `observations`, `constats`), `a_verifier`. Chaque ligne a
un `id` unique dans le lot, repris par les constats (`etat` = nom de
`ItemCondition`, `valeur`, `note`). Exemple complet :
`test/import_etats_des_lieux_test.dart`.

Les fichiers réels contiennent des noms de locataires : `tests/reels/`, jamais
dans Git.
