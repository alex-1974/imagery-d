#!/usr/bin/env python3
"""Record normal-release warp costs and equivalent dense SciPy controls."""
import argparse,hashlib,json,os,platform,statistics,subprocess,time
from pathlib import Path
import numpy as np
import scipy
from scipy import ndimage
p=argparse.ArgumentParser(description=__doc__);p.add_argument('consumer',type=Path);p.add_argument('--output',type=Path,required=True);a=p.parse_args()
assert np.__version__=='2.5.5' and scipy.__version__=='1.18.1'
imagery=json.loads(subprocess.check_output([str(a.consumer.resolve()),'--benchmark'],text=True))
y,x,c=np.indices((192,256,3));source=(((17*x+31*y+47*c)%256)/255).astype(np.float32)
matrix=np.array([[1.,.04,.3],[-.05,1.,-.2],[.0001,-.0002,1.]])
controls=[]
for d in imagery:
    if d['kind'] not in ('orient','nearest','bilinear'):continue
    rounds=[];checksum=0.
    for i in range(8):
        start=time.perf_counter_ns()
        if d['kind']=='orient':out=np.ascontiguousarray(np.rot90(source,k=-1))
        else:
            # Include inverse, target coordinate construction and complete
            # three-plane Float32 output. Use native Float32 input directly;
            # do not burden the C baseline with a redundant full double copy.
            inverse=np.linalg.inv(matrix);yy,xx=np.indices((192,256))
            denominator=inverse[2,0]*xx+inverse[2,1]*yy+inverse[2,2]
            coordinates=np.array([(inverse[1,0]*xx+inverse[1,1]*yy+inverse[1,2])/denominator,(inverse[0,0]*xx+inverse[0,1]*yy+inverse[0,2])/denominator])
            out=np.empty_like(source)
            for c in range(3):out[:,:,c]=ndimage.map_coordinates(source[:,:,c],coordinates,order=0 if d['kind']=='nearest' else 1,mode='nearest',prefilter=False)
        elapsed=(time.perf_counter_ns()-start)/1e6
        checksum+=out.sum(dtype=np.float64)
        if i>=3:rounds.append(elapsed)
    assert abs(checksum-d['checksum'])<1e-3,(d['kind'],checksum,d['checksum'])
    controls.append(dict(kind=d['kind'],one_shot=d['one_shot'],rounds_ms=rounds,median_ms=statistics.median(rounds),checksum=checksum,imagery_to_reference=d['median_ms']/statistics.median(rounds)))
r=dict(date='2026-12-07',baseline='be828ae9ef6198357f8575f3c1a2d002e1e301ef',source_sha256=hashlib.sha256(Path('source/imagery/transform.d').read_bytes()).hexdigest(),compiler='LDC 1.43.0',build='ordinary DUB release, no bounds-check override',cpu=next(v.split(':',1)[1].strip() for v in Path('/proc/cpuinfo').read_text().splitlines() if v.startswith('model name')),platform=platform.platform(),affinity=sorted(os.sched_getaffinity(0)),frequency_control='host defaults, background/thermal movement not controlled',numpy=np.__version__,scipy=scipy.__version__,warmups=3,measured_rounds=5,domain='256x192 padded interleaved Float32 RGB, independent raw planes, fixed projective grid, unit footprint, replicate border; exact clockwise orientation',reference_scope='SciPy includes inverse/coordinate construction, native Float32 input and complete interleaved Float32 output; omits arbitrary borrowed layouts, masks, admission, cancellation and exact constants. Its spline order 3 is not Catmull-Rom and is not presented as a cubic/Lanczos control.',limits='payload excludes metadata, scalar stack, allocator/GC overhead, unreachable blocks and RSS. New result owner is included in operation timing. Checksums and timing-array append are excluded.',imagery=imagery,controls=controls)
a.output.parent.mkdir(parents=True,exist_ok=True);a.output.write_text(json.dumps(r,indent=2)+'\n');print('TRANSFORM_BENCHMARK=PASS',a.output)
