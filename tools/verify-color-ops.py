#!/usr/bin/env python3
"""Independent vector/matrix and SciPy interpolation controls for color operations.

Matrices: W3C CSS Color 4 conversions.js (D65, revised 64-bit OKLab).
https://raw.githubusercontent.com/w3c/csswg-drafts/main/css-color-4/conversions.js
No production loop, prepared state, color-d code or raster ownership is reused.
"""
import argparse,collections,itertools,json,math,subprocess,tempfile
from pathlib import Path
from fractions import Fraction
import numpy as np
import scipy
from scipy.interpolate import RegularGridInterpolator
RGB_XYZ=np.array([[506752/1228815,87881/245763,12673/70218],[87098/409605,175762/245763,12673/175545],[7918/409605,87881/737289,1001167/1053270]])
XYZ_RGB=np.array([[12831/3959,-329/214,-1974/3959],[-851781/878810,1648619/878810,36519/878810],[705/12673,-2585/12673,705/667]])
XYZ_LMS=np.array([[.819022437996703,.3619062600528904,-.1288737815209879],[.0329836539323885,.9292868615863434,.0361446663506424],[.0481771893596242,.2642395317527308,.6335478284694309]])
LMS_LAB=np.array([[.210454268309314,.7936177747023054,-.0040720430116193],[1.9779985324311684,-2.4285922420485799,.450593709617411],[.0259040424655478,.7827717124575296,-.8086757549230774]])
LAB_LMS=np.array([[1,.3963377773761749,.2158037573099136],[1,-.1055613458156586,-.0638541728258133],[1,-.0894841775298119,-1.2914855480194092]])
LMS_XYZ=np.array([[1.2268798758459243,-.5578149944602171,.2813910456659647],[-.0405757452148008,1.112286803280317,-.0717110580655164],[-.0763729366746601,-.4214933324022432,1.5869240198367816]])
def decode(v):
 a=np.abs(v);return np.where(a<=.04045,v/12.92,np.sign(v)*((a+.055)/1.055)**2.4)
def encode(v):
 a=np.abs(v);return np.where(a<=.0031308,12.92*v,np.sign(v)*(1.055*a**(1/2.4)-.055))
def coordinate(v,lo,hi,outside):
 if outside and np.any((v<lo)|(v>hi)):raise ValueError('invalidSample')
 if math.isfinite(hi-lo):return np.clip((v-lo)/(hi-lo),0,1)
 scale=max(abs(lo),abs(hi));return np.clip((v/scale-lo/scale)/(hi/scale-lo/scale),0,1)
