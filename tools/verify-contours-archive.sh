#!/usr/bin/env bash
# Real filtered source archive, with core and opt-in geometry consumers.
set -euo pipefail
root="$(git rev-parse --show-toplevel)"
compiler="${DC:-dmd}"
archive_ref="${GIT_ARCHIVE_REF:-HEAD}"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$scratch/package" "$scratch/consumer/source"
git -C "$root" archive "$archive_ref" | tar -xf - -C "$scratch/package"
cp "$root/tests/contours/source/app.d" "$scratch/consumer/source/app.d"
test ! -d "$scratch/package/tests"
test -f "$scratch/package/source/imagery/contours.d"
test -f "$scratch/package/source/imagery/contour_geometry.d"
for configuration in no-io geometry; do
cat > "$scratch/consumer/dub.sdl" <<DUB
name "imagery-external-contours"
targetType "executable"
dependency "imagery-d" path="../package"
subConfiguration "imagery-d" "$configuration"
DUB
if [[ "$configuration" == geometry ]]; then
    echo 'versions "ContourGeometryTest"' >> "$scratch/consumer/dub.sdl"
fi
(cd "$scratch/consumer"; dub upgrade; dub run --compiler="$compiler" --build="${1:-release}" --force)
done
echo "CONTOURS_ARCHIVE=PASS; compiler=$compiler build=${1:-release}"
