#!/bin/bash
set -euo pipefail
source /tmp/imagery-watershed-core-review/imports.sh
name=${1:-dmd}
case "$name" in
 dmd) dc=/home/alexander/dlang/dmd-2.111.0/linux/bin64/dmd; flags=(-de -O -release -inline);;
 ldc) dc=/home/alexander/dlang/ldc-1.43.0/bin/ldc2; flags=(-O2 -release -enable-inlining);;
esac
"$dc" --version > "$review_dir/version-$name.log"
"$dc" -i -preview=dip1000 -boundscheck=on "${flags[@]}" "${inc[@]}" "$review_dir/core.d" -of="$review_dir/core-$name" > "$review_dir/build-$name.log" 2>&1
"$review_dir/core-$name" > "$review_dir/run-$name.log" 2>&1
cat "$review_dir/run-$name.log"
