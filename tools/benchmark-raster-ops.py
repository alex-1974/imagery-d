#!/usr/bin/env python3
"""Measure the bounded typed raster consumer; report logical payload, not RSS."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import subprocess

ROOT = Path(__file__).resolve().parent.parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--compiler', default='ldc-1.43.0')
parser.add_argument('--dub', default='dub-dlang-baseline')
parser.add_argument('--output', type=Path, default=ROOT / 'build/raster-ops-evidence.json')
args = parser.parse_args()
build = [args.dub, 'build', '--root=tests/raster_ops', '--compiler='+args.compiler, '--build=release']
subprocess.run(build, cwd=ROOT, check=True)
cpu = min(os.sched_getaffinity(0)) if hasattr(os, 'sched_getaffinity') else None
run = [str(ROOT / 'tests/raster_ops/imagery-raster-ops-consumer'), '--bench']
if cpu is not None:
    run = ['taskset', '-c', str(cpu), *run]
report = json.loads(subprocess.check_output(run, cwd=ROOT, text=True))
files = [str(p.relative_to(ROOT)) for p in sorted((ROOT / 'source/imagery').rglob('*.d'))]
files += ['tests/raster_ops/dub.sdl', 'tests/raster_ops/dub.selections.json',
          'tests/raster_ops/source/app.d', 'tools/benchmark-raster-ops.py']
report['identity'] = dict(
    compiler=subprocess.check_output([args.compiler, '--version'], text=True),
    dub=subprocess.check_output([args.dub, '--version'], text=True).strip(),
    base_commit=subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip(),
    platform=platform.platform(), cpu_affinity=cpu, build_command=build, run_command=run,
    source_sha256={f: hashlib.sha256((ROOT / f).read_bytes()).hexdigest() for f in files})
if Path('/proc/cpuinfo').exists():
    report['identity']['cpu_model'] = next((line.split(':', 1)[1].strip()
        for line in Path('/proc/cpuinfo').read_text().splitlines() if line.startswith('model name')), 'unknown')
report['scope'] = 'Author-run convenience pipeline; 3 warmups/21 measured rounds; logical active payload upper bound excludes inputs, metadata, allocator/GC overhead and unreclaimed GC blocks. Not a prepared-kernel comparison, RSS or frame-rate guarantee.'
args.output.parent.mkdir(parents=True, exist_ok=True)
args.output.write_text(json.dumps(report, indent=2)+'\n')
print('RASTER_OPERATOR_EVIDENCE=PASS', args.output)
