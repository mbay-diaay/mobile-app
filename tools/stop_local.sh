#!/usr/bin/env bash
# Arrête agressivement mbay_diaay + flutter run / flutter_tools / frontend_server
# liés à mbay-diaay-mobile. Empêche la relance fantôme après fermeture de fenêtre.
# Usage : ./tools/stop_local.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ROOT_BASENAME="$(basename "$ROOT")"

echo "Arrêt ciblé mbay-diaay-mobile (${ROOT})…"

kill_matching() {
  local pattern="$1"
  local signal="${2:-TERM}"
  pkill -"$signal" -f "$pattern" 2>/dev/null || true
}

# --- Pass 1 : TERM ---

# App macOS debug (binaire + bundle)
kill_matching 'mbay_diaay.app/Contents/MacOS/mbay_diaay'
kill_matching '/mbay_diaay$'
kill_matching 'Build/Products/.*/mbay_diaay'
# Android debug process name (si device/émulateur local)
kill_matching 'sn\.mbaydiaay\.mbay_diaay'

# flutter run lancé depuis ce dépôt (cwd / chemin absolu / relatif)
kill_matching "flutter run.*${ROOT}"
kill_matching "flutter run.*${ROOT_BASENAME}"
kill_matching 'flutter run -d macos'
kill_matching 'flutter run -d android'
kill_matching 'flutter run -d iPhone'
kill_matching 'flutter run -d chrome'
# Variantes dart/flutter_tools qui portent encore "run"
kill_matching "flutter_tools\.snapshot.*run.*${ROOT}"
kill_matching "flutter_tools\.snapshot.*run.*${ROOT_BASENAME}"

# Outils Dart liés au projet (frontend_server, flutter_tools, resident runner)
# Filtre sur le chemin du dépôt pour éviter de tuer d'autres apps Flutter.
ps aux 2>/dev/null | awk -v root="$ROOT" -v base="$ROOT_BASENAME" '
  /[f]rontend_server|[f]lutter_tools\.snapshot|[d]art.*flutter|[r]esident_runner/ {
    if (index($0, root) > 0 || index($0, base) > 0) print $2
  }
' | while read -r pid; do
  kill "$pid" 2>/dev/null || true
done

sleep 1

# --- Pass 2 : KILL (-9) si survivants ---

kill_matching 'mbay_diaay.app/Contents/MacOS/mbay_diaay' KILL
kill_matching '/mbay_diaay$' KILL
kill_matching 'Build/Products/.*/mbay_diaay' KILL
kill_matching "flutter run.*${ROOT}" KILL
kill_matching "flutter run.*${ROOT_BASENAME}" KILL
kill_matching 'flutter run -d macos' KILL
kill_matching 'flutter run -d android' KILL

ps aux 2>/dev/null | awk -v root="$ROOT" -v base="$ROOT_BASENAME" '
  /[f]rontend_server|[f]lutter_tools\.snapshot|[d]art.*flutter|[r]esident_runner/ {
    if (index($0, root) > 0 || index($0, base) > 0) print $2
  }
' | while read -r pid; do
  kill -9 "$pid" 2>/dev/null || true
done

# Fenêtre ~3 s avant vérif (laisse le temps aux respawn échoués de mourir)
sleep 2

echo "Vérification (~3 s) :"
survivors=0

if pgrep -lf 'mbay_diaay' >/dev/null 2>&1; then
  echo "  ENCORE mbay_diaay :"
  pgrep -lf 'mbay_diaay' || true
  survivors=1
fi

if pgrep -lf 'flutter run' >/dev/null 2>&1; then
  if pgrep -lf "flutter run" | grep -E "${ROOT}|${ROOT_BASENAME}" >/dev/null 2>&1; then
    echo "  ENCORE flutter run pour ce dépôt :"
    pgrep -lf 'flutter run' | grep -E "${ROOT}|${ROOT_BASENAME}" || true
    survivors=1
  fi
fi

# frontend_server / flutter_tools encore accrochés au dépôt
leftover="$(
  ps aux 2>/dev/null | awk -v root="$ROOT" -v base="$ROOT_BASENAME" '
    /[f]rontend_server|[f]lutter_tools\.snapshot/ {
      if (index($0, root) > 0 || index($0, base) > 0) print $0
    }
  ' || true
)"
if [[ -n "${leftover}" ]]; then
  echo "  ENCORE outils Flutter liés au dépôt :"
  echo "${leftover}"
  survivors=1
fi

if [[ "$survivors" -ne 0 ]]; then
  exit 1
fi

echo "  OK — aucun mbay_diaay / flutter run / frontend_server (ce dépôt)."
