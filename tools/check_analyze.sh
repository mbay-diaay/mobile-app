#!/usr/bin/env bash
# Même critère que la CI GitHub (.github/workflows/ci.yml) :
#   flutter analyze --no-fatal-infos
# Exit 0 seulement si 0 issues (infos / warnings / errors).
# Usage : ./tools/check_analyze.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

echo "→ flutter analyze --no-fatal-infos (aligné CI)…"
flutter analyze --no-fatal-infos
echo "OK — 0 issues analyze."
