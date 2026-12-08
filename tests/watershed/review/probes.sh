#!/bin/bash
set -euo pipefail
source /tmp/imagery-watershed-core-review/imports.sh
for spec in dmd2111:/home/alexander/dlang/dmd-2.111.0/linux/bin64/dmd dmd2113:/home/alexander/dlang/dmd-2.113.0/linux/bin64/dmd ldc143:/home/alexander/dlang/ldc-1.43.0/bin/ldc2; do
 name=${spec%%:*}; compiler=${spec#*:}
 for probe in canary canary_current pack_positive pack_negative public_positive public_escape public_unsupported canary_uint_flipped canary_current_uint_flipped; do
  code=0
  strict=(-de)
  if [[ $name == ldc143 && $probe == public_* ]]; then strict=(); fi
  "$compiler" -c "${strict[@]}" -preview=dip1000 "${inc[@]}" "$review_dir/$probe.d" -of="$review_dir/$probe-$name.o" > "$review_dir/$probe-$name.log" 2>&1 || code=$?
  if [[ $name == ldc143 && $probe == public_positive ]]; then ! rg -q "Deprecation:.*@safe" "$review_dir/$probe-$name.log"; fi
  echo "$name $probe status=$code"
  case "$probe" in
   public_escape|public_unsupported|canary_uint_flipped|canary_current_uint_flipped) [[ $code != 0 ]];;
   *) [[ $code == 0 ]];;
  esac
 done
 if [[ $name != dmd2111 ]]; then
  code=0
  strict=(-de)
  if [[ $name == ldc143 && $probe == public_* ]]; then strict=(); fi
  "$compiler" -c "${strict[@]}" -preview=dip1000 -I="$review_dir/safe-challenge" "${inc[@]}" "$review_dir/pack_positive.d" -of="$review_dir/safe-$name.o" > "$review_dir/safe-$name.log" 2>&1 || code=$?
  echo "$name safe_challenge status=$code"
  [[ $code != 0 ]]
 fi
done
