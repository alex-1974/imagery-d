#!/usr/bin/env python3
"""Normal-release mask family costs with semantic preflight and native controls."""
import argparse,hashlib,json,os,platform,statistics,subprocess,time
from pathlib import Path
import numpy as np
import scipy
from scipy import ndimage
import skimage
from skimage.morphology import thin,reconstruction
p=argparse.ArgumentParser(description=__doc__);p.add_argument('consumer',type=Path);p.add_argument('--output',type=Path,required=True);a=p.parse_args()
records=json.loads(subprocess.check_output([str(a.consumer.resolve()),'--benchmark'],text=True))
h,w=96,128;yy,xx=np.indices((h,w));dx=xx-64;dy=yy-48
value=((dx*dx+dy*dy<32*32)&(dx*dx+dy*dy>6*6))|((xx*17+yy*31)%89==0)
marker=value&(xx==64)&(yy==32);footprint=ndimage.generate_binary_structure(2,1)
def binary(out):return np.array([out.astype(np.uint8)*255,np.full(value.shape,255,np.uint8)])
def distance():
 d,i=ndimage.distance_transform_edt(value,sampling=[1,2],return_indices=True)
 return np.array([d,i[1],i[0],np.ones_like(d)])
def cleanup():
 labels,_=ndimage.label(value,np.ones((3,3)));counts=np.bincount(labels.ravel());out=value&(counts[labels]>=3)
 labels,_=ndimage.label(~out,footprint);counts=np.bincount(labels.ravel());keep=counts<=4
 keep[np.unique(np.concatenate([labels[0],labels[-1],labels[:,0],labels[:,-1]]))]=False;keep[0]=False
 out|=keep[labels];return binary(out)
def reconstruct():return binary(reconstruction(marker.astype(float),value.astype(float),footprint=np.ones((3,3)))!=0)
controls={'distance':distance,'thin':lambda:binary(thin(value)),'cleanup':cleanup,'reconstruct':reconstruct,'morph':lambda:binary(ndimage.binary_opening(value,structure=footprint,border_value=0))}
for r in records:
 actual=np.array(r.pop('output')['values']).reshape((-1,h,w));expected=controls[r['kind']]()
 if r['kind']=='distance':
  np.testing.assert_allclose(actual[0],expected[0],rtol=5e-16,atol=0);np.testing.assert_array_equal(actual[3],expected[3])
  nx,ny=actual[1].astype(int),actual[2].astype(int);assert np.all(~value[ny,nx]);np.testing.assert_allclose(actual[0],np.hypot((xx-nx)*2,yy-ny),rtol=5e-16,atol=0)
 else:np.testing.assert_array_equal(actual,expected)
 rounds=[]
 for i in range(8):
  start=time.perf_counter_ns();out=controls[r['kind']]();elapsed=(time.perf_counter_ns()-start)/1e6
  if i>=3:rounds.append(elapsed)
  del out
 r['reference_rounds_ms']=rounds;r['reference_median_ms']=statistics.median(rounds);r['D_over_reference']=r['median_ms']/r['reference_median_ms']
report=dict(date='2026-12-07',baseline=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip(),compiler='LDC 1.43.0 ordinary DUB release, bounds checks at safe boundaries; no ISA override',consumer_sha256=hashlib.sha256(a.consumer.read_bytes()).hexdigest(),source_sha256=hashlib.sha256(Path('source/imagery/mask_topology.d').read_bytes()).hexdigest(),cpu=next(s.split(':',1)[1].strip() for s in Path('/proc/cpuinfo').read_text().splitlines() if s.startswith('model name')),platform=platform.platform(),affinity=sorted(os.sched_getaffinity(0)),frequency_control='host defaults, no thermal/frequency lock',warmups=3,measured_rounds=5,workload='128x96 padded interleaved byte value/validity; annulus plus sparse isolated pixels; all available; anisotropic spacing x2 y1; cleanup min3/hole4, 8/4 connectivity; Guo-Hall; 8-connected reconstruction; cross opening; false outside',reference=dict(numpy=np.__version__,scipy=scipy.__version__,skimage=skimage.__version__,scope='Native algorithms plus result plane materialization. Includes labels/counts for cleanup, typed conversion for reconstruction and distance/indices conversion. Reference distance nearest tie differs; preflight verifies distance and provenance laws, exhaustive separate exact oracle verifies canonical tie.'),allocation_scope='D GC bytes exclude malloc-owned result pixel payload (reported separately), runtime/allocator metadata and stacks. Work payload is conservative admitted explicit storage, not peak RSS; no zero-allocation claim. All operations here are call-local, no prepared/reuse speedup claimed.',results=records)
a.output.write_text(json.dumps(report,indent=2)+'\n');print('MASK_TOPOLOGY_BENCHMARK=PASS');print(json.dumps([{k:r[k] for k in ('kind','median_ms','reference_median_ms','D_over_reference','work_payload_bytes','gc_bytes_per_round')} for r in records],indent=2))
