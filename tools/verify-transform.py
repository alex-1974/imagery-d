#!/usr/bin/env python3
"""Independent homogeneous-coordinate and Cartesian reconstruction controls."""
import argparse
import itertools
import json
import math
from pathlib import Path
import subprocess
import tempfile
import numpy as np
import scipy
from scipy import ndimage

TYPES={'u8':np.uint8,'u16':np.uint16,'f32':np.float32,'f64':np.float64}
def extension(index,n,border):
    if 0<=index<n:return index
    if border==4:return None
    if border==0:return min(n-1,max(0,index))
    if n==1:return 0
    sequence=list(range(n)) if border==3 else list(range(n))+list(range(n-1,-1,-1)) if border==1 else list(range(n))+list(range(n-2,0,-1))
    return sequence[index%len(sequence)]

def coefficient(kind,x):
    x=abs(x)
    if kind==1:return max(0,1-x)
    if kind==3:
        return 1-2.5*x*x+1.5*x**3 if x<1 else 2-4*x+2.5*x*x-.5*x**3 if x<2 else 0
    if x==0:return 1.
    return float(np.sinc(x)*np.sinc(x/3)) if x<3 and x!=math.floor(x) else 0.

def decoded(v,mode,maximum):
    if not mode:return v.copy()
    a=np.ones(4);a[:len(v)]=v/maximum
    if mode in (1,2):a[:3]=np.where(a[:3]<=.04045,a[:3]/12.92,((a[:3]+.055)/1.055)**2.4)
    if mode!=5:a[:3]*=a[3]
    return a

def encoded(v,mode,maximum,dtype,quantize=True):
    if mode:
        a=min(1.,max(0.,v[3]));stored_alpha=math.floor(a*maximum+.5) if maximum!=1 else dtype(a)
        rgb=np.clip(v[:3],0,a) if stored_alpha else np.zeros(3)
        if mode!=5:rgb=rgb/a if a else np.zeros(3)
        if mode in (1,2):rgb=np.where(rgb<=.0031308,12.92*rgb,1.055*rgb**(1/2.4)-.055)
        v=np.r_[rgb,a]*maximum
    if maximum!=1:return np.floor(np.clip(v,0,maximum)+.5).astype(dtype) if quantize else np.clip(v,0,maximum)
    return v.astype(dtype)

