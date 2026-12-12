#!/usr/bin/env bash
# Builds dist/BRSCC-Race-Control-v<version>-install.zip (unzip into the AC root folder).
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=$(sed -n 's/^VERSION *= *//p' src/brscc_race_control/manifest.ini | tr -d '\r')
OUT="dist/BRSCC-Race-Control-v${VERSION}-install.zip"
STAGE=$(mktemp -d)
mkdir -p "$STAGE/apps/lua" dist
cp -r src/brscc_race_control "$STAGE/apps/lua/"
rm -f "$STAGE/apps/lua/brscc_race_control/data/tracks/.gitkeep"
# the BRSCC Race Weekend mode (CM Quick Drive), a CSP new mode
mkdir -p "$STAGE/extension/lua/new-modes"
cp -r src/new-modes/brscc_weekend "$STAGE/extension/lua/new-modes/"
rm -f "$OUT"
# A Python that really runs: on Windows "python3" can be the Microsoft Store placeholder, which
# prints a message and fails, so each candidate is tried before it's used.
PY_BIN=""
for c in python3 python py; do
  if command -v "$c" >/dev/null 2>&1 && "$c" -c "import zipfile" >/dev/null 2>&1; then PY_BIN="$c"; break; fi
done
if [ -z "$PY_BIN" ]; then echo "package.sh: no working Python found (tried python3, python, py)" >&2; exit 1; fi
"$PY_BIN" - "$STAGE" "$OUT" <<'PY'
import os, sys, zipfile
stage, out = sys.argv[1], os.path.abspath(sys.argv[2])
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for top in ("apps", "extension"):
        for root, _, files in os.walk(os.path.join(stage, top)):
            for f in files:
                p = os.path.join(root, f)
                z.write(p, os.path.relpath(p, stage))
PY
rm -rf "$STAGE"
echo "$OUT"
