#!/usr/bin/env bash
# App checks against a fake Supabase (made-up data only). ONLY=download runs matching scenarios; SHOTS=<dir> saves screenshots.
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 tools/build-pages.py
X=tests/out/xlsx
if [ ! -f $X/package/dist/xlsx.full.min.js ]; then   # the same version the app loads from cdnjs
  mkdir -p $X && (cd $X && npm pack xlsx@0.18.5 --silent >/dev/null && tar xzf xlsx-0.18.5.tgz)
fi
if ! node -e "require('playwright')" 2>/dev/null; then export PLAYWRIGHT="$(npm root -g)/playwright"; fi
export NODE_NO_WARNINGS=1; bad=0
node tests/lookup/run.mjs || bad=1
PART=1/2 node tests/app/run.mjs & first=$!            # two halves at once
PART=2/2 node tests/app/run.mjs || bad=1
wait $first || bad=1
exit $bad
