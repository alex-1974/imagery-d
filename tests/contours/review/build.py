from pathlib import Path
import subprocess,sys
base=Path('/tmp/contours-core-review-evidence')
incs=[base/(sys.argv[4] if len(sys.argv)>4 else 'source')]
for name,version in [('raster-d','0.5.5'),('color-d','0.4.0'),('error-d','0.4.2'),('mir-algorithm','3.22.5'),('mir-core','1.7.4')]:
 incs.append(Path('/home/alexander/.dub/packages')/name/version/name/'source')
compiler=sys.argv[1];label=sys.argv[2];source=sys.argv[3] if len(sys.argv)>3 else 'probe.d'
args=[compiler,'-i','-allinst',*[f'-I{p}' for p in incs],'-of='+label,source]
if len(sys.argv)>5 and sys.argv[5]=='geometry':
 args+=[('--d-version=ImageryGeometry' if Path(compiler).name=='ldc2' else '-version=ImageryGeometry'),'-I/home/alexander/.dub/packages/geo-d/3.0.0/geo-d/source','-I/home/alexander/.dub/packages/euclid-core-d/0.1.2/euclid-core-d/source']
print('COMMAND:', ' '.join(args),flush=True)
r=subprocess.run(args); print('COMPILE_EXIT:',r.returncode,flush=True)
if not r.returncode:
 r=subprocess.run(['./'+label]);print('RUN_EXIT:',r.returncode,flush=True)
sys.exit(r.returncode)
