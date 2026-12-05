#!/usr/bin/env python3
"""Measure public owned resize and aligned Pillow 12.3.0 scalar-F resampling."""
import argparse
import json
from pathlib import Path
import platform
import statistics
import subprocess
import time
import numpy as np
import PIL
from PIL import Image

p=argparse.ArgumentParser();p.add_argument('executable',type=Path);p.add_argument('--output',type=Path,required=True);a=p.parse_args()
assert PIL.__version__=='12.3.0'
r=json.loads(subprocess.check_output([str(a.executable.resolve()),'--benchmark'],text=True))
for case in r:
    w,h,c=case['source'];tw,th=case['target']
    if c!=1:continue
    y,x=np.indices((h,w));v=((x*17+y*31)%256/255).astype(np.float32)
    source=Image.fromarray(v);times=[]
    for i in range(13):
        start=time.perf_counter_ns();out=source.resize((tw,th),Image.Resampling.LANCZOS);elapsed=(time.perf_counter_ns()-start)/1e6
        if i>=3:times.append(elapsed)
    case['pillow_f_median_ms']=statistics.median(times)
    case['prepared_over_pillow']=case['prepared_median_ms']/case['pillow_f_median_ms']
    case['comparison']='Same F32 scalar source/target, Lanczos3 AA, boundary truncation/renormalization. Pillow F32 intermediate vs imagery F64 intermediate and final F32; owned outputs in both. Fixture creation, plan prep and JSON excluded from prepared timing.'
cpu=next((x.split(':',1)[1].strip() for x in Path('/proc/cpuinfo').read_text().splitlines() if x.startswith('model name')),'unknown')
report=dict(cpu=cpu,platform=platform.platform(),pillow=PIL.__version__,numpy=np.__version__,cases=r)
a.output.parent.mkdir(parents=True,exist_ok=True);a.output.write_text(json.dumps(report,indent=2)+'\n');print(json.dumps(report,indent=2))