def reference(q,prepared=None):
 dtype={'u8':np.uint8,'u16':np.uint16,'f32':np.float32,'f64':np.float64}[q['type']]
 maximum=255 if dtype==np.uint8 else 65535 if dtype==np.uint16 else 1
 src=np.asarray(q['values'],dtype=dtype).reshape(q['c'],q['h'],q['w']);x,y,w,h=q['roi'];sel=np.s_[y:y+h,x:x+w]
 pixels=src[:,y:y+h,x:x+w].transpose(1,2,0);pixels=pixels.copy() if q['kind']!='pseudo' else pixels;coverage=np.array(q['coverage']).reshape(q['h'],q['w'])[sel]/255.;valid=np.array(q['validity'],bool).reshape(q['h'],q['w'])[sel]
 active=coverage!=0
 try:
  if q['kind']=='pseudo':
   v=pixels[...,0].astype(float)/(maximum if q['input_domain'] else 1)
   if q.get('signal',0):
    rgb=pixels[...,:3].astype(float)/maximum
    if q['signal']==2:rgb=decode(rgb)
    v=rgb@RGB_XYZ[1]
   available=valid&np.isfinite(v)
   if q.get('signal',0):available&=np.all(np.isfinite(pixels[...,:3])&(pixels[...,:3]>=0)&(pixels[...,:3]<=maximum),axis=-1)
   if q['input_domain']:available&=(v>=0)&(v<=1)
   if q['threshold_missing'] and np.any(active&~available):raise ValueError('invalidSample')
   chosen=active&available;result=np.zeros((h,w,5),np.float32)
   if chosen.any():
    u=coordinate(v[chosen],q['lower'],q['upper'],q['outside']);table=prepared['palette'] if prepared is not None and 'palette' in prepared else np.array(q['palette']).reshape(-1,4).copy()
    if prepared is None or 'palette' not in prepared:table[:,:3]=decode(table[:,:3])*table[:,3:4]
    out=np.stack([np.interp(u,np.linspace(0,1,len(table)),table[:,k]) for k in range(4)],axis=-1)
    rgb=np.divide(out[:,:3],out[:,3:4],out=np.zeros_like(out[:,:3]),where=out[:,3:4]>0);out[:,:3]=np.clip(encode(rgb),0,1)
    result[chosen,:4]=out;result[chosen,4]=1
   return result.transpose(2,0,1).ravel()
  if q['kind']=='lut':
   if not any(q['affected']):active[:]=False
   if not q['missing'] and np.any(active&~valid):raise ValueError('invalidSample')
   chosen=active&valid;result=pixels
   for c,affected in enumerate(q['affected']):
    if not affected or not chosen.any():continue
    v=pixels[...,c][chosen].astype(float)/(maximum if q['input_domain'] else 1)
    if q['input_domain'] and np.any((v<0)|(v>1)):raise ValueError('invalidSample')
    u=coordinate(v,q['lower'],q['upper'],q['outside']);tables=prepared['tables'] if prepared is not None and 'tables' in prepared else q['tables'];table=np.asarray(tables[0 if len(tables)==1 else c]);p=u*(len(table)-1)
    if q['interpolation']:mapped=table[np.floor(p+.5).astype(int)]
    else:
     # Independent NumPy interpolation, except signed extreme intervals where
     # its internal subtraction overflows; convex endpoint math is explicit.
     if np.max(abs(table))>1e290:
      i=np.minimum(np.floor(p).astype(int),len(table)-2);t=p-i;mapped=table[i]*(1-t)+table[i+1]*t
     else:mapped=np.interp(u,np.linspace(0,1,len(table)),table)
    if q['output_domain']:
     if np.any((mapped<0)|(mapped>1)):raise ValueError('invalidSample')
     mapped*=maximum
    mapped=pixels[...,c][chosen]*(1-coverage[chosen])+mapped*coverage[chosen]
    if maximum!=1:mapped=np.floor(np.clip(mapped,0,maximum)+.5)
    result[...,c][chosen]=mapped.astype(dtype)
   return result.transpose(2,0,1).ravel()
  if not q['missing'] and np.any(active&~valid):raise ValueError('invalidSample')
  chosen=active&valid;result=pixels
  if not chosen.any():return result.transpose(2,0,1).ravel()
  rgb=pixels[chosen,:3].astype(float)/maximum
  if np.any((rgb<0)|(rgb>1)|~np.isfinite(rgb)):raise ValueError('invalidSample')
  original=decode(rgb) if q['transfer']==0 else rgb
  if q['kind']=='correct':
   mapped=(original*np.array(q['gains']))@np.array(q['matrix']).reshape(3,3).T+q['offsets']
   angle=math.fmod(q['hue'],2*math.pi)
   if q['saturation']!=1 or angle!=0:
    chromatic=np.any(mapped!=mapped[:,0:1],axis=1);v=mapped[chromatic]
    lab=np.cbrt(v@RGB_XYZ.T@XYZ_LMS.T)@LMS_LAB.T
    a,b=lab[:,1].copy(),lab[:,2].copy();lab[:,1]=(a*math.cos(angle)-b*math.sin(angle))*q['saturation'];lab[:,2]=(a*math.sin(angle)+b*math.cos(angle))*q['saturation']
    mapped[chromatic]=(lab@LAB_LMS.T)**3@LMS_XYZ.T@XYZ_RGB.T
  else:
   working=encode(original) if q['working']==0 else original;edge=q['edge']
   interp=prepared['cube'] if prepared is not None and 'cube' in prepared else RegularGridInterpolator((np.linspace(0,1,edge),)*3,np.array(q['table']).reshape(edge,edge,edge,3),bounds_error=True)
   mapped=interp(np.clip(working,0,1)[:,::-1]);mapped=decode(mapped) if q['working']==0 else mapped
  if q['gamut'] and np.any((mapped<0)|(mapped>1)|~np.isfinite(mapped)):raise ValueError('invalidSample')
  mapped=np.clip(mapped,0,1);mapped=original*(1-coverage[chosen,None])+mapped*coverage[chosen,None]
  if q['transfer']==0:mapped=encode(mapped)
  mapped=np.clip(mapped,0,1)*maximum
  if maximum!=1:mapped=np.floor(mapped+.5)
  result[chosen,:3]=mapped.astype(dtype);return result.transpose(2,0,1).ravel()
 except ValueError as e:return {'error':str(e)}
