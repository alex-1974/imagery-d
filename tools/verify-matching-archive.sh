#!/usr/bin/env bash
# Actual filtered archive, with fresh external consumers. No checkout import paths.
set -euo pipefail
root="$(git rev-parse --show-toplevel)"
cd "$root"
compiler="${DC:-dmd}"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$scratch/package" "$scratch/contracts/source" "$scratch/guide/source"
git archive --format=tar "${GIT_ARCHIVE_REF:-HEAD}" | tar -xf - -C "$scratch/package"
test ! -d "$scratch/package/tests"
test ! -d "$scratch/package/.workspace"
test ! -d "$scratch/package/docs/benchmarks"
test -s "$scratch/package/native/sift_bridge.cpp"
test -s "$scratch/package/tools/build-sift-bridge.sh"
cp tests/matching_contracts/source/app.d "$scratch/contracts/source/app.d"
python3 - "$scratch" <<'PY'
import json,re,sys
from pathlib import Path
root=Path(sys.argv[1])
text=(root/'package/docs/how-to/local-matching.md').read_text()
code=re.findall(r'^```d\n(.*?)^```',text,re.M|re.S)
assert len(code)==1
(root/'guide/source/app.d').write_text(code[0])
for project,configuration in [('contracts','no-io'),('guide','opencv')]:
    (root/project/'dub.json').write_text(json.dumps(dict(name='matching-archive-'+project,
        targetType='executable',dependencies={'imagery-d':{'path':'../package'}},
        subConfigurations={'imagery-d':configuration})))
PY
"${DUB:-dub}" run --root="$scratch/contracts" --compiler="$compiler" --build=debug
"${DUB:-dub}" run --root="$scratch/guide" --compiler="$compiler" --build=debug
echo "LOCAL_MATCHING_ARCHIVE=PASS; compiler=$compiler"
