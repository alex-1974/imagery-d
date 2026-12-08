#!/usr/bin/env python3
"""Ordinary-release marker flooding and scoped mature-provider cost controls."""
import argparse,hashlib,importlib.util,json,os,platform,statistics,subprocess,time
from pathlib import Path
import numpy as np
import scipy,skimage
from scipy import ndimage
from skimage.segmentation import watershed
s=importlib.util.spec_from_file_location('reference',Path(__file__).with_name('verify-watershed.py'));reference=importlib.util.module_from_spec(s);s.loader.exec_module(reference)
p=argparse.ArgumentParser(description=__doc__);p.add_argument('consumer',type=Path);p.add_argument('--output',type=Path,required=True);args=p.parse_args()
records=json.loads(subprocess.check_output([str(args.consumer.resolve()),'--benchmark'],text=True))
for r in records:
 q=r.pop('request');output=r.pop('output');expected=reference.check(q,output)
 shape=(q['h'],q['w']);a=np.array(q['values']).reshape(shape);markers=np.array(q['markers'],np.int64).reshape(shape);valid=np.array(q['validity'],bool).reshape(shape)
 native=watershed(a,markers,connectivity=1,mask=valid,watershed_line=r['lines']);r['mature_label_identity']=bool(np.array_equal(native,expected[0]))
 if not r['lines']:assert r['mature_label_identity'],'benchmark no-line seed priorities should uniquely align'
 rounds=[]
 for i in range(8):
  start=time.perf_counter_ns();result=watershed(a,markers,connectivity=1,mask=valid,watershed_line=r['lines']);elapsed=(time.perf_counter_ns()-start)/1e6
  if i>=3:rounds.append(elapsed)
  del result
 r['reference_rounds_ms']=rounds;r['reference_median_ms']=statistics.median(rounds);r['D_over_reference']=r['median_ms']/r['reference_median_ms']
 r['reference_scope']='scikit-image dense float64 elevation/int64 marker input; one label output, no explicit result/work budget, arbitrary raster layout or cancellation. '+('Different watershed_line algorithm/queue policy; context cost only, not equivalent label work.' if r['lines'] else 'Matching flood/unique initial priorities, exact benchmark labels verified; D additionally emits separate availability/ridge planes.')
report=dict(date='2026-12-08',revision=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip(),source_sha256=hashlib.sha256(Path('source/imagery/watershed.d').read_bytes()).hexdigest(),compiler='LDC 1.43.0 ordinary DUB release, default portable ISA/bounds',cpu=next(s.split(':',1)[1].strip() for s in Path('/proc/cpuinfo').read_text().splitlines() if s.startswith('model name')),platform=platform.platform(),affinity=sorted(os.sched_getaffinity(0)),frequency_control='host defaults, no thermal/frequency lock',threads={k:os.environ.get(k) for k in ['OPENBLAS_NUM_THREADS','OMP_NUM_THREADS']},warmups=3,measured_rounds=5,workload='128x96 padded double elevation and uint markers, sixteen seeds with unique initial heights; full byte availability, four neighbors; both line policies',versions=dict(numpy=np.__version__,scipy=scipy.__version__,skimage=skimage.__version__),allocation_scope='Explicit 37*n scratch payload plus 12*n malloc-owned output. GC delta includes arrays and raster metadata, excludes malloc output pixels, sources, allocator overhead and RSS.',results=records)
args.output.write_text(json.dumps(report,indent=2)+'\n');print(json.dumps([{k:r[k] for k in ['lines','median_ms','reference_median_ms','D_over_reference','mature_label_identity']} for r in records],indent=2))
