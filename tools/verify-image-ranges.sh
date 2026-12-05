#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"
# Both supported modes keep assertions active; optimized-checks also enables
# optimization/inlining. The consumer rejects accidentally disabled assertions.
"${DUB:-dub}" run --root=tests/ranges --compiler="${DC:-dmd}" --build="${RANGE_BUILD:-debug}"
