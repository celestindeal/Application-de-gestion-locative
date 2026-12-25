/// <reference path="../pb_data/types.d.ts" />

// Relevé de la boîte mail dédiée aux alertes d'annonces.
//
// Toutes les 30 minutes : lecture en IMAP (curl), puis chaque nouveau mail est
// rangé dans la table « donnees » (type « courrier »), que l'app synchronise.
// Aucun lien n'est ouvert, aucun site d'annonces n'est contacté : seule la
// boîte mail l'est.
//
// L'adresse et le mot de passe d'application viennent de la configuration du
// module (fichier COURRIER_CONF écrit par run.sh, lisible par lui seul). Sans
// cette configuration, rien ne se passe.

cronAdd("courrier", "*/30 * * * *", () => {
  const conf = $os.getenv("COURRIER_CONF");
  if (!conf) return;
  const outils = require(`${__hooks}/courrier.js`);
  const serveur = $os.getenv("COURRIER_SERVEUR");
  const MAX = 20; // mails par relevé : la suite au relevé suivant
  const maintenant = new Date();

  // Chemins et adresse passent en variables : rien n'est collé dans la commande.
  const curl = (chemin, commande) =>
    toString(
      $os.cmd(
        "sh",
        "-c",
        'curl -sS --max-time 60 -K "$1" --url "$2" ${3:+-X "$3"} | base64 | tr -d "\\n"',
        "sh",
        conf,
        `${serveur}/${chemin}`,
        commande || "",
      ).output(),
    );
  const lire = (chemin, commande) => outils.debase64(curl(chemin, commande));

  const collection = $app.findCollectionByNameOrId("donnees");
  const trouver = (id) => {
    try {
      return $app.findRecordById("donnees", id);
    } catch (_) {
      return null;
    }
  };
  const ranger = (type, prefixe, uid, data) => {
    const id = outils.idServeur(prefixe, uid);
    let r = trouver(id);
    if (!r) {
      r = new Record(collection);
      r.set("id", id);
      r.set("type", type);
      r.set("uid", uid);
    }
    r.set("data", data);
    r.set("supprime", false);
    r.set("t", Date.now());
    r.set("appareil", "module");
    $app.save(r);
  };

  const ETAT = "00000000-0000-4000-8000-000000000005";
  const etat = (erreur, nouveaux) =>
    ranger("courrier_etat", "1i", ETAT, {
      id: ETAT,
      checkedAt: new Date().toISOString(),
      error: erreur,
      added: nouveaux,
    });

  try {
    const validite = outils.validite(lire("", "STATUS INBOX (UIDVALIDITY)"));
    if (!validite) throw new Error("La boîte mail ne répond pas : vérifiez l'adresse et le mot de passe d'application.");
    const numeros = outils.uids(lire("INBOX", `UID SEARCH SINCE ${outils.dateImap(maintenant, 10)}`));
    let ajoutes = 0;
    for (const n of numeros) {
      if (ajoutes >= MAX) break;
      const uid = outils.uuid($security.sha256(`courrier:${validite}:${n}`));
      if (trouver(outils.idServeur("1h", uid))) continue;
      const source = lire(`INBOX;UID=${n}`);
      // Coupure en route : ce mail sera repris au prochain relevé.
      if (!source) throw new Error(`Mail ${n} non reçu.`);
      const mail = outils.lireMail(source);
      ranger("courrier", "1h", uid, {
        id: uid,
        from: mail.from,
        subject: mail.subject,
        receivedAt: mail.receivedAt || new Date().toISOString(),
        text: mail.text,
        state: "nouveau",
      });
      ajoutes++;
    }
    etat("", ajoutes);
    if (ajoutes) console.log(`Courrier : ${ajoutes} mail(s) rangé(s).`);
  } catch (erreur) {
    console.log("Courrier : relevé impossible.", String(erreur));
    etat("Relevé impossible. Détail dans le journal du module.", 0);
  }
});

// Vie privée : un mail est effacé après 90 jours. La ligne vide qui reste
// propage l'effacement aux appareils.
cronAdd("courrier_purge", "15 3 * * *", () => {
  const limite = Date.now() - 90 * 86400000;
  const vieux = $app.findRecordsByFilter(
    "donnees",
    "type = 'courrier' && supprime = false && created < {:limite}",
    "created",
    500,
    0,
    { limite: new Date(limite).toISOString().replace("T", " ") },
  );
  for (const r of vieux) {
    r.set("data", null);
    r.set("supprime", true);
    r.set("t", Date.now());
    $app.save(r);
  }
});
