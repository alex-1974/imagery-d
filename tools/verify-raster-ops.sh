#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"
"${DUB:-dub}" run --root=tests/raster_ops --compiler="${DC:-dmd}" --build="${RASTER_OPS_BUILD:-debug}"
