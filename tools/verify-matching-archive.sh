#!/usr/bin/env bash
# Actual filtered archive, with fresh external consumers. No checkout import paths.
set -euo pipefail
root="$(git rev-parse --show-toplevel)"
cd "$root"
compiler="${DC:-dmd}"
corpus="${MATCHING_ARCHIVE_CORPUS:-$root/build/local-matching/ci/manifest.json}"
receipt="${MATCHING_ARCHIVE_OUTPUT:-$root/build/local-matching/archived-receipt.json}"
if [[ ! -s "$corpus" ]]; then
    echo "Run tools/verify-local-matching.sh first, or set MATCHING_ARCHIVE_CORPUS to a generated manifest" >&2
    exit 2
fi
mkdir -p "$(dirname "$receipt")"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$scratch/package" "$scratch/contracts/source" "$scratch/guide/source" "$scratch/retrieval/source"
git archive --format=tar "${GIT_ARCHIVE_REF:-HEAD}" | tar -xf - -C "$scratch/package"
test ! -d "$scratch/package/tests"
test ! -d "$scratch/package/.workspace"
test ! -d "$scratch/package/docs/benchmarks"
test -s "$scratch/package/native/sift_bridge.cpp"
test -s "$scratch/package/tools/build-sift-bridge.sh"
cp tests/matching_contracts/source/app.d "$scratch/contracts/source/app.d"
cp tests/local_matching/source/app.d "$scratch/retrieval/source/app.d"
python3 - "$scratch" <<'PY'
import json,re,sys
from pathlib import Path
root=Path(sys.argv[1])
text=(root/'package/docs/how-to/local-matching.md').read_text()
code=re.findall(r'^```d\n(.*?)^```',text,re.M|re.S)
assert len(code)==1
(root/'guide/source/app.d').write_text(code[0])
for project,configuration in [('contracts','no-io'),('guide','opencv'),('retrieval','opencv')]:
    (root/project/'dub.json').write_text(json.dumps(dict(name='matching-archive-'+project,
        targetType='executable',dependencies={'imagery-d':{'path':'../package'}},
        subConfigurations={'imagery-d':configuration},
        buildTypes={'optimized-checks':{'buildOptions':['optimize','inline','debugInfo']}})))
PY
"${DUB:-dub}" run --root="$scratch/contracts" --compiler="$compiler" --build=debug
"${DUB:-dub}" run --root="$scratch/guide" --compiler="$compiler" --build=debug
"${DUB:-dub}" run --root="$scratch/retrieval" --compiler="$compiler" --build=optimized-checks -- \
    "$corpus" holdout "$receipt" "${MATCHING_ARCHIVE_THREADS:-2}"
python3 tools/check-matching-receipt.py "$receipt" --require-pass
echo "LOCAL_MATCHING_ARCHIVE=PASS; compiler=$compiler"
