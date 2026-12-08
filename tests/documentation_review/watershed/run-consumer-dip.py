#!/usr/bin/env python3
"""DIP1000 consumer/template boundary against normal-debug library objects.

This supplements, never replaces, the retained failed full-package DIP builds.
Run run-matrix.py first to supply exact normal-debug compilation recipes.
"""
from pathlib import Path
import json, os, shlex, subprocess

root = Path(__file__).resolve().parent
e = root/'evidence'
env = dict(os.environ,DUB_HOME=str(root/'dub-home'))
env.pop('DFLAGS',None)
records = []
for name, preview in [('dmd','-preview=dip1000'),('ldc','--preview=dip1000')]:
    line = next(l for l in (e/(name+'-standard-build.log')).read_text().splitlines() if 'source/app.d' in l)
    args = shlex.split(line[line.index('/home/alexander/dlang/'):])
    compiler = args[0]
    imports = [a for a in args if a.startswith('-I')]
    flags = ['-debug','-g'] if name == 'dmd' else ['-d-debug','-g']
    commands = [
        [a for a in args if a != 'source/app.d' and not a.startswith('-of')]
            + ['-of'+str(e/(name+'-normal-library.o'))],
        [compiler]+flags+[preview]+imports+['-c','source/app.d','-of'+str(e/(name+'-dip-consumer.o'))],
        [compiler,'-g','-of'+str(e/(name+'-consumer-dip-binary')),
            str(e/(name+'-dip-consumer.o')),str(e/(name+'-normal-library.o'))],
    ]
    record = dict(compiler=name,scope='DIP1000 consumer and its template instantiations; normal-debug library bodies',commands=commands,exits=[])
    for stage, command in zip(['library','consumer','link'],commands):
        print(name,stage,flush=True)
        with (e/(name+'-consumer-dip-'+stage+'.log')).open('w') as log:
            code = subprocess.call(command,cwd=root,env=env,stdout=log,stderr=subprocess.STDOUT)
        record['exits'].append(code)
        if code: break
    if not any(record['exits']):
        result = subprocess.run([str(e/(name+'-consumer-dip-binary'))],cwd=root,env=env,text=True,capture_output=True)
        (e/(name+'-consumer-dip-run.log')).write_text(result.stdout+result.stderr)
        record.update(run_exit=result.returncode,output=result.stdout+result.stderr)
        print(name,result.returncode,result.stdout.strip(),flush=True)
    records.append(record)
    (e/'consumer-dip-matrix.json').write_text(json.dumps(records,indent=2)+'\n')
