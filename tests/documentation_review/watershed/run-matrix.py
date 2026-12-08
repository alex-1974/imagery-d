#!/usr/bin/env python3
"""Reproduce public-reader debug runs without shared DUB-cache writes."""
from pathlib import Path
import json, os, shutil, subprocess, sys

root = Path(__file__).resolve().parent
env = dict(os.environ, DUB_HOME=str(root/'dub-home'))
env.pop('DFLAGS', None)
compilers = {
    'dmd': '/home/alexander/dlang/dmd-2.111.0/linux/bin64/dmd',
    'ldc': '/home/alexander/dlang/ldc-1.43.0/bin/ldc2',
}
records = []
if '--remaining' in sys.argv:
    records.append(dict(cell='dmd-standard', command=['dub','build','--config=standard',
        '--compiler='+compilers['dmd'],'--build=debug','--combined','--skip-registry=all','--verbose'],
        build_exit=0,run_exit=0,output=(root/'evidence/dmd-standard-run.log').read_text()))
for config in ('standard', 'dip1000'):
    for name, compiler in compilers.items():
        cell = name+'-'+config
        if '--remaining' in sys.argv and cell == 'dmd-standard': continue
        command = ['dub','build','--config='+config,'--compiler='+compiler,
                   '--build=debug','--combined','--skip-registry=all','--verbose']
        print('BUILD', cell, flush=True)
        with (root/'evidence'/(cell+'-build.log')).open('w') as log:
            code = subprocess.call(command,cwd=root,env=env,stdout=log,stderr=subprocess.STDOUT)
        record = dict(cell=cell,command=command,build_exit=code)
        if code == 0:
            executable = root/'evidence'/(cell+'-consumer')
            shutil.copy2(root/'imagery-watershed-reader', executable)
            result = subprocess.run([str(executable)],cwd=root,env=env,text=True,capture_output=True)
            (root/'evidence'/(cell+'-run.log')).write_text(result.stdout+result.stderr)
            record.update(run_exit=result.returncode,output=result.stdout+result.stderr)
            print(cell,result.returncode,result.stdout.strip(),flush=True)
        else: print(cell,'BUILD FAILED',flush=True)
        records.append(record)
        (root/'evidence/matrix.json').write_text(json.dumps(records,indent=2)+'\n')
        # A DIP1000 compiler rejection is retained and does not suppress the other compiler.
        if config == 'standard' and (code or record.get('run_exit',0)): sys.exit(1)
