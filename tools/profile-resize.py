#!/usr/bin/env python3
"""Summarize opt-in phase diagnostics; optionally build an archived source ref.

Instrumentation adds clocks, output and code-generation perturbations. Use the
ordinary release benchmark to decide speed; these figures only locate work.
"""
import argparse
import collections
import json
import os
from pathlib import Path
import shutil
import statistics
import subprocess
import tempfile

ROOT=Path(__file__).resolve().parent.parent
p=argparse.ArgumentParser(description=__doc__)
p.add_argument('--executable',type=Path)
p.add_argument('--ref',help='Build the filtered git source archive with the current public benchmark consumer')
p.add_argument('--baseline-patch',action='store_true',help='Apply the retained instrumentation-only patch to the 2a74b27 baseline')
p.add_argument('--compiler',default='ldc-1.43.0')
p.add_argument('--output',type=Path,required=True)
a=p.parse_args()
if bool(a.ref)==bool(a.executable):p.error('Choose either --ref or --executable')

def run(executable):
    lines=subprocess.check_output([str(executable.resolve()),'--benchmark'],text=True).splitlines()
    groups=collections.defaultdict(list)
    for line in lines:
        if line.startswith('RESIZE_PROFILE='):
            record=json.loads(line.split('=',1)[1])
            groups[(record['sample'],record['pixels'],tuple(record['grid']))].append(record)
    assert groups,'No profile counters; build with ImageryResizeProfile'
    result=[]
    for (sample,mode,grid),records in groups.items():
        assert len(records)==17,len(records)
        row=dict(sample=sample,pixels=mode,grid=grid,prepared_rounds=records[3:10])
        row['median_ms']={key:statistics.median(r[key] for r in records[3:10])/1e6 for key in ('gather_ns','horizontal_ns','vertical_exclusive_ns','write_ns')}
        result.append(row)
    return result

if a.ref:
    a.ref=subprocess.check_output(['git','rev-parse',a.ref],cwd=ROOT,text=True).strip()
    with tempfile.TemporaryDirectory(prefix='imagery-resize-profile-') as tmp:
        root=Path(tmp);package=root/'package';consumer=root/'consumer';package.mkdir();(consumer/'source').mkdir(parents=True)
        archive=root/'source.tar'
        with archive.open('wb') as f:subprocess.run(['git','archive',a.ref],cwd=ROOT,stdout=f,check=True)
        subprocess.run(['tar','-xf',str(archive),'-C',str(package)],check=True)
        if a.baseline_patch:
            with (ROOT/'docs/benchmarks/resize-performance/baseline-profile.patch').open('rb') as f:
                subprocess.run(['patch','-p1','-d',str(package)],stdin=f,check=True,stdout=subprocess.DEVNULL)
        shutil.copyfile(ROOT/'tests/resize/source/app.d',consumer/'source/app.d')
        (consumer/'dub.sdl').write_text('name "imagery-resize-profile"\ntargetType "executable"\ndependency "imagery-d" path="../package"\nsubConfiguration "imagery-d" "no-io"\n')
        env=dict(os.environ,DFLAGS='--d-version=ImageryResizeProfile' if a.compiler.startswith('ldc') else '-version=ImageryResizeProfile')
        build=subprocess.run([os.environ.get('MATRIX_DUB','dub-dlang-baseline'),'build','--root='+str(consumer),'--compiler='+a.compiler,'--build=release'],env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
        if build.returncode:raise RuntimeError(build.stdout)
        result=run(consumer/'imagery-resize-profile')
else:result=run(a.executable)
report=dict(source_ref=a.ref,compiler=a.compiler,diagnostic='Instrumented only; per-pixel clocks perturb the vertical/write split. Not an end-to-end speed claim.',cases=result)
a.output.parent.mkdir(parents=True,exist_ok=True);a.output.write_text(json.dumps(report,indent=2)+'\n')
print(json.dumps([dict(grid=r['grid'],pixels=r['pixels'],median_ms=r['median_ms']) for r in result],indent=2))
