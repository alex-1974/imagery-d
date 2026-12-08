#!/usr/bin/env python3
"""Scoped F1 closure; use only the maintainer-confirmed frozen executable."""
import copy,hashlib,json,pathlib,resource,shutil,struct,subprocess,time
P=pathlib.Path(__file__).resolve().parent;F=P/'cases';F.mkdir(exist_ok=True)
OLD=pathlib.Path('/tmp/dunia-final-independent-review');ORIG=OLD/'novel'
R=pathlib.Path('/home/alexander/Dokumente/ChatGPT/dunia-image-pipeline')
EXE=R/'.qualification/subifd-final/candidate/preview'
PROVIDER='9ba87c56fee4e2a0a16e4a205dea520e9c000032';HEAD='a0e7766c361b827f50c1d65ea5d9f42d763f8614'
resource.setrlimit(resource.RLIMIT_CORE,(0,0))
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
dump=lambda p,v:p.write_text(json.dumps(v,indent=2)+'\n')
assert subprocess.check_output(['git','-C',str(R),'rev-parse','HEAD'],text=True).strip()==HEAD
assert (R/'.qualification/subifd-final/vendor/imageio-d/.qualified-source-commit').read_text().strip()==PROVIDER
exe_sha=sha(EXE);oldfiles=[OLD/'report.md',OLD/'novel.py',OLD/'novel-results.json',OLD/'findings.json',OLD/'replay/results.json',*ORIG.glob('*.tif')]
oldbefore={str(p):sha(p) for p in oldfiles}
fixture_names=['rgb-0.tif','rgb-1.tif','nir-0.tif','nir-1.tif','mask-0.tif','mask-1.tif','subifd-real.tif','subifd-self.tif','subifd-next-link-control.tif']
for name in fixture_names:shutil.copy2(ORIG/name,F/name)
# Count-zero is a presence control, regardless of the leftover raw offset.
b=bytearray((F/'subifd-self.tif').read_bytes());n=struct.unpack_from('<H',b,8)[0]
for i in range(n):
    p=10+12*i
    if struct.unpack_from('<H',b,p)[0]==330:struct.pack_into('<I',b,p+4,0);break
else:raise AssertionError('missing SubIFDs')
(F/'subifd-zero-count.tif').write_bytes(b)
struct.pack_into('<H',b,p+2,0);(F/'subifd-zero-count-type-zero.tif').write_bytes(b)
# Make NextIFD-only independent: preserve second IFD and retag 330 as unknown.
b=bytearray((F/'subifd-next-link-control.tif').read_bytes());n=struct.unpack_from('<H',b,8)[0]
for i in range(n):
    p=10+12*i
    if struct.unpack_from('<H',b,p)[0]==330:struct.pack_into('<H',b,p,65000);break
else:raise AssertionError('missing retag control')
(F/'nextifd-only.tif').write_bytes(b)
base=json.loads((ORIG/'odd-dimensions-dual-origin-boundary.json').read_text())
results=[]
def run(name,rgb,expected,seed=None):
    q=copy.deepcopy(base);q['levels'][0]['rgb']=rgb;out=F/(name+'-out');q['output_directory']=str(out)
    if seed is not None:shutil.copytree(seed,out)
    before={f.name:sha(f) for f in out.iterdir()} if out.exists() else None
    manifest=F/(name+'.json');dump(manifest,q);start=time.monotonic()
    r=subprocess.run([str(EXE),str(manifest)],capture_output=True,text=True,timeout=40,cwd=P)
    (F/(name+'.stdout')).write_text(r.stdout);(F/(name+'.stderr')).write_text(r.stderr)
    result={'case':name,'fixture':rgb,'expected_exit':expected,'actual_exit':r.returncode,'seconds':time.monotonic()-start,'stderr':r.stderr,'output_exists':out.exists()}
    assert r.returncode==expected,result
    if expected:
        assert 'fine-published' not in r.stderr and 'coarse-published' in r.stderr,result
        if seed is None:assert not out.exists(),result
        else:
            assert before=={f.name:sha(f) for f in out.iterdir()},result
            result['old_files_byte_identical']=True
    else:
        receipt=json.loads(r.stdout);fine=json.loads((out/'current.json').read_text())
        assert receipt['status']=='complete' and receipt['current_stage']=='fine'
        assert fine['roi']==[1,1,3,2] and fine['affine']==[1000000006,6,0,-1000000004,0,-4]
        assert fine['planes']==[[struct.unpack('<f',struct.pack('<f',c/255))[0]]*6 for c in [40,80,120]]
        assert all(abs(n-(255-40)/(255+40))<5e-16 for n in fine['vegetation_response'])
        result['oracle']='exact float32 RGB; scalar NIR/red; translated ROI'
    results.append(result);dump(P/'results.json',results);return out
positive=run('absent-positive','rgb-0.tif',0)
for name,fixture in [('original-real','subifd-real.tif'),('original-self','subifd-self.tif'),
                     ('zero-count','subifd-zero-count.tif'),('zero-count-type-zero','subifd-zero-count-type-zero.tif'),
                     ('original-next-plus-subifd','subifd-next-link-control.tif'),('nextifd-only','nextifd-only.tif')]:
    run(name,fixture,1)
run('original-real-preserves-prior','subifd-real.tif',1,seed=positive)
assert sha(EXE)==exe_sha
assert oldbefore=={str(p):sha(p) for p in oldfiles}
identities={'dunia_commit':HEAD,'review_base':'a11e795d252733aee7c143fc78fb281bc2eaadef','provider_commit':PROVIDER,
    'executable':str(EXE),'executable_sha256':exe_sha,'executable_unchanged_after_runs':True,
    'old_evidence_sha256_unchanged':oldbefore,'frozen_sources_sha256':{str(f.relative_to(P)):sha(f) for f in sorted((P/'frozen/preview/source').rglob('*.d'))},
    'fixtures_sha256':{f.name:sha(f) for f in sorted(F.glob('*.tif'))},'source_status_after':subprocess.check_output(['git','-C',str(R),'status','--porcelain=v1'],text=True)}
for f in (P/'frozen/preview/source').rglob('*.d'):assert f.read_bytes()==(R/f.relative_to(P/'frozen')).read_bytes()
dump(P/'identities.json',identities)
print(json.dumps({'cases':len(results),'all_passed':True,'exe_sha256':exe_sha,'old_evidence_unchanged':True},indent=2))
