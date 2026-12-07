#!/usr/bin/env python3
"""Normal-release color costs, copied plan preparation and prepared native controls."""
import argparse,hashlib,importlib.util,json,os,platform,statistics,subprocess,time
from pathlib import Path
import numpy as np
import scipy
from scipy.interpolate import RegularGridInterpolator
spec=importlib.util.spec_from_file_location('reference',Path(__file__).with_name('verify-color-ops.py'));reference=importlib.util.module_from_spec(spec);spec.loader.exec_module(reference)
p=argparse.ArgumentParser(description=__doc__);p.add_argument('consumer',type=Path);p.add_argument('--output',type=Path,required=True);a=p.parse_args()
records=json.loads(subprocess.check_output([str(a.consumer.resolve()),'--benchmark'],text=True))
def prepare(q):
 if q['kind']=='lut':
  tables=[np.array(t,copy=True) for t in q['tables']];assert all(np.all(np.isfinite(t)) for t in tables)
  for t in tables:t.flags.writeable=False
  return {'tables':tables}
 if q['kind']=='cube':
  edge=q['edge'];table=np.array(q['table'],copy=True).reshape(edge,edge,edge,3);assert np.all(np.isfinite(table));table.flags.writeable=False
  return {'cube':RegularGridInterpolator((np.linspace(0,1,edge),)*3,table,bounds_error=True)}
 if q['kind']=='pseudo':
  table=np.array(q['palette'],copy=True).reshape(-1,4);assert np.all(np.isfinite(table)&(table>=0)&(table<=1));table[:,:3]=reference.decode(table[:,:3])*table[:,3:4];table.flags.writeable=False;return {'palette':table}
 return {}
def measured(call):
 rounds=[]
 for i in range(8):
  start=time.perf_counter_ns();result=call();elapsed=(time.perf_counter_ns()-start)/1e6
  if i>=3:rounds.append(elapsed)
  del result
 return rounds
for r in records:
 q=r.pop('request');actual=np.array(r.pop('output')['values']);expected=reference.reference(q);assert not isinstance(expected,dict)
 np.testing.assert_allclose(actual,expected,rtol=0,atol=6e-8)
 r['checksum']=float(actual.sum());r['reference_checksum']=float(expected.sum())
 # Cache borrowed input arrays outside timing; output creation remains inside.
 q['values']=np.asarray(q['values'],np.float32);q['coverage']=np.asarray(q['coverage'],np.uint8);q['validity']=np.asarray(q['validity'],np.uint8)
 if q['kind']=='lut':q['tables']=[np.asarray(t) for t in q['tables']]
 if q['kind']=='cube':q['table']=np.asarray(q['table'])
 if q['kind']=='pseudo':q['palette']=np.asarray(q['palette'])
 prepared=prepare(q);prep_rounds=measured(lambda:prepare(q)) if q['kind']!='correct' else [0.]*5
 rounds=measured(lambda:reference.reference(q,prepare(q) if r['one_shot'] else prepared))
 r['reference_rounds_ms']=rounds;r['reference_median_ms']=statistics.median(rounds);r['reference_preparation_rounds_ms']=prep_rounds;r['reference_preparation_ms']=statistics.median(prep_rounds);r['D_over_reference']=r['median_ms']/r['reference_median_ms']
for kind in ['lut','cube','pseudo']:
 reused=next(r for r in records if r['kind']==kind and not r['one_shot']);one=next(r for r in records if r['kind']==kind and r['one_shot']);delta=one['median_ms']-reused['median_ms'];reused['observed_break_even_reuses']=reused['preparation_ms']/delta if delta>0 else None
 reused['break_even_scope']='Arithmetic estimate only; five-round noise and unpaired mode movement can dominate small preparation deltas. No guaranteed speedup.'
report=dict(date='2026-12-07',baseline=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip(),source_sha256=hashlib.sha256(Path('source/imagery/color_ops.d').read_bytes()).hexdigest(),consumer_sha256=hashlib.sha256(a.consumer.read_bytes()).hexdigest(),compiler='LDC 1.43.0 ordinary DUB release, no bounds or ISA override',cpu=next(s.split(':',1)[1].strip() for s in Path('/proc/cpuinfo').read_text().splitlines() if s.startswith('model name')),platform=platform.platform(),affinity=sorted(os.sched_getaffinity(0)),frequency_control='host defaults, no thermal/frequency lock',threads=dict(OPENBLAS_NUM_THREADS=os.environ.get('OPENBLAS_NUM_THREADS'),OMP_NUM_THREADS=os.environ.get('OMP_NUM_THREADS')),warmups=3,measured_rounds=5,workload='128x96 padded interleaved Float32 straight-sRGB RGBA, source alpha preserved; all available/full coverage; OKLab correction, shared256-node numeric LUT,17-cubed linear RGB LUT,256-entry linear-premultiplied palette',reference=dict(numpy=np.__version__,scipy=scipy.__version__,scope='W3C vector matrix/transfer formulas, NumPy interpolation and SciPy RegularGridInterpolator, double arithmetic and Float32 outputs. Borrowed source arrays/prepared interpolation/palette outside reused timing; source shape/domain/coverage and output materialization inside. Dense planar source versus padded/interleaved D view; no raster-d lease, budget or cancellation admission in native control.'),allocation_scope='GC bytes exclude separately reported malloc result pixels, retained source/plans and runtime overhead. No dynamic pixel scratch in application; no zero-allocation/RSS claim. Preparation is a separate copied immutable-payload cost.',results=records)
a.output.write_text(json.dumps(report,indent=2)+'\n');print('COLOR_OPS_BENCHMARK=PASS');print(json.dumps([{k:r[k] for k in ('kind','one_shot','median_ms','preparation_ms','reference_median_ms','D_over_reference')} for r in records],indent=2))
