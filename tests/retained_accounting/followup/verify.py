from pathlib import Path
import subprocess, json, shutil, hashlib, concurrent.futures
root=Path(__file__).parent
repo=Path('/home/alexander/Dokumente/ChatGPT/imagery-retained-accounting')
source=repo/'tests/retained_accounting/generation'
snapshot=root/'snapshot';snapshot.mkdir(exist_ok=True)
revision='ac1df5d385d20e0b2619133a419f73ac476d5e0a'
files=subprocess.check_output(['git','-C',str(repo),'ls-tree','-r','--name-only',revision,'tests/retained_accounting/generation'],text=True).splitlines()
for name in files:
    (snapshot/Path(name).name).write_bytes(subprocess.check_output(['git','-C',str(repo),'show',revision+':'+name]))
packages={'raster-d':'0.5.5','color-d':'0.4.0','error-d':'0.4.2','euclid-core-d':'0.1.2','mir-algorithm':'3.22.5','mir-core':'1.7.4'}
imports=[]
for name,version in packages.items():
    path=Path('/home/alexander/.dub/packages')/name/version/name
    spec=json.loads((path/'dub.json').read_text())
    for inc in spec.get('importPaths',['source']):imports.append('-I'+str(path/inc))
imports+=['-I'+str(snapshot)]
compilers=['dmd-2.111.0','dmd-2.112.1','dmd-2.113.0','ldc-1.41.0','ldc-1.42.0','ldc-1.43.0']
def command(label,args,work,negative=False):
    p=subprocess.run(args,cwd=work,text=True,stdout=subprocess.PIPE,stderr=subprocess.STDOUT)
    (work/(label+'.log')).write_text(p.stdout)
    return dict(name=label,command=list(map(str,args)),returncode=p.returncode,
                expected='compile-reject' if negative else 'success',
                passed=p.returncode!=0 if negative else p.returncode==0,
                log=str(work/(label+'.log')))
def check(compiler):
    work=root/compiler;work.mkdir(exist_ok=True);rows=[]
    base=[compiler,'-preview=dip1000']+(['-de'] if compiler.startswith('dmd') else [])+imports
    rows.append(command('cc',['cc','-c','-O2',str(snapshot/'free_witness.c'),'-o','witness.o'],work))
    for mode in ['debug','release']:
        flags=[] if mode=='debug' else ['-O','-release','-boundscheck=on']+(['-inline'] if compiler.startswith('dmd') else [])
        for target in ['baseline','targeted']:
            app=snapshot/'app.d' if target=='baseline' else root/'targeted.d'
            name=target+'-'+mode
            args=base+['-i']+flags+[str(app),str(snapshot/'owned_generation_delivery.d'),str(snapshot/'owned_payload_budget.d'),'witness.o','-L=--wrap=free','-of='+str(work/name)]
            row=command(name+'-build',args,work);rows.append(row)
            if row['passed']:rows.append(command(name+'-run',[str(work/name)],work))
    for probe in ['borrow_escape','raw_escape','copy_negative','borrow_positive']:
        p=root/'borrow_positive.d' if probe=='borrow_positive' else snapshot/(probe+'.d')
        rows.append(command(probe,base+['-c','-i',str(p),'-of='+probe+'.o'],work,probe!='borrow_positive'))
    (work/'rows.json').write_text(json.dumps(rows,indent=2)+'\n')
    print(compiler, len(rows), 'ALL EXPECTED' if all(x['passed'] for x in rows) else 'CHECK FAILURES',flush=True)
    return rows
rows=[]
with concurrent.futures.ThreadPoolExecutor(max_workers=2) as ex:
    for group in ex.map(check,compilers):rows+=group
(root/'results.json').write_text(json.dumps(rows,indent=2)+'\n')
sources={str(p):hashlib.sha256(p.read_bytes()).hexdigest() for p in snapshot.iterdir() if p.is_file()}
(root/'source-identity.json').write_text(json.dumps({'tested_revision':revision,'current_head':subprocess.check_output(['git','-C',str(repo),'rev-parse','HEAD'],text=True).strip(),'source_sha256':sources,'packages':packages,'imports':imports},indent=2)+'\n')
print('TOTAL',len(rows),'expected outcomes:',sum(x['passed'] for x in rows),flush=True)
