from pathlib import Path
import hashlib, json, subprocess, datetime
root = Path(__file__).parent
package = Path('/home/alexander/.dub/packages/raster-d/0.5.5/raster-d')
names = ['dub.json', 'source/raster/package.d', 'source/raster/owned_resource.d',
         'source/raster/resource.d', 'source/raster/backing.d', 'source/raster/import_owned.d',
         'source/raster/import_single_resource.d', 'source/raster/construction.d',
         'source/raster/view.d', 'source/raster/writable_view.d']
def sha(p): return hashlib.sha256(p.read_bytes()).hexdigest()
def run(args): return subprocess.check_output(args, text=True).strip()
data = dict(captured_utc=datetime.datetime.now(datetime.timezone.utc).isoformat(),
            source_package=str(package), source_package_version=json.loads((package/'dub.json').read_text())['version'],
            source_git_checkout=(package/'.git').exists(),
            source_sha256={str(package/n):sha(package/n) for n in names},
            versions={c:run([c,'--version']) for c in ['dmd','ldc2','cc']},
            host=run(['uname','-srmo']),
            checkouts={p:run(['git','-C',p,'rev-parse','HEAD']) for p in
                ['/home/alexander/Dokumente/ChatGPT/imagery-d', '/home/alexander/Dokumente/ChatGPT/imagery-open-issues']},
            historical_commit='47add6dce02b04d2071e06e62c4955c78967dc8d',
            historical_contract_sha256=sha(root/'historical-contract.md'),
            results_passed=all(r['passed'] for r in json.loads((root/'results.json').read_text())))
(root/'provenance.json').write_text(json.dumps(data,indent=2)+'\n')
files=sorted(p for p in root.iterdir() if p.is_file() and p.name!='SHA256SUMS')
files += [Path('/tmp/imagery-retained-review.md')]
(root/'SHA256SUMS').write_text(''.join(f'{sha(p)}  {p}\n' for p in files))
print('provenance saved; manifest files:',len(files),'; all recorded checks passed:',data['results_passed'])
