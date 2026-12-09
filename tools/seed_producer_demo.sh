#!/usr/bin/env bash
# Seed démo producteur via API `/me/*` (ventes, charges, campagnes, plans).
# Identifiants UNIQUEMENT via variables d'environnement — jamais hardcodés.
#
# Usage :
#   export PRODUCER_PHONE='77 123 45 67'   # ou 771234567 / +221771234567
#   export PRODUCER_CODE='*****'          # code 5 chiffres (jamais committer)
#   export API_URL='https://api.mbaydiaay.com/v1'   # optionnel
#   ./tools/seed_producer_demo.sh
#
# Voir docs/ALDRICH_SEED_PRODUCTEUR.md

set -euo pipefail

API_URL="${API_URL:-https://api.mbaydiaay.com/v1}"
PHONE_RAW="${PRODUCER_PHONE:-}"
CODE="${PRODUCER_CODE:-}"

if [[ -z "$PHONE_RAW" || -z "$CODE" ]]; then
  echo "Erreur : définir PRODUCER_PHONE et PRODUCER_CODE (env only)." >&2
  echo "Exemple : PRODUCER_PHONE='77 123 45 67' PRODUCER_CODE='*****' $0" >&2
  exit 2
fi

# Normalisation PhoneSn.forApi : chiffres SN (9) → « 77 123 45 67 »
digits="$(printf '%s' "$PHONE_RAW" | tr -cd '0-9')"
if [[ "$digits" == 221* && ${#digits} -ge 12 ]]; then
  digits="${digits:3}"
fi
digits="${digits:0:9}"
if [[ ! "$digits" =~ ^7[05678][0-9]{7}$ ]]; then
  echo "Erreur : téléphone SN invalide (attendu 70/75/76/77/78 + 7 chiffres)." >&2
  exit 2
fi
PHONE_API="${digits:0:2} ${digits:2:3} ${digits:5:2} ${digits:7:2}"

INSTALL_ID="seed-demo-$(uuidgen 2>/dev/null || echo "mobile-$(date +%s)")"
TODAY="$(date -u +%Y-%m-%d)"
# Fin campagne ≈ +6 mois
if date -u -v+180d +%Y-%m-%d >/dev/null 2>&1; then
  END="$(date -u -v+180d +%Y-%m-%d)"
else
  END="$(date -u -d '+180 days' +%Y-%m-%d)"
fi
# API attend sowingMonth au format YYYY-MM (pas un entier 1–12).
SOWING_MONTH="$(date -u +%Y-%m)"

echo "==> API : $API_URL"
echo "==> Phone API : $PHONE_API"
echo "==> Sign-in…"

SIGNIN_BODY=$(cat <<EOF
{
  "phone": "$PHONE_API",
  "password": "$CODE",
  "device": {
    "type": "ios",
    "model": "seed-script",
    "osVersion": "macOS-seed",
    "appVersion": "2.0.0-seed",
    "installationId": "$INSTALL_ID"
  }
}
EOF
)

SIGNIN_RESP="$(mktemp)"
SIGNIN_HTTP="$(curl -sS -o "$SIGNIN_RESP" -w '%{http_code}' \
  -X POST "$API_URL/auth/phone/sign-in" \
  -H 'Content-Type: application/json' \
  -H 'Accept: application/json' \
  -d "$SIGNIN_BODY" || true)"

if [[ "$SIGNIN_HTTP" != "200" && "$SIGNIN_HTTP" != "201" ]]; then
  echo "ÉCHEC sign-in HTTP $SIGNIN_HTTP" >&2
  echo "--- corps ---" >&2
  cat "$SIGNIN_RESP" >&2 || true
  echo >&2
  echo "Actions Aldrich probables :" >&2
  echo "  - Compte producteur validé (status actif, rôle producteur)" >&2
  echo "  - Téléphone normalisé + code 5 chiffres synchronisé" >&2
  echo "  - Lien SCOOP / producteur (éviter NOT_LINKED sur /me/summary)" >&2
  echo "  - Endpoint POST /v1/auth/phone/sign-in opérationnel pour producteur" >&2
  rm -f "$SIGNIN_RESP"
  exit 1
fi

ACCESS="$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d.get("accessToken") or "")' "$SIGNIN_RESP" 2>/dev/null || true)"
if [[ -z "$ACCESS" ]]; then
  # Fallback jq / grep basique
  ACCESS="$(sed -n 's/.*"accessToken"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$SIGNIN_RESP" | head -1)"
fi
rm -f "$SIGNIN_RESP"

if [[ -z "$ACCESS" ]]; then
  echo "ÉCHEC : accessToken absent dans la réponse sign-in." >&2
  exit 1
fi

auth_hdr=(-H "Authorization: Bearer $ACCESS" -H 'Content-Type: application/json' -H 'Accept: application/json')

post_json() {
  local path="$1"
  local body="$2"
  local out http
  out="$(mktemp)"
  http="$(curl -sS -o "$out" -w '%{http_code}' -X POST "$API_URL$path" "${auth_hdr[@]}" -d "$body" || true)"
  echo "POST $path → HTTP $http"
  if [[ "$http" != 2* ]]; then
    echo "  body: $(head -c 400 "$out" | tr '\n' ' ')"
  else
    echo "  OK $(head -c 160 "$out" | tr '\n' ' ')"
  fi
  rm -f "$out"
}

get_json() {
  local path="$1"
  local out http
  out="$(mktemp)"
  http="$(curl -sS -o "$out" -w '%{http_code}' "$API_URL$path" "${auth_hdr[@]}" || true)"
  echo "GET  $path → HTTP $http"
  if [[ "$http" == 2* ]]; then
    echo "  OK $(head -c 200 "$out" | tr '\n' ' ')"
  else
    echo "  body: $(head -c 400 "$out" | tr '\n' ' ')"
  fi
  rm -f "$out"
}

echo "==> /me + summary"
get_json "/me"
get_json "/me/summary"

CAMPAIGN_NAME="Démo seed mobile $TODAY"
echo "==> Campagne"
post_json "/me/campaigns" "$(cat <<EOF
{"name":"$CAMPAIGN_NAME","startDate":"$TODAY","endDate":"$END"}
EOF
)"

echo "==> Plan (oignon + tomate)"
post_json "/me/plans" "$(cat <<EOF
{
  "campaign": "$CAMPAIGN_NAME",
  "lines": [
    {"crop":"Oignon","areaHa":1.2,"expectedKg":18000,"sowingMonth":"$SOWING_MONTH"},
    {"crop":"Tomate","areaHa":0.8,"expectedKg":12000,"sowingMonth":"$SOWING_MONTH"}
  ]
}
EOF
)"