def reference(q):
    dtype=TYPES[q['type']];maximum=255 if dtype==np.uint8 else 65535 if dtype==np.uint16 else 1
    source=np.array(q['values'],dtype=dtype).astype(float).reshape(q['c'],q['h'],q['w'])
    m=np.array(q['matrix']).reshape(3,3);inverse=np.linalg.inv(m)
    rx,ry,rw,rh=q['roi'];ox,oy=q['ox'],q['oy'];width,height=q['width'],q['height']
    if q['expand']:
        corners=np.array([[x,y,1.] for x,y in itertools.product([rx-.5,rx+rw-.5],[ry-.5,ry+rh-.5])])@m.T
        if min(corners[:,2])<=0<=max(corners[:,2]):return {'error':'invalidParameter'}
        transformed=corners[:,:2]/corners[:,2:]
        ox,oy=np.floor(transformed.min(axis=0)+.5);right,bottom=np.ceil(transformed.max(axis=0)+.5)
        width,height=int(right-ox),int(bottom-oy)
    wx,wy,ow,oh=q['window'] if q['window'] else [0,0,width,height]
    out=np.empty((q['c'],oh,ow),dtype=dtype)
    unrounded=np.empty((q['c'],oh,ow))
    fill=decoded(np.array(q['fill'] or [0.]*q['c']),q['pixels'],maximum)
    valid=np.array(q['validity']).reshape(q['h'],q['w']);coords=[]
    for y,x in itertools.product(range(oh),range(ow)):
        homogeneous=inverse@np.array([ox+wx+x,oy+wy+y,1.])
        if homogeneous[2]==0:
            if q['border']!=4:return {'error':'invalidParameter'}
            value=fill
        else:
            sx,sy=homogeneous[:2]/homogeneous[2]-[rx,ry]
            coords.append((sy+ry,sx+rx))
            if q['filter']==0:xs=[(math.floor(sx+.5),1.)];ys=[(math.floor(sy+.5),1.)]
            else:
                radius=1 if q['filter']==1 else 2 if q['filter']==3 else 3
                def taps(s,footprint):
                    return [(i,coefficient(q['filter'],(s-i)/footprint)) for i in range(math.ceil(s-radius*footprint),math.floor(s+radius*footprint)+1)]
                xs=taps(sx,q['fx']);ys=taps(sy,q['fy'])
            observations=[];weights=[]
            for (ix,ax),(iy,ay) in itertools.product(xs,ys):
                weight=ax*ay
                if weight==0:continue
                ix=extension(ix,rw,q['border']);iy=extension(iy,rh,q['border'])
                if ix is None or iy is None:value=fill
                else:
                    if not valid[ry+iy,rx+ix]:
                        if q['missing']:continue
                        return {'error':'invalidSample'}
                    value=decoded(source[:,ry+iy,rx+ix],q['pixels'],maximum)
                observations.append(value);weights.append(weight)
            if not weights:return {'error':'invalidSample'}
            mass=math.fsum(weights)
            value=np.array([math.fsum(float(v[c])*w/mass for v,w in zip(observations,weights)) for c in range(len(fill))])
        out[:,y,x]=encoded(value,q['pixels'],maximum,dtype)[:q['c']]
        unrounded[:,y,x]=encoded(value,q['pixels'],maximum,dtype,False)[:q['c']]
    return dict(values=out.ravel(),unrounded=unrounded.ravel(),width=ow,height=oh,ox=float(ox),oy=float(oy))

def cases():
    rng=np.random.default_rng(240)
    matrices=[[1.,0,0,0,1,0,0,0,1], [1.,0,.375,0,1,-.25,0,0,1],
              [1.1,.125,.3,-.0625,.9,-.2,.0125,-.025,1]]
    for dtype,mode,f,border in itertools.product(TYPES,range(6),[0,1,3,4],range(5)):
        c=2 if mode==0 else 3 if mode in (1,3) else 4
        a=rng.uniform(.05,.95,(c,5,6));maximum=255 if dtype=='u8' else 65535 if dtype=='u16' else 1
        if mode==5:a[:3]*=a[3]
        if maximum!=1:a=np.floor(a*maximum+.5)
        index=len(cases.__name__)+mode+f+border
        yield dict(type=dtype,w=6,h=5,c=c,values=a.ravel().tolist(),roi=[1,1,4,3],width=7,height=6,ox=-.125,oy=.25,
                   expand=False,matrix=matrices[index%3],filter=f,pixels=mode,missing=0,border=border,fill=[],validity=[1]*30,
                   layout=(mode+f+border)%8,fx=1.,fy=1.,window=[1,1,4,3])
    for matrix,expand,f,footprint,border in itertools.product(matrices,[False,True],[0,1,3,4],[1.,2.25],[0,4]):
        if f==0 and footprint!=1:continue
        yield dict(type='f64',w=6,h=5,c=1,values=rng.uniform(-2,3,30).tolist(),roi=[0,0,6,5],width=7,height=6,ox=0.,oy=0.,expand=expand,matrix=matrix,filter=f,pixels=0,missing=0,border=border,fill=[.37],validity=[1]*30,layout=6,fx=footprint,fy=footprint,window=[])
    for missing,border in itertools.product([0,1],range(5)):
        yield dict(type='f32',w=3,h=2,c=1,values=[0.,.2,.4,.6,.8,1.],roi=[0,0,3,2],width=4,height=3,ox=0.,oy=0.,expand=False,matrix=matrices[1],filter=1,pixels=0,missing=missing,border=border,fill=[],validity=[1,0,1,1,1,1],layout=7,fx=1.,fy=1.,window=[])

