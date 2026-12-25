// Vérifie le relevé des mails du module (serveur/pb_hooks/courrier.js) :
// décodage, puis les commandes curl contre un faux serveur IMAP local.
// Lancer : node tool/test_courrier.mjs
import assert from "node:assert/strict";
import { execFile } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import net from "node:net";
import os from "node:os";
import path from "node:path";

const require = createRequire(import.meta.url);
const m = { exports: {} };
// Chargé comme le ferait PocketBase, sans les outils propres à Node.
const code = require("node:fs").readFileSync(new URL("../serveur/pb_hooks/courrier.js", import.meta.url), "utf8");
new Function("module", "Buffer", "TextDecoder", "atob", code)(m, undefined, undefined, undefined);
const o = m.exports;

const html = "<html><head><style>p{color:red}</style></head><body><p>Maison 70&nbsp;m&sup2; &agrave; r&eacute;nover</p>"
  + '<a href="https://www.example.com/annonce/1?a=1&amp;b=2"><b>120 000 &#8364;</b></a><div>Suite é</div></body></html>';
const mail = [
  "From: =?UTF-8?B?" + Buffer.from("Alertes Île").toString("base64") + "?= <alerte@example.com>",
  "Subject: =?utf-8?Q?Nouvelle_annonce_=C3=A0?=",
  " =?utf-8?Q?_voir?=",
  "Date: Fri, 25 Dec 2026 10:00:00 +0100",
  'Content-Type: multipart/alternative; boundary="--lim=ite.1"',
  "",
  "préambule",
  "----lim=ite.1",
  "Content-Type: text/plain; charset=iso-8859-1",
  "Content-Transfer-Encoding: quoted-printable",
  "",
  "Texte =E0 lire =80",
  "----lim=ite.1",
  "Content-Type: text/html; charset=UTF-8",
  "Content-Transfer-Encoding: base64",
  "",
  Buffer.from(html).toString("base64").replace(/(.{60})/g, "$1\r\n"),
  "----lim=ite.1--",
  "",
].join("\r\n");
const binaire = Buffer.from(mail, "utf8").toString("latin1");

const lu = o.lireMail(binaire);
assert.equal(lu.from, "Alertes Île <alerte@example.com>");
assert.equal(lu.subject, "Nouvelle annonce à voir");
assert.equal(lu.receivedAt, "2026-12-25T09:00:00.000Z");
assert.equal(lu.text, "Maison 70 m² à rénover\n120 000 €\n→ https://www.example.com/annonce/1?a=1&b=2\nSuite é");
const simple = o.lireMail("From: a@b.fr\n\nBonjour 100 % é".replace("é", "\xe9"));
assert.equal(simple.text, "Bonjour 100 % é");
assert.equal(simple.receivedAt, null);
assert.equal(o.lireMail("Content-Type: text/plain; charset=windows-1252\n\n10 \x80").text, "10 €");
assert.deepEqual(o.uids("* SEARCH 4 5\r\n"), [4, 5]);
assert.deepEqual(o.uids("* SEARCH\r\n"), []);
assert.equal(o.dateImap(new Date("2027-01-05T10:00:00Z"), 10), "26-Dec-2026");
const id = o.uuid("0123456789abcdef0123456789abcdef");
assert.match(id, /^[0-9a-f]{8}-[0-9a-f]{4}-5[0-9a-f]{3}-a[0-9a-f]{3}-[0-9a-f]{12}$/);
assert.equal(o.idServeur("1h", id).length, 15);

// ---- Commandes curl ---------------------------------------------------------
const recues = [];
const serveur = net.createServer((s) => {
  s.on("error", () => {});
  s.write("* OK pret\r\n");
  let reste = "";
  s.on("data", (d) => {
    reste += d.toString("latin1");
    let i;
    while ((i = reste.indexOf("\r\n")) >= 0) {
      const ligne = reste.slice(0, i);
      reste = reste.slice(i + 2);
      const [tag, ...suite] = ligne.split(" ");
      const c = suite.join(" ");
      recues.push(c);
      if (/^CAPABILITY/i.test(c)) s.write("* CAPABILITY IMAP4rev1\r\n");
      if (/^STATUS/i.test(c)) s.write("* STATUS INBOX (UIDVALIDITY 77)\r\n");
      if (/^UID SEARCH/i.test(c)) s.write("* SEARCH 4 9\r\n");
      if (/^UID FETCH 9 /i.test(c)) {
        const corps = Buffer.from(mail, "utf8");
        s.write(`* 1 FETCH (UID 9 BODY[] {${corps.length}}\r\n`);
        s.write(corps);
        s.write(")\r\n");
      }
      if (/^LOGOUT/i.test(c)) s.write("* BYE\r\n");
      s.write(`${tag} OK fait\r\n`);
    }
  });
});
await new Promise((r) => serveur.listen(0, "127.0.0.1", r));
const dossier = mkdtempSync(path.join(os.tmpdir(), "courrier-"));
const conf = path.join(dossier, "conf");
// Même format que run.sh ; mot de passe avec des caractères gênants.
writeFileSync(conf, 'user = "boite@example.com:a\\"b\\\\c d"\n');
const curl = (chemin, commande) =>
  new Promise((ok, non) =>
    execFile(
      "curl",
      ["-sS", "--max-time", "10", "-K", conf, "--url", `imap://127.0.0.1:${serveur.address().port}/${chemin}`,
        ...(commande ? ["-X", commande] : [])],
      { encoding: "latin1" },
      (e, sortie) => (e ? non(e) : ok(sortie)),
    ));
try {
  assert.equal(o.validite(await curl("", "STATUS INBOX (UIDVALIDITY)")), "77");
  assert.deepEqual(o.uids(await curl("INBOX", "UID SEARCH SINCE 15-Dec-2026")), [4, 9]);
  assert.equal(o.lireMail(await curl("INBOX;UID=9")).subject, "Nouvelle annonce à voir");
  assert(recues.some((c) => c.startsWith("LOGIN") && c.includes('a\\"b\\\\c d')), "mot de passe transmis tel quel");
  // Lecture seule : rien n'est effacé, déplacé ni envoyé.
  assert(recues.every((c) => /^(CAPABILITY|LOGIN|STATUS|SELECT|UID (SEARCH|FETCH)|LOGOUT)/i.test(c)), recues.join("\n"));
} finally {
  serveur.close();
  rmSync(dossier, { recursive: true });
}
console.log("Courrier : tout est bon.");
