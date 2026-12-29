#!/bin/sh
# Démarrage du module : serveur MCP sur 127.0.0.1:8000 (jamais exposé
# directement), puis Tailscale Funnel pour l'adresse HTTPS publique :
#   https://<adresse>/mcp/<jeton>  ->  127.0.0.1:8000
# Ni les clés ni les jetons ne sont JAMAIS écrits dans le journal.
set -eu

OPTIONS=/data/options.json
opt() { jq -r --arg k "$1" '.[$k] // ""' "$OPTIONS"; }

export CLE_TEST="$(opt cle_test)"
export JETON_TEST="$(opt jeton_test)"
export ADRESSE_TEST="$(opt adresse_test)"
export CLE_PROD="$(opt cle_prod)"
export JETON_PROD="$(opt jeton_prod)"
export CREES_PROD="$(opt crees_prod)"
export ADRESSE_PROD="$(opt adresse_prod)"
export RATE_LIMIT_PER_MINUTE="$(opt limite_par_minute)"
export DOSSIER_DONNEES=/data
export LISTEN_HOST=127.0.0.1
export LISTEN_PORT=8000
NOM="$(opt nom_tailscale)"
[ -n "$NOM" ] || NOM=gestion-locative-claude
CLE_TS="$(opt cle_tailscale)"

mkdir -p /data/tailscale /data/tailscale/certificat /var/run/tailscale
SOCKET=/var/run/tailscale/tailscaled.sock
TS="tailscale --socket=$SOCKET"

echo "[claude] Démarrage du serveur MCP (127.0.0.1:8000)…"
cd /opt/connecteur
/opt/venv/bin/python -m gestion_mcp &
MCP_PID=$!
# Les secrets ne sont plus utiles au reste du script.
unset CLE_TEST JETON_TEST CLE_PROD JETON_PROD
# Un réglage manquant ou invalide arrête le serveur aussitôt (message au-dessus).
sleep 5
if ! kill -0 "$MCP_PID" 2>/dev/null; then
  echo "[claude] ERREUR : le connecteur n'a pas démarré, voir l'onglet Configuration."
  exit 1
fi

echo "[claude] Démarrage de Tailscale…"
# Seules les lignes utiles de Tailscale sont recopiées dans le journal.
tailscaled --tun=userspace-networking --statedir=/data/tailscale --socket="$SOCKET" 2>&1 \
  | grep --line-buffered -iE "cert|acme|funnel|tls|error|fail|denied|derp.*(home|connected)|LinkChange" \
  | grep --line-buffered -v "/mcp/" \
  | sed -u 's/^/[tailscale] /' &
for _ in $(seq 1 30); do
  [ -S "$SOCKET" ] && break
  sleep 1
done

echo "[claude] Connexion à Tailscale. Si un lien https://login.tailscale.com/… s'affiche"
echo "[claude] ci-dessous, ouvrez-le pour relier ce serveur à votre compte Tailscale."
if [ -n "$CLE_TS" ]; then
  $TS up --hostname="$NOM" --authkey="$CLE_TS"
else
  $TS up --hostname="$NOM"
fi

etat() { $TS status --json 2>/dev/null | jq -r '.BackendState // "?"'; }
for i in $(seq 1 60); do
  [ "$(etat)" = "Running" ] && break
  [ "$i" = 1 ] && echo "[claude] En attente de la connexion à Tailscale…"
  sleep 5
done
echo "[claude] Tailscale : $(etat), heure : $(date -u '+%Y-%m-%d %H:%M:%S') UTC"

ADRESSE=$($TS status --json | jq -r '.Self.DNSName' | sed 's/\.$//')