def cases():
 rng=np.random.default_rng(245)
 for kind,typ,layout,transfer in itertools.product(['correct','lut','cube','pseudo'],['u8','u16','f32','f64'],range(8),range(2)):
  maximum={'u8':255,'u16':65535,'f32':1,'f64':1}[typ];v=rng.uniform(.02,.98,(4,3,4));v[:3,0,0]=.4;values=(np.floor(v*maximum) if maximum!=1 else v).ravel().tolist()
  q=dict(kind=kind,type=typ,w=4,h=3,c=4,layout=layout,transfer=transfer,values=values,roi=[1,0,3,3],coverage=[0,64,128,255,255,128,255,64,255,255,64,128],validity=[1]*12,missing=layout%2,gamut=0)
  if layout%2:q['validity'][6]=0
  if kind=='correct':q.update(gains=[1.1,.9,.8],matrix=[.9,.1,0,.03,.97,0,0,.1,.9],offsets=[.01,0,-.005],hue=.7 if layout%3 else 0.,saturation=0. if layout==1 else 1.3)
  if kind=='lut':q.update(tables=[[0.,.2,.9,1.],[1.,.7,.1,0.],[.1,.3,.5,.9],[0.,.2,.8,1.]] if layout%2 else [[1.,.5,.1,0.]],lower=0.,upper=1.,input_domain=1,output_domain=1,interpolation=layout%2,outside=0,affected=[True,True,False,True])
  if kind=='cube':
   edge=3;table=[]
   for b,g,r in itertools.product(np.linspace(0,1,edge),repeat=3):table.extend([.8*r+.2*g,.9*g+.1*b,.7*b+.3*r])
   q.update(edge=edge,table=table,working=layout%2)
  if kind=='pseudo':q.update(palette=[1.,0,0,0,0,.7,1,.5,1,1,0,1],lower=.1,upper=.9,input_domain=1,outside=0,threshold_missing=0,signal=layout%3)
  yield q
 # Explicit outlier/missing failures and scientific raw units.
 for kind in ['lut','pseudo']:
  q=next(c for c in cases_base() if c['kind']==kind and c['type']=='f64')
  if kind=='lut':q.update(tables=[[-1e300,1e300]],input_domain=0,output_domain=0,lower=-1e300,upper=1e300);q['values']=[-1e300,0.,1e300]*16;q['coverage']=[255]*12
  else:q.update(lower=.4,upper=.6,outside=1,threshold_missing=1)
  yield q
 for kind in ['correct','lut','cube','pseudo']:
  q=next(c for c in cases_base() if c['kind']==kind and c['type']=='f64');q['missing']=0;q['validity'][1]=0
  if kind=='pseudo':q['threshold_missing']=1
  yield q
 for kind in ['correct','cube']:
  q=next(c for c in cases_base() if c['kind']==kind and c['type']=='f64');q['values'][1]=2.;yield q
 q=next(c for c in cases_base() if c['kind']=='correct' and c['type']=='f64');q.update(gains=[4.,4.,4.],matrix=np.eye(3).ravel().tolist(),offsets=[0.,0.,0.],hue=0.,saturation=1.,gamut=1);yield q

