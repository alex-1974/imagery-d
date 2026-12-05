#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"
compiler="${DC:-dmd}"
matching_dub="${DUB:-dub}"
python="${MATCHING_PYTHON:-python3}"
cache="${MATCHING_CACHE:-$root/build/local-matching}"
mkdir -p "$cache"
"$matching_dub" run --root=tests/matching_contracts --config=core --compiler="$compiler"
"$matching_dub" run --root=tests/matching_contracts --config=native --compiler="$compiler"
"$python" tools/matching-corpus.py --output "$cache/ci"
"$python" tools/matching-corpus.py --validate "$cache/ci/manifest.json"
cmp "$cache/ci/manifest.json" tests/corpus/local-matching-ci-v1.json
"$matching_dub" run --root=tests/local_matching --compiler="$compiler" --build=optimized-checks -- \
    "$cache/ci/manifest.json" holdout "$cache/ci-receipt.json" 2
"$python" tools/check-matching-receipt.py "$cache/ci-receipt.json" \
    --output "$cache/ci-summary.json" --require-pass
API_PROBE_CONFIG=opencv DC="$compiler" bash tools/verify-api-probes.sh
"$python" tools/verify-doc-examples.py --compiler="$compiler" --configuration=opencv docs/how-to/local-matching.md
echo "LOCAL_MATCHING_GATE=PASS; compiler=$compiler"