# Relais Tailscale (« home DERP ») : les points d'entrée de Funnel joignent le
# module à travers lui. Quand rien ne passe par l'un (Paris, 29/12/2026), on en
# essaie un autre : Francfort, Londres, puis Paris. Le choix est gardé dans
# /data : sinon Tailscale reprendrait le plus proche à chaque démarrage.
CHOIX_RELAIS=/data/tailscale/relais
relais() { $TS status --json 2>/dev/null | jq -r '.Self.Relay // "?"'; }
prendre_relais() {
  case "$1" in
    fra) region=4 ;;
    lhr) region=8 ;;
    par) region=18 ;;
    *) return 0 ;;
  esac
  # Il faut parfois s'y reprendre : annuler, demander, mesurer de nouveau.
  for _ in 1 2 3; do
    [ "$(relais)" = "$1" ] && break
    $TS debug force-prefer-derp 0 >/dev/null 2>&1 || true
    $TS debug force-prefer-derp "$region" >/dev/null 2>&1 || true
    $TS debug restun >/dev/null 2>&1 || true
    sleep 10
  done
  echo "[claude] Relais Tailscale : $(relais) (demandé : $1)."
}
changer_relais() {
  case "$(relais)" in
    fra) suivant=lhr ;;
    lhr) suivant=par ;;
    *) suivant=fra ;;
  esac
  echo "$suivant" > "$CHOIX_RELAIS"
  prendre_relais "$suivant"
}
if [ -s "$CHOIX_RELAIS" ]; then prendre_relais "$(cat "$CHOIX_RELAIS")"; fi

for i in $(seq 1 40); do
  if sortie=$($TS cert --cert-file /data/tailscale/certificat/cert.pem --key-file /data/tailscale/certificat/cle.pem "$ADRESSE" 2>&1); then
    echo "[claude] Certificat HTTPS prêt pour $ADRESSE."
    break
  fi
  echo "[claude] Certificat HTTPS pas encore obtenu (essai $i) : $sortie"
  sleep 30
done

echo "[claude] Ouverture de l'adresse publique (Tailscale Funnel, port 443). Si un lien"
echo "[claude] s'affiche, ouvrez-le pour autoriser Funnel ; le module continue ensuite."
ouvrir_funnel() {
  $TS serve reset >/dev/null 2>&1 || true
  $TS funnel --bg --https=443 http://127.0.0.1:8000
  $TS funnel status 2>&1 | sed 's/^/[tailscale] /'
}
ouvrir_funnel

echo "[claude] ------------------------------------------------------------"
echo "[claude] Connecteur prêt. Adresse à coller dans claude.ai :"
echo "[claude]   https://$ADRESSE/mcp/<jeton de l'onglet Configuration>"
echo "[claude] ------------------------------------------------------------"

# Surveillance : l'adresse publique est testée toutes les 3 minutes (route
# /sante, qui ne révèle rien). Après 2 échecs de suite, Funnel est recréé et le
# relais changé ; après 3, le relais est encore changé ; après 4, le module
# s'arrête et Docker le relance.
# L'adresse a plusieurs points d'entrée : il suffit que l'un réponde. Quand un
# seul est en panne chez Tailscale, redémarrer n'y changerait rien.
repond() { # port, chemin
  for ip in $(getent ahostsv4 "$ADRESSE" | awk '{print $1}' | sort -u); do
    curl -fsS --max-time 20 -o /dev/null --resolve "$ADRESSE:$1:$ip" \
      "https://$ADRESSE:$1$2" 2>/dev/null && return 0
  done
  return 1
}
echecs=0
sleep 120
while kill -0 "$MCP_PID" 2>/dev/null; do
  if repond 443 /sante; then
    [ "$echecs" -gt 0 ] && echo "[claude] $(date -u '+%H:%M') UTC : adresse publique de nouveau joignable."
    echecs=0
  else
    echecs=$((echecs + 1))
    echo "[claude] $(date -u '+%H:%M') UTC : adresse publique injoignable (contrôle $echecs/4)."
    if [ "$echecs" = 2 ]; then
      echo "[claude] Funnel est recréé…"
      ouvrir_funnel
      changer_relais
    elif [ "$echecs" = 3 ]; then
      changer_relais
    elif [ "$echecs" -ge 4 ]; then
      echo "[claude] Redémarrage du module pour rétablir l'adresse publique…"
      exit 1
    fi
  fi
  sleep 180
done
echo "[claude] Le serveur MCP s'est arrêté : redémarrage du module."
exit 1
