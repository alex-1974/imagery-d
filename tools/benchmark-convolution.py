#!/usr/bin/env python3
"""Run normal-build imagery and comparable double-intermediate SciPy families."""
import argparse
import hashlib
import json
import os
import platform
import statistics
import subprocess
import time
from pathlib import Path
import numpy as np
import scipy
from scipy import ndimage

p=argparse.ArgumentParser(description=__doc__)
p.add_argument('consumer',type=Path)
p.add_argument('--output',type=Path,required=True)
a=p.parse_args()
assert scipy.__version__=='1.17.1'
# Same padded interleaved float input and all-plane owned output as the D driver.
y,x,c=np.indices((192,256,3))
backing=np.zeros((192,256*3+3),dtype=np.float32)
backing[:,:256*3]=(((17*x+31*y+47*c)%256)/255).astype(np.float32).reshape(192,256*3)
source=backing[:,:256*3].reshape(192,256,3)
Y=np.array([87098/409605,175762/245763,12673/175545])

def prepare(kind,n):
    if kind.startswith('direct'):return np.full((n,n),1/(n*n),dtype=np.float64)
    if kind.startswith('separable'):return np.full(n,1/n,dtype=np.float64)
    z=np.arange(-(n//2),n//2+1,dtype=float);k=np.exp(-.5*z*z);return k/k.sum()

def run(kind,k):
    output=source.copy()
    if kind=='copy':return output
    if kind in ('direct','separable','direct-explicit','separable-explicit'):
        data=source[:,:,0].astype(np.float64)
        if kind.startswith('direct'):result=ndimage.correlate(data,k,mode='nearest')
        else:result=ndimage.correlate1d(ndimage.correlate1d(data,k,axis=1,mode='nearest'),k,axis=0,mode='nearest')
        output[:,:,0]=result
    else:
        data=source.astype(np.float64)
        if kind=='unsharp-luminance':
            rgb=np.where(data<=.04045,data/12.92,((data+.055)/1.055)**2.4)
            original=rgb@Y
        else:original=data
        filtered=ndimage.correlate1d(ndimage.correlate1d(original,k,axis=1,mode='nearest'),k,axis=0,mode='nearest')
        if kind=='unsharp-luminance':
            desired=np.clip(original+1.5*(original-filtered),0,1)
            ratio=np.divide(desired,original,out=np.zeros_like(desired),where=original>0)
            linear=np.clip(rgb*ratio[:,:,None],0,1)
            result=np.where(linear<=.0031308,12.92*linear,1.055*linear**(1/2.4)-.055)
        else:result=original+1.5*(original-filtered)
        output[:]=result
    return output

# D executable first completes a separate normal build; no Python build flags.
measured=json.loads(subprocess.check_output([str(a.consumer.resolve()),'--benchmark'],text=True))
controls=[]
for kind in ['direct','separable','unsharp-channels','unsharp-luminance','direct-explicit','separable-explicit','copy']:
    for n in [3,7,15]:
        if kind=='copy' and n!=3:continue
        t=time.perf_counter_ns();k=prepare(kind,n);prep=(time.perf_counter_ns()-t)/1e6
        for one_shot in [False,True]:
            rounds=[];checksum=0
            for i in range(8):
                t=time.perf_counter_ns();v=run(kind,prepare(kind,n) if one_shot else k)
                elapsed=(time.perf_counter_ns()-t)/1e6
                checksum+=float(v[96,128,0])
                if i>=3:rounds.append(elapsed)
            target=next(q for q in measured if q['kind']==kind and q['kernel']==n and q['one_shot']==one_shot)
            assert abs(checksum-target['checksum'])<1e-5,(kind,n,checksum,target['checksum'])
            controls.append(dict(kind=kind,kernel=n,one_shot=one_shot,rounds_ms=rounds,median_ms=statistics.median(rounds),prepare_ms=prep,checksum=checksum,imagery_to_scipy=target['median_ms']/statistics.median(rounds)))
report=dict(schema=1,date='2026-12-06',baseline='26e9605b9a9c5d10637ae6bb255746152d7ca64a',compiler='LDC 1.43.0',build='DUB release: optimize, releaseMode, inline, bounds checks in safe code; no manual bounds override',source_sha256=hashlib.sha256(Path('source/imagery/convolution.d').read_bytes()).hexdigest(),platform=platform.platform(),cpu=next(line.split(':',1)[1].strip() for line in Path('/proc/cpuinfo').read_text().splitlines() if line.startswith('model name')),affinity=sorted(os.sched_getaffinity(0)),frequency_control='host defaults, no manual governor or turbo control',python=platform.python_version(),numpy=np.__version__,scipy=scipy.__version__,warmups=3,measured_rounds=5,domain='256x192 interleaved padded float32 RGB; double coefficients/intermediates; nearest border; owned float32 output all 3 planes. Convolution edits first plane; unsharp edits RGB, amount 1.5, threshold 0, sigma 1. Exact checksum preflight plus independent oracle separately.',memory='D reports retained workspace/plan and new result payload, GC allocated bytes separately; excludes malloc header/GC overhead, discarded unreclaimed blocks and Python temporaries; not RSS. One-shot workspace field records corresponding prepared scratch requirement.',imagery=measured,scipy_control=controls)
a.output.parent.mkdir(parents=True,exist_ok=True);a.output.write_text(json.dumps(report,indent=2)+'\n')
print('CONVOLUTION_BENCHMARK=PASS',a.output)
for q in controls:
    if not q['one_shot']:print(q['kind'],q['kernel'],round(q['imagery_to_scipy'],2))
