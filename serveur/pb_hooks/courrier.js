// Décodage des mails d'alerte (fonctions pures, sans réseau ni base).
//
// Testé avec Node : `node tool/test_courrier.mjs`. Le moteur JavaScript de
// PocketBase n'a ni Buffer, ni TextDecoder, ni atob : tout est écrit ici.
"use strict";

const ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

/** Base64 -> chaîne « binaire » (un caractère par octet). */
function debase64(texte) {
  const propre = texte.replace(/[^A-Za-z0-9+/]/g, "");
  const morceaux = [];
  let tampon = 0, bits = 0, courant = "";
  for (let i = 0; i < propre.length; i++) {
    tampon = (tampon << 6) | ALPHABET.indexOf(propre[i]);
    bits += 6;
    if (bits >= 8) {
      bits -= 8;
      courant += String.fromCharCode((tampon >> bits) & 255);
      tampon &= (1 << bits) - 1;
      if (courant.length > 8000) {
        morceaux.push(courant);
        courant = "";
      }
    }
  }
  morceaux.push(courant);
  return morceaux.join("");
}

/** Quoted-printable -> chaîne « binaire ». */
function dequoted(texte) {
  return texte
    .replace(/=\r?\n/g, "")
    .replace(/=([0-9A-Fa-f]{2})/g, (_, h) => String.fromCharCode(parseInt(h, 16)));
}

/** Octets -> texte, selon le jeu de caractères annoncé. */
function decoder(octets, charset) {
  const nom = (charset || "utf-8").toLowerCase().replace(/["']/g, "");
  if (/8859|1252|latin/.test(nom)) {
    const cp1252 = "€\u0081‚ƒ„…†‡ˆ‰Š‹Œ\u008dŽ\u008f\u0090‘’“”•–—˜™š›œ\u009džŸ";
    return octets.replace(/[\x80-\x9f]/g, (c) => cp1252[c.charCodeAt(0) - 128]);
  }
  try {
    // Octets UTF-8 -> texte. Échoue si ce n'est pas de l'UTF-8.
    return decodeURIComponent(
      octets.replace(/[%\x80-\xff]/g, (c) => "%" + ("0" + c.charCodeAt(0).toString(16)).slice(-2)),
    );
  } catch (_) {
    return octets;
  }
}

/** « =?utf-8?Q?Nouvelle_annonce?= » -> « Nouvelle annonce ». */
function decoderEntete(valeur) {
  return decoder(
    valeur.replace(/\?=\s+=\?/g, "?==?"),
    "utf-8",
  ).replace(/=\?([^?]+)\?([BbQq])\?([^?]*)\?=/g, (_, charset, mode, contenu) =>
    decoder(
      mode.toUpperCase() === "B" ? debase64(contenu) : dequoted(contenu.replace(/_/g, " ")),
      charset,
    ),
  );
}

/** Sépare les en-têtes du corps. */
function separer(source) {
  const coupe = source.search(/\r?\n\r?\n/);
  const haut = coupe < 0 ? source : source.slice(0, coupe);
  const corps = coupe < 0 ? "" : source.slice(coupe).replace(/^\r?\n\r?\n/, "");
  const entetes = {};
  for (const ligne of haut.replace(/\r?\n[ \t]+/g, " ").split(/\r?\n/)) {
    const m = /^([\w-]+):\s*(.*)$/.exec(ligne);
    if (m && !(m[1].toLowerCase() in entetes)) entetes[m[1].toLowerCase()] = m[2];
  }
  return { entetes, corps };
}

/** Parties de texte d'un mail, dans l'ordre : [{ type, texte }]. */
function parties(source, profondeur) {
  const { entetes, corps } = separer(source);
  const type = entetes["content-type"] || "text/plain";
  const param = (nom) => {
    const m = new RegExp(nom + '\\s*=\\s*(?:"([^"]*)"|([^;\\s]+))', "i").exec(type);
    return m ? m[1] || m[2] : "";
  };
  if (/^multipart\//i.test(type) && param("boundary") && (profondeur || 0) < 8) {
    const morceaux = ("\n" + corps).split(new RegExp("\\r?\\n--" + param("boundary").replace(/[.*+?^${}()|[\]\\]/g, "\\$&")));
    const sortie = [];
    // Le premier morceau est un préambule, le dernier commence par « -- ».
    for (const m of morceaux.slice(1)) {
      if (m.startsWith("--")) break;
      sortie.push(...parties(m.replace(/^[ \t]*\r?\n/, ""), (profondeur || 0) + 1));
    }
    return sortie;
  }
  if (/^message\/rfc822/i.test(type)) return parties(corps, (profondeur || 0) + 1);
  if (!/^text\/(plain|html)/i.test(type)) return [];
  const codage = (entetes["content-transfer-encoding"] || "").trim().toLowerCase();
  const octets = codage === "base64" ? debase64(corps) : codage === "quoted-printable" ? dequoted(corps) : corps;
  return [{ type: /html/i.test(type) ? "html" : "plain", texte: decoder(octets, param("charset")) }];
}

const ENTITES = {
  nbsp: " ", amp: "&", lt: "<", gt: ">", quot: '"', apos: "'", euro: "€", eacute: "é", egrave: "è", ecirc: "ê",
  euml: "ë", agrave: "à", acirc: "â", ccedil: "ç", ocirc: "ô", icirc: "î", iuml: "ï", ugrave: "ù", ucirc: "û",
  Eacute: "É", Agrave: "À", sup2: "²", deg: "°", rsquo: "’", lsquo: "‘", laquo: "«", raquo: "»", hellip: "…",
  ndash: "–", mdash: "—", bull: "•", middot: "·", oelig: "œ", zwnj: "", zwj: "", shy: "",
};

function sansEntites(texte) {
  return texte.replace(/&(#x[0-9a-f]+|#\d+|\w+);/gi, (tout, nom) => {
    if (nom[0] === "#") {
      const n = /^#x/i.test(nom) ? parseInt(nom.slice(2), 16) : parseInt(nom.slice(1), 10);
      if (!(n > 0 && n < 0x110000)) return "";
      return n < 0x10000
        ? String.fromCharCode(n)
        : String.fromCharCode(0xd800 + ((n - 0x10000) >> 10), 0xdc00 + ((n - 0x10000) & 1023));
    }
    return nom in ENTITES ? ENTITES[nom] : tout;
  });
}

/**
 * HTML -> texte lisible. Un lien reste à sa place, sur la ligne qui suit son
 * texte (« → https://… ») : le futur lecteur de chaque site en a besoin.
 */
function htmlEnTexte(html) {
  return nettoyer(
    sansEntites(
      html
        .replace(/<!--[\s\S]*?-->/g, "")
        .replace(/<(style|script|head|title)\b[\s\S]*?<\/\1\s*>/gi, "")
        .replace(/\s+/g, " ")
        .replace(/<a\b[^>]*?\bhref\s*=\s*(?:"([^"]*)"|'([^']*)')[^>]*>([\s\S]*?)<\/a\s*>/gi, (_, d, s, contenu) => {
          const lien = (d || s || "").trim();
          return /^https?:/i.test(lien) ? contenu + "\n→ " + lien + "\n" : contenu;
        })
        .replace(/<(br|\/p|\/div|\/tr|\/table|\/li|\/h\d)\b[^>]*>/gi, "\n")
        .replace(/<\/t[dh]\s*>/gi, " ")
        .replace(/<[^>]*>/g, ""),
    ),
  );
}