def cases_base():
 # Select from the finite product without recursing into special controls.
 iterator=cases()
 for _ in range(256):yield next(iterator)

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('consumer',type=Path);p.add_argument('--report',type=Path);args=p.parse_args()
 requests=list(cases());counts=collections.Counter();errors=0;worst=collections.defaultdict(float);integer_differences=0;boundary_examples=[]
 with tempfile.TemporaryDirectory() as tmp:
  path=Path(tmp)/'cases.json';path.write_text(json.dumps(requests,allow_nan=False));actual=json.loads(subprocess.check_output([str(args.consumer.resolve()),str(path)],text=True))
 for i,(q,r) in enumerate(zip(requests,actual,strict=True)):
  e=reference(q);counts[q['kind']]+=1
  if isinstance(e,dict):assert r==e,(i,q,r,e);errors+=1;continue
  assert 'error' not in r,(i,q,r);a=np.array(r['values']);delta=abs(a-e);scale=max(float(np.max(abs(e),initial=0)),1e-300)
  if q['type'] in ('u8','u16') and q['kind']!='pseudo':
   # Quantization differences are not generally allowed. Any half-boundary
   # exception must be independently demonstrated, not hidden by allclose.
   for sample in np.where(delta!=0)[0]:
    assert delta[sample]==1 and (q['kind']=='lut' or (q['kind']=='cube' and q['working']==q['transfer']==1)),(i,q,sample,a[sample],e[sample])
    # Exact rational controls admit only one-quantum half-boundary cases.
    x,y,w,h=q['roi'];plane=sample//(w*h);offset=sample%(w*h);sy=y+offset//w;sx=x+offset%w
    maximum=255 if q['type']=='u8' else 65535
    v=Fraction(int(q['values'][plane*q['w']*q['h']+sy*q['w']+sx]))
    original=v;amount=Fraction(q['coverage'][sy*q['w']+sx],255)
    if q['kind']=='lut':
     if q['input_domain']:v/=maximum
     u=max(Fraction(0),min(Fraction(1),(v-Fraction(q['lower']))/(Fraction(q['upper'])-Fraction(q['lower']))))
     table=q['tables'][0 if len(q['tables'])==1 else plane];position=u*(len(table)-1)
     if q['interpolation']:mapped=Fraction(table[math.floor(position+Fraction(1,2))])
     else:
      index=min(math.floor(position),len(table)-2);weight=position-index;mapped=Fraction(table[index])*(1-weight)+Fraction(table[index+1])*weight
     if q['output_domain']:mapped*=maximum
    else:
     edge=q['edge'];coords=[Fraction(int(q['values'][c*q['w']*q['h']+sy*q['w']+sx]),maximum)*(edge-1) for c in range(3)]
     lo=[min(math.floor(v),edge-2) for v in coords];weights=[v-i for v,i in zip(coords,lo)];mapped=Fraction(0)
     for b,g,r in itertools.product(range(2),repeat=3):
      weight=(weights[0] if r else 1-weights[0])*(weights[1] if g else 1-weights[1])*(weights[2] if b else 1-weights[2])
      index=3*((lo[2]+b)*edge*edge+(lo[1]+g)*edge+lo[0]+r)+plane;mapped+=Fraction(float(q['table'][index]))*weight
     mapped=max(Fraction(0),min(Fraction(1),mapped))*maximum
    exact=original*(1-amount)+mapped*amount;boundary=Fraction(math.floor(exact),1)+Fraction(1,2)
    assert abs(exact-boundary)<=Fraction(float(64*np.spacing(max(abs(float(exact)),1.)))),(i,q,exact,boundary)
    integer_differences+=1
    if len(boundary_examples)<8:boundary_examples.append(dict(case=i,kind=q['kind'],sample=int(sample),actual=float(a[sample]),reference=float(e[sample]),exact_unquantized=float(exact),distance_to_half=float(abs(exact-boundary)),gate=float(64*np.spacing(max(abs(float(exact)),1.)))))
  else:
   metric=float(np.max(delta,initial=0))/max(1.,scale);worst[q['type']+':'+q['kind']]=max(worst[q['type']+':'+q['kind']],metric)
   gate=6e-8 if q['type']=='f32' or q['kind']=='pseudo' else 2e-14
   assert metric<=gate,(i,q,metric,a,e)
 report=dict(cases=len(requests),families=counts,expected_failures=errors,integer_boundary_differences=integer_differences,boundary_examples=boundary_examples,scaled_max_errors=worst,gates={'f32_or_palette':6e-8,'f64':2e-14,'integer':'exact except independently Fraction-proven one-quantum half-boundary cases (64 scalar-value ULP bound)'},numpy=np.__version__,scipy=scipy.__version__,reference='W3C CSS Color 4 revised matrices, NumPy vector math and SciPy RegularGridInterpolator; no color-d reuse')
 print(json.dumps(report,indent=2));
 if args.report:args.report.write_text(json.dumps(report,indent=2)+'\n')
if __name__=='__main__':main()
