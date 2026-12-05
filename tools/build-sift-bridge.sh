#!/usr/bin/env bash
# Explicit opt-in build. No downloads or global OpenCV/thread configuration.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
mkdir -p "$root/build/native"
if [[ -n "${OPENCV_CFLAGS:-}" ]]; then
    read -r -a includes <<< "$OPENCV_CFLAGS"
else
    read -r -a includes <<< "$(pkg-config --cflags opencv4)"
fi
"${CXX:-c++}" -std=c++11 -O2 -fPIC -Wall -Wextra -Werror \
    "${includes[@]}" -c "$root/native/sift_bridge.cpp" -o "$root/build/native/sift_bridge.o"
"${AR:-ar}" rcs "$root/build/native/libimagery_sift.a" "$root/build/native/sift_bridge.o"