echo "==> Charges"
post_json "/me/expenses" "$(cat <<EOF
{"crop":"Oignon","category":"intrants","label":"Engrais NPK (seed)","amountFcfa":85000,"expenseDate":"$TODAY"}
EOF
)"
post_json "/me/expenses" "$(cat <<EOF
{"crop":"Oignon","category":"main-d'œuvre","label":"Repiquage (seed)","amountFcfa":45000,"expenseDate":"$TODAY"}
EOF
)"
post_json "/me/expenses" "$(cat <<EOF
{"crop":"Tomate","category":"transport","label":"Transport marché (seed)","amountFcfa":22000,"expenseDate":"$TODAY"}
EOF
)"

echo "==> Ventes"
post_json "/me/sales" "$(cat <<EOF
{"crop":"Oignon","quantityKg":320,"pricePerKgFcfa":450,"saleDate":"$TODAY"}
EOF
)"
post_json "/me/sales" "$(cat <<EOF
{"crop":"Tomate","quantityKg":150,"pricePerKgFcfa":380,"saleDate":"$TODAY"}
EOF
)"

echo "==> Lecture finale"
get_json "/me/campaigns"
get_json "/me/plans"
get_json "/me/expenses"
get_json "/me/sales"
get_json "/me/stats"

echo
echo "Terminé. Les parcelles GPS ne sont pas créables via /me/* (écriture technicien / BDD)."
echo "Si certaines POST ont échoué : voir docs/ALDRICH_SEED_PRODUCTEUR.md"
