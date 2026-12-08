#!/usr/bin/env python3
"""Requalify isolated retention research; no production API or foreign refcounts."""
import argparse,json,os,subprocess,tempfile
from pathlib import Path
ROOT=Path(__file__).resolve().parent.parent
p=argparse.ArgumentParser(description=__doc__);p.add_argument('--compiler',action='append');p.add_argument('--output',type=Path,required=True);a=p.parse_args()
compilers=a.compiler or ['dmd-2.111.0','dmd-2.112.1','dmd-2.113.0','ldc-1.41.0','ldc-1.42.0','ldc-1.43.0']
a.output.mkdir(parents=True,exist_ok=True)
description=json.loads(subprocess.check_output(['dub','describe','--config=no-io','--compiler='+compilers[0]],cwd=ROOT,text=True))
imports=['-I'+str((Path(pkg['path'])/inc).resolve()) for pkg in description['packages'] for inc in pkg.get('importPaths',[])]
generation=ROOT/'tests/retained_accounting/generation';review=ROOT/'tests/retained_accounting/reviewer';records=[]
def run(name,args,cwd,expect=0):
 r=subprocess.run(args,cwd=cwd,text=True,stdout=subprocess.PIPE,stderr=subprocess.STDOUT);(a.output/(name+'.log')).write_text(r.stdout)
 passed=r.returncode==0 if expect==0 else r.returncode!=0
 if expect==0 and any('Deprecation:' in line and '@safe' in line for line in r.stdout.splitlines()):passed=False
 records.append(dict(name=name,command=args,returncode=r.returncode,expectation='success' if expect==0 else 'compile rejection',passed=passed))
 (a.output/'matrix.json').write_text(json.dumps(records,indent=2)+'\n')
 if not passed:raise RuntimeError(name+': '+r.stdout[-3000:])
for compiler in compilers:
 for mode in ['debug','release']:
  name=compiler+'-'+mode
  with tempfile.TemporaryDirectory() as tmp:
   work=Path(tmp);run(name+'-C',['cc','-c','-O2',str(generation/'free_witness.c'),'-o',str(work/'witness.o')],work)
   flags=[] if mode=='debug' else ['-O','-release','-boundscheck=on']+(['-inline'] if compiler.startswith('dmd') else [])
   args=[compiler,'-i',*(['-de'] if not compiler.startswith('ldc') else []),'-preview=dip1000',*flags,*imports,'-I'+str(generation),str(generation/'app.d'),str(generation/'owned_generation_delivery.d'),str(generation/'owned_payload_budget.d'),str(work/'witness.o'),'-L=--wrap=free','-of='+str(work/'generation')]
   run(name+'-build',args,work);run(name+'-run',[str(work/'generation')],work)
 with tempfile.TemporaryDirectory() as tmp:
  for probe in ['borrow_escape','raw_escape','copy_negative']:
   run(compiler+'-'+probe,[compiler,'-c','-i',*(['-de'] if not compiler.startswith('ldc') else []),'-preview=dip1000',*imports,'-I'+str(generation),str(generation/(probe+'.d')),'-of='+str(Path(tmp)/(probe+'.o'))],Path(tmp),expect=1)
 print(compiler+' GENERATION DEBUG/RELEASE PASS',flush=True)
print('RETAINED_ACCOUNTING_RESEARCH=PASS',flush=True)
