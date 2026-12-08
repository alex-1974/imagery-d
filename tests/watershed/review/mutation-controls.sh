#!/bin/bash
set -euo pipefail
source /tmp/imagery-watershed-core-review/imports.sh
python3 - <<'PY'
from pathlib import Path
r=Path('/tmp/imagery-watershed-core-review');src=(r/'snapshot/source/imagery/watershed.d').read_text()
changes={
'reverse_fifo':('a.serial<b.serial','a.serial>b.serial'),
'unbounded_lower_level':('max(node.level,values[j])','values[j]'),
'ignore_protected_conflicts':('labels[j]!=0&&labels[j]!=node.label','labels[j]!=0&&labels[j]!=node.label&&!(flags[j]&2)'),
'short_heap':('heap=new FloodNode[n]','heap=new FloodNode[n-1]')}
for name,(before,after) in changes.items():
 assert src.count(before)==1,(name,src.count(before))
 p=r/'mutations'/name/'imagery/watershed.d';p.parent.mkdir(parents=True,exist_ok=True);p.write_text(src.replace(before,after))
PY
for name in reverse_fifo unbounded_lower_level ignore_protected_conflicts short_heap; do
 dmd -i -de -O -release -inline -boundscheck=on -preview=dip1000 -I="$review_dir/mutations/$name" "${inc[@]}" "$review_dir/core.d" -of="$review_dir/mutant-$name" > "$review_dir/mutant-$name-build.log" 2>&1
 code=0
 "$review_dir/mutant-$name" > "$review_dir/mutant-$name-run.log" 2>&1 || code=$?
 echo "$name status=$code"
 [[ $code != 0 ]]
done
