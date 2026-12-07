#!/usr/bin/env python3
"""Independent scikit-image marching-square controls with directed curve metrics."""
import argparse,itertools,json,subprocess,tempfile
from pathlib import Path
import numpy as np
import skimage
from skimage.measure import find_contours

def cases():
 def base(a,i,level=.5,**kwargs):
  h,w=a.shape
  return dict(w=w,h=h,scalar=True,values=a.ravel().tolist(),validity=[1]*(w*h),roi=[0,0,w,h],layout=i%8,level=level,**kwargs)
 for i in range(512):
  a=np.array([int(bool(i&(1<<k))) for k in range(9)]).reshape(3,3)
  for eight in (False,True):yield base(a,i,eight=eight)
 for i,v in enumerate(itertools.product(range(3),repeat=4)):
  for inclusive,eight in itertools.product((False,True),repeat=2):yield base(np.array(v).reshape(2,2),i,1.,inclusive=inclusive,eight=eight)
 rng=np.random.default_rng(2445)
 for i in range(120):
  kind=['double','float','ubyte','ushort'][i%4];a=rng.normal(size=(8,11))*3
  if kind=='float':a=a.astype(np.float32).astype(float)
  elif kind=='ubyte':a=rng.integers(0,256,(8,11))
  elif kind=='ushort':a=rng.integers(0,65536,(8,11))
  q=base(a,i,float(np.median(a))+.125,type=kind,eight=bool(i%2));q['roi']=[1,2,9,5];q['validity']=(rng.random((8,11))>.12).astype(int).ravel().tolist();yield q
 for a in [np.zeros((1,1)),np.ones((1,4)),np.ones((4,1)),np.ones((4,4)),np.zeros((4,4))]:yield base(a,0)
 # Positive affine changes of scalar units preserve the geometry.
 a=np.array([[0,2,7],[1,8,2],[9,0,3]],float)
 for scale in [1.,1e200,1e-200]:yield base(a*scale,0,2.5*scale)

def compact(p):
 out=[]
 for v in p:
  if not out or tuple(v)!=tuple(out[-1]):out.append(v)
 p=np.array(out)
 closed=len(p)>1 and np.array_equal(p[0],p[-1])
 if len(p)<(4 if closed else 2):return None
 if closed:
  p=p[:-1];start=min(range(len(p)),key=lambda i:(p[i,1],p[i,0]));p=np.concatenate((p[start:],p[:start],p[start:start+1]))
 return p

def reference(q):
 x,y,w,h=q['roi'];a=np.array(q['values'],float).reshape(q['h'],q['w'])[y:y+h,x:x+w];valid=np.array(q['validity'],bool).reshape(q['h'],q['w'])[y:y+h,x:x+w]
 if min(a.shape)<2:return []
 inclusive=q.get('inclusive',False);eight=q.get('eight',False)
 # Complement converts >= into the reference's strict > without a numerical epsilon.
 curves=find_contours(-a if inclusive else a,-q['level'] if inclusive else q['level'],mask=valid,fully_connected='high' if eight!=inclusive else 'low',positive_orientation='high' if inclusive else 'low')
 return [p for c in curves if (p:=compact(c[:,::-1]+[x,y])) is not None]

def check(q,r):
 assert 'error' not in r,(q,r)
 expected=reference(q);actual=r['paths'];assert len(actual)==len(expected),(q,r,[p.tolist() for p in expected])
 maxcoord=maxmetric=0.
 for path in actual:
  p=np.array(path['vertices']);matches=[i for i,c in enumerate(expected) if c.shape==p.shape and np.allclose(p,c,rtol=0,atol=8e-14)]
  assert matches,(q,path,[c.tolist() for c in expected]);c=expected.pop(matches[0]);maxcoord=max(maxcoord,float(abs(p-c).max()))
  closed=np.array_equal(c[0],c[-1]);assert path['closed']==closed and path['parent']==-1 and path['label']==1
  length=np.linalg.norm(np.diff(c,axis=0),axis=1).sum();area=.5*np.sum((c[:-1,0]-c[0,0])*(c[1:,1]-c[0,1])-(c[1:,0]-c[0,0])*(c[:-1,1]-c[0,1])) if closed else 0.
  assert abs(path['length']-length)<=2e-12 and abs(path['area']-area)<=2e-12
  assert path['hole']==(area<0)
  maxmetric=max(maxmetric,abs(path['length']-length),abs(path['area']-area))
 return maxcoord,maxmetric

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('consumer',type=Path);p.add_argument('--report',type=Path);args=p.parse_args();requests=list(cases())
 with tempfile.TemporaryDirectory() as tmp:
  f=Path(tmp)/'cases.json';f.write_text(json.dumps(requests));results=json.loads(subprocess.check_output([str(args.consumer.resolve()),str(f)],text=True))
 errors=[check(q,r) for q,r in zip(requests,results,strict=True)]
 report=dict(cases=len(requests),max_coordinate_abs_error=max(e[0] for e in errors),coordinate_gate=8e-14,max_metric_abs_error=max(e[1] for e in errors),metric_gate=2e-12,scikit_image=skimage.__version__,numpy=np.__version__,scope='directed full curves; binary 3x3 exhaustive, ternary equality/complement, both saddles, four storage types, 8 layouts, ROI/NoData, scalar unit invariance')
 print(json.dumps(report,indent=2))
 if args.report:args.report.write_text(json.dumps(report,indent=2)+'\n')
if __name__=='__main__':main()