function nettoyer(texte) {
  return texte
    .replace(/[\u200b-\u200f\u2060\ufeff\u034f\u00ad]/g, "")
    .replace(/[ \t\u00a0\r]+/g, " ")
    .split("\n")
    .map((l) => l.trim())
    .join("\n")
    .replace(/\n{3,}/g, "\n\n")
    .trim();
}

/** Mail complet (chaîne binaire) -> { from, subject, receivedAt, text }. */
function lireMail(source) {
  const { entetes } = separer(source);
  const trouvees = parties(source);
  const html = trouvees.filter((p) => p.type === "html").map((p) => htmlEnTexte(p.texte)).join("\n\n");
  const simple = trouvees.filter((p) => p.type === "plain").map((p) => nettoyer(p.texte)).join("\n\n");
  const date = new Date(entetes["date"] || "");
  return {
    from: decoderEntete(entetes["from"] || "").trim(),
    subject: decoderEntete(entetes["subject"] || "").trim(),
    receivedAt: isNaN(date.getTime()) ? null : date.toISOString(),
    text: (html || simple).slice(0, 300000),
  };
}

/** « * SEARCH 4 5 » -> [4, 5]. */
function uids(sortie) {
  const m = /^\* SEARCH([ \d]*)/im.exec(sortie);
  return m ? m[1].trim().split(/\s+/).filter(Boolean).map(Number) : [];
}

/** Validité des numéros : si elle change, les numéros repartent de zéro. */
function validite(sortie) {
  const m = /UIDVALIDITY (\d+)/i.exec(sortie);
  return m ? m[1] : null;
}

/** Date au format IMAP, `jours` jours avant `maintenant` : « 05-Jan-2027 ». */
function dateImap(maintenant, jours) {
  const d = new Date(maintenant.getTime() - jours * 86400000);
  const mois = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
  return ("0" + d.getUTCDate()).slice(-2) + "-" + mois[d.getUTCMonth()] + "-" + d.getUTCFullYear();
}

/** Empreinte hexadécimale (32 caractères au moins) -> identifiant de l'app. */
function uuid(empreinte) {
  const h = empreinte.toLowerCase();
  return [h.slice(0, 8), h.slice(8, 12), "5" + h.slice(13, 16), "a" + h.slice(17, 20), h.slice(20, 32)].join("-");
}

/** Identifiant d'enregistrement, comme `remoteId` dans l'app. */
function idServeur(prefixe, uid) {
  return prefixe + uid.replace(/-/g, "").slice(0, 15 - prefixe.length);
}

module.exports = { debase64, decoderEntete, htmlEnTexte, lireMail, uids, validite, dateImap, uuid, idServeur };
