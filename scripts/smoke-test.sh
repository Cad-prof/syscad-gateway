#!/usr/bin/env bash
# Tests de fumée de la gateway.
#   ./scripts/smoke-test.sh mock    -> contre les faux services (docker-compose.mock.yml) : teste la gateway seule
#   ./scripts/smoke-test.sh real    -> contre les vrais services lancés sur 8080 et 8081
# Variable : GATEWAY (défaut http://localhost:8000)
set -u
MODE="${1:-mock}"
G="${GATEWAY:-http://localhost:8000}"
QUICK="${SMOKE_QUICK:-0}"
ADMIN="Authorization: Bearer dev-admin"
GEST="Authorization: Bearer dev-gestionnaire"
AGENT="Authorization: Bearer dev-agent"
U1="Authorization: Bearer dev-utilisateur1"
ID="3f9a1c52-0000-4000-8000-000000000001"
PASS=0; FAIL=0
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

# req NOM méthode chemin [options curl...] -> remplit $TMP/h (en-têtes), $TMP/b (corps) et $CODE
req() { local m="$1" p="$2"; shift 2
  CODE=$(curl -s -o "$TMP/b" -D "$TMP/h" -w '%{http_code}' -X "$m" "$@" "$G$p"); }
ok()   { PASS=$((PASS+1)); printf '  \033[32mOK\033[0m   %s\n' "$1"; }
ko()   { FAIL=$((FAIL+1)); printf '  \033[31mKO\033[0m   %s  (obtenu : %s)\n' "$1" "$2"; }
code() { [ "$CODE" = "$2" ] && ok "$1" || ko "$1" "HTTP $CODE"; }
body() { grep -q -- "$2" "$TMP/b" && ok "$1" || ko "$1" "$(head -c 160 "$TMP/b")"; }
hdr()  { grep -qi -- "$2" "$TMP/h" && ok "$1" || ko "$1" "en-tête absent"; }
count_hdr() { local n; n=$(grep -ci "^$2:" "$TMP/h"); [ "$n" = "$3" ] && ok "$1" || ko "$1" "$n occurrence(s)"; }

echo "== Gateway ($MODE) : $G"
echo "-- Technique"
req GET /gateway/health;                  code "santé de la gateway" 200
req GET /api/v1/parcelles;                code "sans jeton : 401" 401
body "401 en problem+json avec code stable" '"code":"AUTHENTIFICATION_REQUISE"'
hdr  "401 : X-Request-Id présent" '^X-Request-Id:'
hdr  "401 : WWW-Authenticate présent" '^WWW-Authenticate: Bearer'
req GET /api/v1/parcelles -H "Authorization: Bearer inconnu"; code "jeton inconnu : 401" 401
req GET /api/v1/foo -H "$ADMIN";          code "route inconnue : 404" 404
body "404 en problem+json" '"code":"ROUTE_INCONNUE"'
req DELETE /api/v1/parcelles/$ID -H "$ADMIN"; code "DELETE refusé : 405" 405
req GET "/api/v1/parcelles/%2e%2e/imports" -H "$ADMIN" --path-as-is; code "chemin encodé ambigu : 400" 400
req GET "/api/v1/parcelles/$ID/../imports" -H "$ADMIN" --path-as-is; code "chemin avec .. : 400" 400

