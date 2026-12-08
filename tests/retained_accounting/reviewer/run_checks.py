from pathlib import Path
import subprocess, json
root = Path(__file__).parent
source = '/home/alexander/.dub/packages/raster-d/0.5.5/raster-d/source'
rows = []
def call(name, args, expected=0):
    p = subprocess.run(args, cwd=root, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    (root / (name + '.log')).write_text(p.stdout)
    ok = p.returncode == 0 if expected == 0 else p.returncode != 0
    rows.append(dict(name=name, command=args, returncode=p.returncode, expectation='success' if expected==0 else 'compile rejection', passed=ok))
    print(name, 'PASS' if ok else 'FAIL', p.stdout[-180:].strip())
    return ok
call('cc', ['cc','-c','-O2','free_witness.c','-o','free_witness.o'])
for compiler in ['dmd', 'ldc2']:
    base = [compiler,'-de','-preview=dip1000','-I'+source]
    for mode in ['debug','release']:
        name = compiler+'-'+mode
        flags = [] if mode=='debug' else ['-O','-release','-boundscheck=on']
        if compiler=='dmd' and mode=='release': flags += ['-inline']
        if call(name+'-build', base + ['-i'] + flags + ['app.d','closed_delivery.d','free_witness.o','-L=--wrap=free','-of='+str(root/name)]):
            call(name+'-run', [str(root/name)])
    for probe, expected in [('public_probe',0),('callback_negative',1),('copy_negative',1),('escape_negative',1),('borrow_negative',1),('borrow_positive',0)]:
        extra = ['closed_delivery.d'] if probe in ['copy_negative','escape_negative'] else []
        call(compiler+'-'+probe,base + ['-c',probe+'.d']+extra+['-of='+str(root/(compiler+'-'+probe+'.o'))],expected)
(root/'results.json').write_text(json.dumps(rows, indent=2)+'\n')
if not all(row['passed'] for row in rows): raise SystemExit(1)
