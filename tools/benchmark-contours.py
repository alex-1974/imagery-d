#!/usr/bin/env python3
"""Normal-release contour costs against compiled GEOS/scikit-image controls."""
import argparse,hashlib,importlib.util,json,os,platform,statistics,subprocess,time
from pathlib import Path
import numpy as np
import scipy,skimage,shapely
from shapely import box,union_all,LineString,is_valid
from skimage.measure import find_contours

def load(name):
 s=importlib.util.spec_from_file_location(name,Path(__file__).with_name(name+'.py'));m=importlib.util.module_from_spec(s);s.loader.exec_module(m);return m
cells=load('verify-contours');isolines=load('verify-isolines')
p=argparse.ArgumentParser(description=__doc__);p.add_argument('consumer',type=Path);p.add_argument('--output',type=Path,required=True);args=p.parse_args()
records=json.loads(subprocess.check_output([str(args.consumer.resolve()),'--benchmark'],text=True))
for r in records:
 q=r.pop('request');output=r.pop('output');a=np.array(q['values']).reshape(q['h'],q['w'])
 if r['kind']=='isoline':
  isolines.check(q,output)
  def call():
   values=np.array(a,dtype=np.float64,copy=True)
   assert np.all(np.isfinite(values))
   curves=find_contours(values,q['level'],fully_connected='low',positive_orientation='low')
   points=[];metadata=[]
   for curve in curves:
    vertices=isolines.compact(curve[:,::-1]);assert vertices is not None
    closed=np.array_equal(vertices[0],vertices[-1]);shifted=vertices-vertices[0]
    length=np.linalg.norm(np.diff(vertices,axis=0),axis=1).sum()
    area=.5*np.sum(shifted[:-1,0]*shifted[1:,1]-shifted[1:,0]*shifted[:-1,1]) if closed else 0.
    metadata.append((closed,length,area,*vertices.min(axis=0),*vertices.max(axis=0)))
    vertices.flags.writeable=False;points.append(vertices)
   return points,metadata
 elif r['kind']=='geometry':
  # Preparation outside timing, as for the immutable D contour input.
  request=q.copy();request.pop('tolerance')
  with __import__('tempfile').TemporaryDirectory() as tmp:
   f=Path(tmp)/'source.json';f.write_text(json.dumps([request]));raw=json.loads(subprocess.check_output([str(args.consumer.resolve()),str(f)],text=True))[0]
  paths=[LineString(v['vertices']) for v in raw['paths']]
  def call():
   curves=[p.simplify(q['tolerance'],preserve_topology=False) for p in paths]
   validity=[is_valid(p) for p in curves]
   return curves,validity
 else:
  cells.check(q,output)
  # Native union consumes prebuilt unit-cell polygons outside timing. Building
  # this dense input is separately timed; this provider does not preserve the
  # image extractor's 4/8 digital weak-contact/path/label hierarchy semantics.
  start=time.perf_counter_ns();groups=[]
  for label in sorted(set(a.ravel())-{0}):
   yy,xx=np.where(a==label);groups.append(box(xx-.5,yy-.5,xx+.5,yy+.5))
  r['reference_input_preparation_ms']=(time.perf_counter_ns()-start)/1e6
  def call():return [union_all(group).boundary for group in groups]
 rounds=[]
 for i in range(8):
  start=time.perf_counter_ns();result=call();elapsed=(time.perf_counter_ns()-start)/1e6
  if i>=3:rounds.append(elapsed)
  del result
 r['reference_rounds_ms']=rounds;r['reference_median_ms']=statistics.median(rounds);r['D_over_reference']=r['median_ms']/r['reference_median_ms']
 r['reference_scope']={'mask':'GEOS union of prebuilt member-cell boxes and boundary, no digital hierarchy', 'labels':'per-label GEOS union of prebuilt member-cell boxes and boundary, no digital hierarchy', 'isoline':'float64 snapshot + finite validation, scikit-image marching squares with matching orientation/connectivity/level, compact/canonical copied read-only vertices, closure/Euclidean length/signed area/bounds metadata; dense input, no arbitrary raster checks or budget/cancel policy', 'geometry':'GEOS simplify then LineString is_valid, weaker than geo individual closed-ring validity; no fallback or source metrics'}[r['kind']]
report=dict(date='2026-12-07',revision=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip(),source_sha256={f:hashlib.sha256(Path(f).read_bytes()).hexdigest() for f in ['source/imagery/contours.d','source/imagery/contour_geometry.d']},compiler='LDC 1.43.0 ordinary DUB release; default portable ISA/bounds',cpu=next(s.split(':',1)[1].strip() for s in Path('/proc/cpuinfo').read_text().splitlines() if s.startswith('model name')),platform=platform.platform(),affinity=sorted(os.sched_getaffinity(0)),frequency_control='host defaults, no thermal/frequency lock',threads={k:os.environ.get(k) for k in ['OPENBLAS_NUM_THREADS','OMP_NUM_THREADS']},warmups=3,measured_rounds=5,workload='128x96 padded one-plane sources, 16 holed rectangles with shared binary or distinct uint labels; radial raw double scalar level400.5; reused immutable contour input for tolerance0.8',versions=dict(numpy=np.__version__,scipy=scipy.__version__,skimage=skimage.__version__,shapely=shapely.__version__,geos=shapely.geos_version_string),allocation_scope='GC delta includes immutable geometry, snapshots/maps/staging/provider arrays and metadata; not RSS. Source malloc and retained geometry input reported separately. Native controls use dense arrays/GEOS geometry and do not implement raster leases, admission/cancellation or all image topology/validation policies.',results=records)
args.output.write_text(json.dumps(report,indent=2)+'\n');print(json.dumps([{k:r[k] for k in ['kind','median_ms','reference_median_ms','D_over_reference']} for r in records],indent=2))
