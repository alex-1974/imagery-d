#!/usr/bin/env python3
"""Independent ordered-list flood oracle, analytical plateaus and mature controls."""
import argparse,itertools,json,subprocess,tempfile
from pathlib import Path
import numpy as np
import scipy,skimage
from scipy import ndimage
from skimage.segmentation import watershed

def cases():
 def base(a,seeds,i,**kw):
  h,w=a.shape
  return dict(w=w,h=h,type='double',values=a.ravel().tolist(),markers=seeds.ravel().tolist(),validity=[1]*(w*h),roi=[0,0,w,h],layout=i%8,eight=False,lines=False,**kw)
 # Equal-level fronts and row-major FIFO seed admission.
 for h,w in [(1,1),(1,9),(9,1),(5,7)]:
  a=np.zeros((h,w));seeds=np.zeros((h,w),np.uint32);seeds[0,0]=7;seeds[-1,-1]=2**32-1
  for lines,eight in itertools.product((False,True),repeat=2):q=base(a,seeds,0);q.update(lines=lines,eight=eight);yield q
 # An isolated lower seed exposes scikit-image's equal initial seed ages:
 # after popping it, a heap may reverse two older equal-height seeds. Our
 # unique row-order seed serial intentionally fixes that plateau decision.
 for layout in range(8):
  a=np.full((3,3),16.);a[1,2]=11.;seeds=np.array([[97,0,0],[0,0,291],[194,0,0]],np.uint32)
  q=base(a,seeds,layout);q['validity']=[1,0,0,1,0,1,1,0,0];yield q
 # Exhaustively vary the four heights and nonempty marker subsets of a 2x2 cell.
 for i,values in enumerate(itertools.product(range(3),repeat=4)):
  a=np.array(values).reshape(2,2)
  for mask in range(16):
   seeds=np.array([k+1 if mask&(1<<k) else 0 for k in range(4)],np.uint32).reshape(2,2)
   q=base(a,seeds,i);q['lines']=bool(mask%2);q['eight']=bool(i%2);yield q
 rng=np.random.default_rng(246)
 for i in range(160):
  a=rng.integers(0,20,(8,11));seeds=np.zeros(a.shape,np.uint32);valid=rng.random(a.shape)>.13
  for label in range(1,5):
   y,x=rng.integers(0,8),rng.integers(0,11);seeds[y,x]=label*97;valid[y,x]=True
  q=base(a,seeds,i);q.update(type=['ubyte','ushort','float','double'][i%4],lines=bool(i%2),eight=bool((i//2)%2));q['validity']=valid.astype(int).ravel().tolist();q['roi']=[1,1,9,6]
  # Outside markers are simply outside this analysis domain, not invalid input.
  yield q
 # Exact float extremes and unseeded components split by an availability wall.
 for a in [np.array([[-1.7e308,0,1.7e308]]),np.zeros((3,7))]:
  seeds=np.zeros(a.shape,np.uint32);seeds[0,0]=42;q=base(a,seeds,0)
  if a.shape==(3,7):v=np.ones(a.shape,int);v[:,3]=0;q['validity']=v.ravel().tolist()
  yield q

def oracle(q):
 x,y,w,h=q['roi'];shape=(q['h'],q['w']);a=np.array(q['values'],float).reshape(shape)[y:y+h,x:x+w];labels=np.array(q['markers'],np.uint32).reshape(shape)[y:y+h,x:x+w].copy();valid=np.array(q['validity'],bool).reshape(shape)[y:y+h,x:x+w]&np.isfinite(a);labels[~valid]=0;protected=labels!=0;queued=protected.copy();ridge=np.zeros(a.shape,np.uint32)
 # Sorted list with explicit search/delete, independent of production binary heap.
 queue=[];age=0
 for yy,xx in zip(*np.where(protected)):queue.append((a[yy,xx],age,yy,xx,int(labels[yy,xx])));age+=1
 offsets=[(dy,dx) for dy in [-1,0,1] for dx in [-1,0,1] if (dy or dx) and (q['eight'] or not(dy and dx))]
 def neighbors(yy,xx):return [(yy+dy,xx+dx) for dy,dx in offsets if 0<=yy+dy<h and 0<=xx+dx<w and valid[yy+dy,xx+dx]]
 while queue:
  k=min(range(len(queue)),key=lambda k:queue[k][:2]);level,_,yy,xx,label=queue.pop(k);ns=neighbors(yy,xx)
  if q['lines'] and not protected[yy,xx]:
   if any(labels[v]!=0 and labels[v]!=label for v in ns):ridge[yy,xx]=1;continue
   labels[yy,xx]=label
  for v in ns:
   if queued[v]:continue
   queued[v]=True
   if not q['lines']:labels[v]=label
   queue.append((max(level,a[v]),age,*v,label));age+=1
 return np.stack((labels,valid.astype(np.uint32),ridge))

def check(q,r):
 assert 'error' not in r,(q,r)
 expected=oracle(q);observed=np.array(r['values'],np.uint32).reshape(expected.shape);assert np.array_equal(expected,observed),(q,expected.tolist(),observed.tolist())
 return expected

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('consumer',type=Path);p.add_argument('--report',type=Path);args=p.parse_args();requests=list(cases())
 with tempfile.TemporaryDirectory() as tmp:
  f=Path(tmp)/'cases.json';f.write_text(json.dumps(requests));results=json.loads(subprocess.check_output([str(args.consumer.resolve()),str(f)],text=True))
 mature=0;differences=[]
 for q,r in zip(requests,results,strict=True):
  expected=check(q,r)
  if q['lines']:continue
  x,y,w,h=q['roi'];a=np.array(q['values'],float).reshape(q['h'],q['w'])[y:y+h,x:x+w];m=np.array(q['markers'],np.int64).reshape(q['h'],q['w'])[y:y+h,x:x+w];valid=np.array(q['validity'],bool).reshape(q['h'],q['w'])[y:y+h,x:x+w]
  native=watershed(a,m,connectivity=ndimage.generate_binary_structure(2,2 if q['eight'] else 1),mask=valid,watershed_line=False)
  # scikit-image seeds have equal initial queue age; our unique row-order seed
  # serial is deliberately stronger. Retain all comparisons and do not silently
  # demand identity for differing procedural ties.
  if np.array_equal(native,expected[0]):mature+=1
  else:
   seed_levels=a[m!=0];assert len(np.unique(seed_levels))<len(seed_levels),(q,'unexplained mature mismatch without equal seed priorities')
   differences.append(dict(request=q,expected=expected[0].tolist(),mature=native.tolist(),equal_initial_seed_priorities=seed_levels.tolist()))
 report=dict(cases=len(requests),gate='exact three-plane ordered-list priority flood, source row-order/FIFO ties and explicit blockConflicts ridges',mature_no_line_exact=mature,mature_different_seed_ties=len(differences),mature_policy_witnesses=differences,numpy=np.__version__,scipy=scipy.__version__,skimage=skimage.__version__,scope='analytical plateaus, exhaustive 2x2 heights/markers, both ridge/connectivity modes, four storage types/eight layouts, ROI/NoData/borders/unseeded domains/extremes; no equivalence claim for different line or seed-tie policies')
 print(json.dumps(report,indent=2))
 if args.report:args.report.write_text(json.dumps(report,indent=2)+'\n')
if __name__=='__main__':main()
