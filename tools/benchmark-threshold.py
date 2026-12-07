#!/usr/bin/env python3
"""Measure ordinary-release threshold families against pinned dense references."""
import argparse
import hashlib
import json
import os
import platform
from pathlib import Path
import statistics
import subprocess
import time
import numpy as np
import scipy
from scipy import ndimage
import skimage
from skimage.filters import threshold_otsu
p=argparse.ArgumentParser(description=__doc__);p.add_argument('consumer',type=Path);p.add_argument('--output',type=Path,required=True);a=p.parse_args()
assert np.__version__=='2.5.5' and scipy.__version__=='1.18.1' and skimage.__version__=='0.26.0'
y,x,c=np.indices((192,256,3));backing=np.zeros((192,256*3+3),dtype=np.float32)
backing[:,:256*3]=(((17*x+31*y+47*c)%256)/255).astype(np.float32).reshape(192,256*3);source=backing[:,:256*3].reshape(192,256,3)
yy,xx=np.indices((192,256));availability=(13*xx+7*yy)%29!=0
wide_source=1e210+((17*xx+31*yy)%256)/255.*1e200
measured=json.loads(subprocess.check_output([str(a.consumer.resolve()),'--benchmark'],text=True))

def control(kind,radius,algorithm):
    hdr=kind.startswith('hdr-');masked=kind.startswith('masked-');luma=kind.startswith('luma-');family=kind[4:] if hdr else kind[7:] if masked else kind[5:] if luma else kind
    valid=availability if masked else None
    z=wide_source if hdr else source[:,:,0].astype(np.float64)
    if luma:
        rgb=source.astype(np.float64);linear=np.where(rgb<=.04045,rgb/12.92,((rgb+.055)/1.055)**2.4)
        z=linear@np.array([87098/409605,175762/245763,12673/175545])
    if family=='otsu':
        counts,edges=np.histogram(z,bins=256,range=(float(z.min()),float(z.max())));return float(threshold_otsu(hist=(counts,(edges[:-1]+edges[1:])/2)))
    if family=='fixed':value=np.where(z>.5,255,0).astype(np.uint8)
    else:
        side=2*radius+1
        def smooth(v):
            if family=='gaussian':return ndimage.gaussian_filter(v,2,radius=radius,mode='nearest',output=np.float64)
            if algorithm=='running':return ndimage.uniform_filter(v,side,mode='nearest',output=np.float64)
            k=np.full(side,1/side,dtype=np.float64);return ndimage.correlate1d(ndimage.correlate1d(v,k,axis=1,mode='nearest'),k,axis=0,mode='nearest')
        # A global centered/scaled reference is safe on the recorded gentle HDR
        # fixture. It is not a full-domain replacement for per-window scaling.
        anchor=z[0,0] if hdr else 0;scale=float(np.max(abs(z))) if hdr else 1
        work=(z-anchor)/scale if hdr else z
        mass=smooth(valid.astype(np.float64)) if masked else 1.
        shifted=smooth(np.where(valid,work,0))/mass if masked else smooth(work)
        mean=anchor+shifted*scale if hdr else shifted
        if family in ('sauvola','field'):
            squared=smooth(np.where(valid,work*work,0))/mass if masked else smooth(work*work)
            deviation=np.sqrt(np.maximum(0,squared-shifted*shifted))
            if hdr:deviation*=scale
            threshold=mean*(1+.2*(deviation/(1e210 if hdr else .5)-1))-(1e198 if hdr else .03)
        else:threshold=mean-(1e198 if hdr else .03)
        value=threshold if kind=='field' else np.where((z>threshold)&valid if masked else z>threshold,255,0).astype(np.uint8)
    out=np.empty((192,256,2),dtype=np.float64 if kind=='field' else np.uint8);out[:,:,0]=value;out[:,:,1]=1 if kind=='field' else np.where(valid,255,0) if masked else 255
    return out

controls=[]
for target in measured:
    kind=target['kind'];radius=target['radius'];family=kind.split('-')[-1]
    for algorithm in (['running','separable'] if family in ('mean','sauvola','field') else ['native']):
        rounds=[];checksum=0.
        for i in range(8):
            start=time.perf_counter_ns();out=control(kind,radius,algorithm);elapsed=(time.perf_counter_ns()-start)/1e6
            checksum+=out if family=='otsu' else float(out[:,:,0].sum(dtype=np.float64))
            if i>=3:rounds.append(elapsed)
        assert abs(checksum-target['checksum'])<1e-5,(kind,radius,algorithm,checksum,target['checksum'])
        controls.append(dict(kind=kind,radius=radius,one_shot=target['one_shot'],algorithm=algorithm,rounds_ms=rounds,median_ms=statistics.median(rounds),checksum=checksum,imagery_to_reference=target['median_ms']/statistics.median(rounds)))
report=dict(date='2026-12-07',baseline='36fd80d3b3cb67e70f1acedcc8ce7b427f0a59ad',source_sha256=hashlib.sha256(Path('source/imagery/threshold.d').read_bytes()).hexdigest(),compiler='LDC 1.43.0',build='ordinary DUB release: optimization, releaseMode, inline; bounds checks retained in safe code; no manual override',cpu=next(v.split(':',1)[1].strip() for v in Path('/proc/cpuinfo').read_text().splitlines() if v.startswith('model name')),platform=platform.platform(),affinity=sorted(os.sched_getaffinity(0)),frequency_control='host defaults, no manual governor/turbo change; background work not controlled',python=platform.python_version(),numpy=np.__version__,scipy=scipy.__version__,skimage=skimage.__version__,warmups=3,measured_rounds=5,domain='256x192 padded interleaved Float32 RGB, declared raw plane zero. Luma families project straight sRGB through XYZ-D65 Y (explicit RGB indices 0/1/2), including transfer conversion in timing. HDR families instead use Float64 raw values 1e210 + 1e200*(n/255), offset 1e198 and R 1e210; masked families omit (13*x+7*y)%29==0 observations.  Double working precision; two-plane interleaved byte binary/validity output or double Sauvola field/validity. Replicate borders; offset .03, sigma 2, k .2, explicit R .5. Fixed >.5; Otsu 256 uniform bins in observed [0,1].',limits='recorded work/result payload excludes scalar stack/metadata, input, allocator/GC overhead and unreachable blocks; not RSS. One-shot workspace field records corresponding prepared/reusable capacity, not its temporary allocation. Output checksum scan and timing-array allocation excluded from call timing/allocation counters.',reference_scope='SciPy/NumPy dense array conversion, local estimates and complete value/validity output included. C controls omit arbitrary borrowed layouts, exact constant certificates, strict dependency masks, cancellation and explicit admission. Running and separable algorithms are distinguished; raw-square Sauvola is only comparable on ordinary unit data; HDR uses an explicitly centered/scaled global reference valid on this fixture, not a universal local-range carrier.',imagery=measured,controls=controls)
a.output.parent.mkdir(parents=True,exist_ok=True);a.output.write_text(json.dumps(report,indent=2)+'\n')
print('THRESHOLD_BENCHMARK=PASS',a.output)
for q in controls:
    if not q['one_shot']:print(q['kind'],q['radius'],q['algorithm'],round(q['imagery_to_reference'],2))
