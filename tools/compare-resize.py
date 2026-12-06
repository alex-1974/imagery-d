#!/usr/bin/env python3
"""Balanced ordinary-release baseline/candidate timing with aligned Pillow controls."""
import argparse
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import platform
import statistics
import subprocess
import tempfile
import time
import numpy as np
import PIL
from PIL import Image

ROOT=Path(__file__).resolve().parent.parent
p=argparse.ArgumentParser(description=__doc__)
p.add_argument('baseline',type=Path);p.add_argument('candidate',type=Path)
p.add_argument('--baseline-ref',default='2a74b27d360f3a78db824c639d00328dee854d36');p.add_argument('--candidate-ref',required=True)
p.add_argument('--cycles',type=int,default=4);p.add_argument('--cpu',type=int);p.add_argument('--output',type=Path,required=True)
a=p.parse_args();assert a.cycles>=4 and a.cycles%2==0
assert PIL.__version__=='12.3.0',PIL.__version__
if a.cpu is not None:os.sched_setaffinity(0,{a.cpu})
executables={name:path.resolve() for name,path in [('baseline',a.baseline),('candidate',a.candidate)]}
# Exact old/new result comparison supplements the independent tolerance gates.
spec=importlib.util.spec_from_file_location('reference',ROOT/'tools/verify-resize-reference.py');reference=importlib.util.module_from_spec(spec);spec.loader.exec_module(reference)
requests=list(reference.cases())
with tempfile.TemporaryDirectory() as tmp:
    path=Path(tmp)/'cases.json';path.write_text(json.dumps(requests))
    outputs={k:json.loads(subprocess.check_output([str(v),str(path)],text=True)) for k,v in executables.items()}
assert outputs['baseline']==outputs['candidate'],'Baseline/candidate reference outputs differ'
for executable in executables.values():
    subprocess.run([str(executable)],check=True,stdout=subprocess.DEVNULL)
    subprocess.run(['python3',str(ROOT/'tools/verify-resize-reference.py'),str(executable)],check=True,stdout=subprocess.DEVNULL)

def pillow_cases():
    result=[]
    for name,w,h,tw,th,c in [('scalar-f32-down',1024,768,256,192,1),('scalar-f32-up',256,192,768,576,1),('linear-premultiplied-rgba32-down',1024,768,256,192,4)]:
        y,x=np.indices((h,w));v=np.stack([((x*17+y*31+ch*47)%256/255).astype(np.float32) for ch in range(c)])
        if c==4:v[:3]=(v[:3].astype(float)*v[3:4].astype(float)).astype(np.float32)
        images=[Image.fromarray(plane) for plane in v];times=[];checksum=0.
        for i in range(13):
            start=time.perf_counter_ns()
            if c==1:out=images[0].resize((tw,th),Image.Resampling.LANCZOS)
            else:
                out=np.stack([np.asarray(im.resize((tw,th),Image.Resampling.LANCZOS)) for im in images])
                out[3]=np.clip(out[3],0,1);out[:3]=np.clip(out[:3],0,out[3:4])
            elapsed=(time.perf_counter_ns()-start)/1e6
            checksum+=float(np.asarray(out)[th//2,tw//2] if c==1 else out[0,th//2,tw//2])
            if i>=3:times.append(elapsed)
        result.append(dict(name=name,median_ms=statistics.median(times),rounds_ms=times,checksum=checksum))
    return result

cycles=[]
for i in range(a.cycles):
    cycle=dict(index=i,order=['baseline','candidate'] if i%2==0 else ['candidate','baseline'])
    if i%2==0:cycle['pillow']=pillow_cases()
    for kind in cycle['order']:
        cycle[kind]=json.loads(subprocess.check_output([str(executables[kind]),'--benchmark'],text=True))
    if i%2:cycle['pillow']=pillow_cases()
    for reference_case in cycle['pillow']:
        for kind in executables:
            actual=next(case for case in cycle[kind] if case['name']==reference_case['name'])
            assert abs(actual['checksum']/17-reference_case['checksum']/13)<2e-6,(kind,actual['name'],'Pillow input/center mismatch')
    cycles.append(cycle)
summary=[]
for index,case in enumerate(cycles[0]['baseline']):
    name=case['name'];med={k:statistics.median(c[k][index]['prepared_median_ms'] for c in cycles) for k in executables}
    one_shot={k:statistics.median(c[k][index]['one_shot_median_ms'] for c in cycles) for k in executables}
    r=dict(name=name,prepared_median_ms=med,one_shot_median_ms=one_shot,speedup=med['baseline']/med['candidate'])
    r['prepared_ms_by_cycle']={k:[c[k][index]['prepared_median_ms'] for c in cycles] for k in executables}
    r['payload']={k:{field:cycles[0][k][index][field] for field in ('plan_bytes','workspace_bytes','result_bytes','gc_bytes_per_prepared')} for k in executables}
    refs=[x['median_ms'] for c in cycles for x in c['pillow'] if x['name']==name]
    if refs:r['pillow_median_ms']=statistics.median(refs);r['candidate_over_pillow']=med['candidate']/r['pillow_median_ms']
    summary.append(r)
report=dict(baseline_ref=a.baseline_ref,candidate_ref=a.candidate_ref,compiler='LDC 1.43.0',build='DUB release/no-io, portable default CPU, no fast-math or boundscheck override',affinity=sorted(os.sched_getaffinity(0)),frequency_control='No governor/turbo/frequency lock',platform=platform.platform(),cpu=next(x.split(':',1)[1].strip() for x in Path('/proc/cpuinfo').read_text().splitlines() if x.startswith('model name')),pillow=PIL.__version__,numpy=np.__version__,binary_sha256={k:hashlib.sha256(v.read_bytes()).hexdigest() for k,v in executables.items()},semantic_preflight=dict(exact_cases=len(requests),independent_oracle='both binaries pass',consumer='both binaries pass'),comparison='Same grids, Lanczos3 AA and truncated normalized borders. Pillow F32 intermediate vs imagery F64. Premultiplied linear RGBA uses four Pillow F planes, an owned stack and final cone clipping. Source preparation excluded in both. D includes admission, owner allocation and conversion; no encoded-RGBA timing substituted.',cycles=cycles,summary=summary)
a.output.parent.mkdir(parents=True,exist_ok=True);a.output.write_text(json.dumps(report,indent=2)+'\n')
print(json.dumps(summary,indent=2))