def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('consumer',type=Path);p.add_argument('--report',type=Path);args=p.parse_args()
    requests=list(cases())
    with tempfile.TemporaryDirectory() as tmp:
        path=Path(tmp)/'queries.json';path.write_text(json.dumps(requests))
        observed=json.loads(subprocess.check_output([str(args.consumer.resolve()),str(path)],text=True))
    worst32=worst64=0.;integer_differences=errors=scipy_cases=0;scipy_error=0.
    for i,(q,actual) in enumerate(zip(requests,observed,strict=True)):
        expected=reference(q)
        if 'error' in expected:
            assert actual==expected,(i,q,actual,expected);errors+=1;continue
        assert 'error' not in actual,(i,q,actual)
        for key in ('width','height','ox','oy'):assert actual[key]==expected[key],(i,key,actual,expected)
        a=np.array(actual['values']);b=expected['values'];scale=max(1.,max(abs(float(x)) for x in q['values']))
        delta=float(np.max(abs(a-b),initial=0))
        if q['type'] in ('u8','u16'):
            differing=a!=b
            assert delta<=1,(i,q,delta,a,b)
            boundary=expected['unrounded'][differing]
            assert np.all(abs(boundary-(np.floor(boundary)+.5))<5e-8),(i,q,a,b,boundary)
            integer_differences+=int(np.sum(differing))
        elif q['type']=='f32':
            worst32=max(worst32,delta/scale);assert delta/scale<3e-7,(i,q,delta,a,b)
        else:
            worst64=max(worst64,delta/scale);assert delta/scale<1e-14,(i,q,delta,a,b)
        if q['pixels']==0 and q['type'] in ('f32','f64') and q['filter'] in (0,1) and q['fx']==q['fy']==1 and all(q['validity']):
            rx,ry,rw,rh=q['roi'];wx,wy,ow,oh=q['window'] or [0,0,expected['width'],expected['height']]
            yy,xx=np.indices((oh,ow));target=np.stack([(xx+wx+expected['ox']).ravel(),(yy+wy+expected['oy']).ravel(),np.ones(xx.size)])
            coordinates=np.linalg.solve(np.array(q['matrix']).reshape(3,3),target)
            coordinates=np.array([coordinates[1]/coordinates[2]-ry,coordinates[0]/coordinates[2]-rx]).reshape(2,oh,ow)
            # The public nearest policy selects an integer first, then extends
            # the index. SciPy's continuous mirror extension has a different
            # negative-half tie, so pass the already selected integer centers.
            if q['filter']==0:coordinates=np.floor(coordinates+.5)
            input=np.array(q['values'],dtype=TYPES[q['type']]).astype(float).reshape(q['c'],q['h'],q['w'])[:,ry:ry+rh,rx:rx+rw]
            control=np.array([ndimage.map_coordinates(plane,coordinates,order=q['filter'],mode=['nearest','reflect','mirror','grid-wrap','grid-constant'][q['border']],cval=(q['fill'] or [0.]*q['c'])[c],prefilter=False) for c,plane in enumerate(input)]).astype(TYPES[q['type']]).ravel()
            err=float(np.max(abs(a-control),initial=0))/scale
            assert err<(3e-7 if q['type']=='f32' else 1e-14),(i,q,err,a,control)
            scipy_error=max(scipy_error,err);scipy_cases+=1
    report=dict(cases=len(requests),expected_failures=errors,float32_scaled_error=worst32,float64_scaled_error=worst64,integer_differing_samples=integer_differences,integer_boundary_gate=5e-8,scipy_controls=scipy_cases,scipy_scaled_error=scipy_error,gates=dict(float32_scaled=3e-7,float64_scaled=1e-14),numpy=np.__version__,scipy=scipy.__version__)
    print(json.dumps(report,indent=2))
    if args.report:args.report.write_text(json.dumps(report,indent=2)+'\n')
if __name__=='__main__':main()