if [ "$MODE" = "mock" ]; then
  echo "-- Routage (le faux service indique qui a répondu)"
  req GET /api/v1/parcelles -H "$ADMIN";                         body "recherche -> traitement" '"service": "traitement"'
  req GET /api/v1/parcelles/$ID -H "$ADMIN";                     body "fiche -> traitement" '"service": "traitement"'
  req GET /api/v1/parcelles/$ID/historique -H "$ADMIN";          body "historique parcelle -> traitement" '"service": "traitement"'
  req POST /api/v1/imports -H "$ADMIN" -F "source=x";            body "import -> traitement" '"service": "traitement"'
  req GET /api/v1/imports/$ID -H "$ADMIN";                       body "suivi d'import -> traitement" '"service": "traitement"'
  req POST /api/v1/imports/$ID/validation -H "$ADMIN" -H 'Content-Type: application/json' -d '{}'; body "validation -> traitement" '"service": "traitement"'
  req GET /api/v1/couches/parcelles/geojson -H "$ADMIN";         body "couches -> traitement" '"service": "traitement"'
  req GET /api/v1/couches/parcelles -H "$ADMIN";                 body "descripteur couche -> traitement" '"service": "traitement"'
  req GET "/api/v1/exports/parcelles?zone=A&format=geojson" -H "$ADMIN"; body "exports -> traitement" '"service": "traitement"'
  req GET /api/v1/parcelles/$ID/dossier -H "$GEST";              body "dossier -> dossiers" '"service": "dossiers"'
  req PUT /api/v1/parcelles/$ID/dossier -H "$GEST" -H 'Content-Type: application/json' -d '{}'; body "PUT dossier -> dossiers" '"service": "dossiers"'
  req GET /api/v1/parcelles/$ID/dossier/historique -H "$GEST";   body "historique dossier -> dossiers" '"service": "dossiers"'
  req POST /api/v1/parcelles/$ID/dossier/statuts -H "$GEST" -H 'Content-Type: application/json' -d '{}'; body "statuts -> dossiers" '"service": "dossiers"'
  req GET /api/v1/parcelles/$ID/demandes -H "$GEST";             body "liste des demandes -> dossiers" '"service": "dossiers"'
  req POST /api/v1/parcelles/$ID/demandes/extrait-plan -H "$U1" -H 'Content-Type: application/json' -d '{}'; body "extrait de plan -> dossiers" '"service": "dossiers"'
  req POST /api/v1/parcelles/$ID/demandes/reattribution -H "$GEST" -H 'Content-Type: application/json' -d '{}'; body "réattribution -> dossiers" '"service": "dossiers"'
  req GET /api/v1/parcelles/$ID/demandes/$ID -H "$GEST";        body "suivi individuel demande -> dossiers" '"service": "dossiers"'
  req POST /api/v1/parcelles/$ID/demandes/$ID/transitions -H "$GEST" -H 'Content-Type: application/json' -d '{}'; body "transitions -> dossiers" '"service": "dossiers"'
  req GET /api/v1/parcelles/$ID/dossier/pieces/$ID -H "$GEST";   body "pièce -> dossiers" '"service": "dossiers"'
  req GET /docs/traitement.json;                                 body "OpenAPI traitement exposé" '"title": "traitement"'
  req GET /docs/dossiers.json;                                   body "OpenAPI dossiers exposé" '"title": "dossiers"'

  echo "-- Identité et en-têtes"
  req GET /api/v1/parcelles/$ID/dossier -H "$U1" -H "X-User-Role: ADMIN" -H "X-User-Id: pirate"
  body "identité forgée par le client ignorée (rôle)" '"x_user_role": "UTILISATEUR_AUTORISE"'
  body "identité forgée par le client ignorée (id)" '"x_user_id": "u-util1"'
  body "jeton non transmis au service" '"authorization_present": false'
  req GET /api/v1/parcelles -H "$ADMIN" -H "X-Request-Id: client-req-12345"
  body "X-Request-Id valide du client conservé" '"x_request_id": "client-req-12345"'
  req GET /api/v1/parcelles -H "$ADMIN" -H "X-Request-Id: mauvais id !"
  body "X-Request-Id invalide remplacé" '"x_request_id": "[0-9a-f]\{32\}"'
  count_hdr "X-Request-Id non dupliqué" "X-Request-Id" 1
  count_hdr "X-Content-Type-Options non dupliqué" "X-Content-Type-Options" 1
  req GET /api/v1/parcelles/$ID/dossier -H "$GEST"
  hdr "ETag du service transmis" '^ETag: W/"3"'
  count_hdr "dossier : Cache-Control unique" "Cache-Control" 1
  hdr "dossier : Cache-Control no-store" '^Cache-Control: no-store'

  if [ "$QUICK" != "1" ]; then
    echo "-- Limites de taille"
    head -c 2000000 /dev/zero > "$TMP/gros"
    req POST /api/v1/parcelles/$ID/dossier/statuts -H "$GEST" -H 'Content-Type: application/json' --data-binary @"$TMP/gros"
    code "corps JSON de 2 Mo : 413" 413
    body "413 en problem+json" '"code":"CORPS_TROP_VOLUMINEUX"'
    head -c 7000000 /dev/zero > "$TMP/piece"
    req POST /api/v1/parcelles/$ID/dossier/pieces -H "$GEST" -F "fichier=@$TMP/piece"
    code "pièce de 7 Mo : 413" 413
    head -c 3000000 /dev/zero > "$TMP/piece3"
    req POST /api/v1/parcelles/$ID/dossier/pieces -H "$GEST" -F "fichier=@$TMP/piece3"
    code "pièce de 3 Mo acceptée" 200
    head -c 20000000 /dev/zero > "$TMP/lot"
    req POST /api/v1/imports -H "$ADMIN" -F "fichier=@$TMP/lot"
    code "import de 20 Mo accepté" 200
    body "import : le service a reçu le fichier" '"body_bytes": 20'
  else
    echo "-- Limites de taille ignorées (SMOKE_QUICK=1)"
  fi

  echo "-- CORS"
  req OPTIONS /api/v1/parcelles -H "Origin: http://localhost:5173" -H "Access-Control-Request-Method: GET"
  code "pré-vol CORS sans jeton : 204" 204
  hdr  "origine locale autorisée" '^Access-Control-Allow-Origin: http://localhost:5173'
  hdr  "If-Match autorisé" '^Access-Control-Allow-Headers:.*If-Match'
  req OPTIONS /api/v1/parcelles -H "Origin: https://evil.example" -H "Access-Control-Request-Method: GET"
  grep -qi '^Access-Control-Allow-Origin:' "$TMP/h" && ko "origine inconnue refusée" "en-tête présent" || ok "origine inconnue refusée"

  if [ "$QUICK" != "1" ]; then
    echo "-- Débit (à la fin : la limite par IP est de 20 req/s, rafale 40)"
    sleep 2
    n429=0
    for i in $(seq 1 120); do
      c=$(curl -s -o /dev/null -w '%{http_code}' -H "$ADMIN" "$G/api/v1/parcelles")
      [ "$c" = "429" ] && n429=$((n429+1))
    done
    [ "$n429" -gt 0 ] && ok "429 renvoyé au-delà de la limite ($n429 sur 120)" || ko "limitation de débit" "aucun 429"
    sleep 2
    req GET /api/v1/parcelles -H "$ADMIN"; code "retour à la normale après la pause" 200
  else
    echo "-- Test de débit ignoré (SMOKE_QUICK=1)"
  fi
else
  echo "-- Services réels"
  req GET /gateway/health/traitement; code "syscad-traitement joignable (/actuator/health)" 200
  req GET /gateway/health/dossiers;   code "syscad-dossiers joignable (/actuator/health)" 200
  req GET "/api/v1/parcelles?taille=1" -H "$ADMIN"; code "recherche en ADMIN : 200" 200
  req GET /api/v1/parcelles/$ID/dossier -H "$U1";   code "dossier en UTILISATEUR_AUTORISE : 403" 403
  req GET /api/v1/parcelles/$ID/dossier -H "$AGENT"; code "dossier en AGENT_CONTROLE : 403" 403
  req GET /api/v1/parcelles/$ID/dossier -H "$ADMIN"
  [ "$CODE" = "404" ] && ok "dossier d'une parcelle inconnue : 404 (service des dossiers)" || ko "dossier parcelle inconnue" "HTTP $CODE"
  body "réponse du service (problem+json avec code)" '"code"'
fi

echo; echo "Résultat : $PASS réussis, $FAIL échoués"
[ "$FAIL" = "0" ]
