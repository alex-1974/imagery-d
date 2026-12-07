#!/usr/bin/env bash
# Use only the filtered git source archive as an external consumer dependency.
set -euo pipefail
root="$(git rev-parse --show-toplevel)"
compiler="${DC:-dmd}"
archive_ref="${GIT_ARCHIVE_REF:-HEAD}"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$scratch/package" "$scratch/consumer/source"
git -C "$root" archive "$archive_ref" | tar -xf - -C "$scratch/package"
cp "$root/tests/mask_topology/source/app.d" "$scratch/consumer/source/app.d"
test ! -d "$scratch/package/tests"
test -f "$scratch/package/source/imagery/mask_topology.d"
test -f "$scratch/package/source/imagery/analysis/feature_components.d"
cat > "$scratch/consumer/dub.sdl" <<'DUB'
name "imagery-external-mask-topology"
targetType "executable"
dependency "imagery-d" path="../package"
subConfiguration "imagery-d" "no-io"
DUB
(cd "$scratch/consumer"; dub run --compiler="$compiler" --build="${1:-release}" --force)
echo "MASK_TOPOLOGY_ARCHIVE=PASS; compiler=$compiler build=${1:-release}"
