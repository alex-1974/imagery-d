from pathlib import Path
import subprocess,sys
compiler=sys.argv[1];label=sys.argv[2]
for source,kind in [('probe.d','core'),('contracts.d','contracts'),('edge-cases.d','edges'),('resolved.d','resolved'),('geometry.d','geometry')]:
 name='reviewed-'+label+'-'+kind
 args=[sys.executable,'build.py',compiler,name,source,'source-reviewed']
 if kind=='geometry':args+=['geometry']
 with Path(name+'.log').open('w') as log:r=subprocess.run(args,stdout=log,stderr=subprocess.STDOUT)
 print(name+': exit='+str(r.returncode),flush=True)
 if r.returncode:raise SystemExit(r.returncode)
