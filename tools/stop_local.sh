#!/usr/bin/env bash
# Arrête mbay_diaay + flutter run / frontend_server liés à mbay-diaay-mobile.
# Usage : ./tools/stop_local.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

echo "Arrêt ciblé mbay-diaay-mobile (${ROOT})…"

# App macOS debug
pkill -f 'mbay_diaay.app/Contents/MacOS/mbay_diaay' 2>/dev/null || true
pkill -f '/mbay_diaay$' 2>/dev/null || true

# flutter run lancé depuis ce dépôt (macOS / Android / générique)
pkill -f "flutter run.*${ROOT}" 2>/dev/null || true
pkill -f 'flutter run -d macos' 2>/dev/null || true
pkill -f 'flutter run -d android' 2>/dev/null || true

# Outils Dart liés au projet (frontend_server, flutter_tools)
# On filtre sur le chemin du dépôt pour éviter de tuer d'autres apps Flutter.
ps aux 2>/dev/null | awk -v root="$ROOT" '
  /[f]rontend_server|[f]lutter_tools\.snapshot|[d]art.*flutter/ {
    if (index($0, root) > 0) print $2
  }
' | while read -r pid; do
  kill "$pid" 2>/dev/null || true
done

sleep 1

# Force si besoin
pkill -9 -f 'mbay_diaay.app/Contents/MacOS/mbay_diaay' 2>/dev/null || true

sleep 2

echo "Vérification (~3 s) :"
if pgrep -lf 'mbay_diaay' >/dev/null 2>&1; then
  echo "  ENCORE présent :"
  pgrep -lf 'mbay_diaay' || true
  exit 1
fi
if pgrep -lf 'flutter run' >/dev/null 2>&1; then
  # flutter run d'un autre projet possible — n'échouer que si lié à ce root
  if pgrep -lf "flutter run" | grep -F "$ROOT" >/dev/null 2>&1; then
    echo "  ENCORE flutter run pour ce dépôt :"
    pgrep -lf 'flutter run' | grep -F "$ROOT" || true
    exit 1
  fi
fi

echo "  OK — aucun mbay_diaay / flutter run (ce dépôt)."
