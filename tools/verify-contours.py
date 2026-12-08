#!/usr/bin/env python3
"""Independent directed-grid, digital-topology and GEOS boundary controls."""
import argparse,collections,itertools,json,subprocess,tempfile
from pathlib import Path
import numpy as np
import scipy
from scipy import ndimage
import shapely
from shapely import box,union_all

def cases():
 def base(a,i,labels=False):
  h,w=a.shape
  return dict(w=w,h=h,labels=labels,values=a.astype(int).ravel().tolist(),validity=[1]*(w*h),roi=[0,0,w,h],layout=i%8)
 for i in range(512):yield base(np.array([255 if i&(1<<k) else 0 for k in range(9)]).reshape(3,3),i)
 for i,v in enumerate(itertools.product(range(3),repeat=4)):yield base(np.array(v).reshape(2,2),i,True)
 rng=np.random.default_rng(244)
 for i in range(48):
  a=rng.integers(0,4,(7,9));q=base(a,i,True);q['roi']=[1,2,7,4];q['validity']=(rng.random((7,9))>.15).astype(int).ravel().tolist();yield q
 for i in range(4):
  a=np.zeros((9,9),int);a[1:8,1:8]=1;a[2:7,2:7]=0;a[3:6,3:6]=1;a[4,4]=2 if i%2 else 0
  q=base(a,i,True)
  if i>=2:q['validity'][2*9+2]=0
  yield q
 # Explicit background/full singleton and maximum uint label.
 for i,a in enumerate([[[0]],[[1]],[[2**32-1]],[[0,1,0,1]],[[1],[0],[1]]]):yield base(np.array(a),i,True)

def check(q,r):
 assert 'error' not in r,(q,r)
 x,y,w,h=q['roi'];values=np.array(q['values'],np.uint32).reshape(q['h'],q['w'])[y:y+h,x:x+w].copy();valid=np.array(q['validity'],bool).reshape(q['h'],q['w'])[y:y+h,x:x+w]
 if not q['labels']:values=(values!=0).astype(np.uint32)
 values[~valid]=0;expected=collections.Counter();observed=collections.Counter();geos=0;weak=0
 for label in sorted(set(values.ravel())-{0}):
  member=values==label;mask=np.pad(member,1)
  for yy,xx in zip(*np.where(member)):
   for neighbor,edge in [(mask[yy,xx+1],(xx-.5,yy-.5,xx+.5,yy-.5)),(mask[yy+1,xx+2],(xx+.5,yy-.5,xx+.5,yy+.5)),(mask[yy+2,xx+1],(xx+.5,yy+.5,xx-.5,yy+.5)),(mask[yy+1,xx],(xx-.5,yy+.5,xx-.5,yy-.5))]:
    if not neighbor:expected[(int(label),*(float(v+(x if k%2==0 else y)) for k,v in enumerate(edge)))]+=1
  selected=[p for p in r['paths'] if p['label']==label]
  assert sum(p['area'] for p in selected)==int(member.sum()),(q,r,'cell area')
  components=ndimage.label(member,ndimage.generate_binary_structure(2,1))[1]
  holes=ndimage.label(np.pad(~member,1,constant_values=True),np.ones((3,3)))[1]-1
  assert sum(not p['hole'] for p in selected)==components,(q,r,'four-connected interiors',components)
  assert sum(p['hole'] for p in selected)==holes,(q,r,'eight-connected exclusions',holes)
  geometry=union_all([box(xx+x-.5,yy+y-.5,xx+x+.5,yy+y+.5) for yy,xx in zip(*np.where(member))]);geos+=1
  assert geometry.area==member.sum() and geometry.boundary.length==sum(p['length'] for p in selected)
 for i,p in enumerate(r['paths']):
  vertices=p['vertices'];assert p['closed'] and len(vertices)>=5 and vertices[0]==vertices[-1]
  assert vertices[0]==min(vertices[:-1],key=lambda v:(v[1],v[0]))
  assert p['hole']==(p['area']<0) and p['area']!=0
  area=0
  for a,b in zip(vertices,vertices[1:]):
   assert abs(a[0]-b[0])+abs(a[1]-b[1])==1
   area+=a[0]*(b[1]-a[1]);observed[(p['label'],*a,*b)]+=1
  assert area==p['area'] and p['length']==len(vertices)-1
  if len({tuple(v) for v in vertices[:-1]})<len(vertices)-1:weak+=1
  if p['parent']>=0:
   parent=r['paths'][p['parent']];assert parent['label']==p['label'] and abs(parent['area'])>abs(p['area'])
 assert observed==expected,(q,r,observed-expected,expected-observed)
 return geos,weak

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('consumer',type=Path);p.add_argument('--report',type=Path);args=p.parse_args();requests=list(cases())
 with tempfile.TemporaryDirectory() as tmp:
  path=Path(tmp)/'cases.json';path.write_text(json.dumps(requests));results=json.loads(subprocess.check_output([str(args.consumer.resolve()),str(path)],text=True))
 geos=weak=0
 for q,r in zip(requests,results,strict=True):g,w=check(q,r);geos+=g;weak+=w
 report=dict(cases=len(requests),geos_label_controls=geos,weak_vertex_touching_rings=weak,gate='exact directed edge multiset, closure/canonical start, cell area, perimeter and 4/8 digital topology',numpy=np.__version__,scipy=scipy.__version__,shapely=shapely.__version__,geos=shapely.geos_version_string)
 print(json.dumps(report,indent=2))
 if args.report:args.report.write_text(json.dumps(report,indent=2)+'\n')
if __name__=='__main__':main()
