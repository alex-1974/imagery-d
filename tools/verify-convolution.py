#!/usr/bin/env python3
"""Independent direct 2-D neighborhood/color oracle plus pinned SciPy control."""
import argparse
import copy
import json
import math
from pathlib import Path
import subprocess
import tempfile
import numpy as np
import scipy
from scipy import ndimage

DTYPES={'u8':np.uint8,'u16':np.uint16,'f32':np.float32,'f64':np.float64}
Y=np.array([87098/409605,175762/245763,12673/175545])
class Invalid(Exception):pass

def value(v):return float(v) if not isinstance(v,str) else float(v)
def mapped(i,n,border):
    if 0<=i<n:return i
    if border==4:return None
    if border==0:return min(n-1,max(0,i))
    if n==1:return 0
    period=n if border==3 else 2*n if border==1 else 2*(n-1)
    i%=period
    return i if i<n else period-1-i if border==1 else period-i

def weights(q):
    if q['kind']=='unsharp':
        x=np.arange(-q['radius'],q['radius']+1,dtype=float)
        with np.errstate(over='ignore'):k=np.exp(-.5*(x/q['sigma'])**2)
        k/=sum(k);return np.outer(k,k),q['radius'],q['radius']
    if q['split']:
        x=np.array(q['hx'],dtype=float);y=np.array(q['hy'],dtype=float)
        if q['norm']==1:x/=sum(x);y/=sum(y)
        if q['norm']==2:x/=q['divisor']
        return np.outer(y,x),q['ax'],q['ay']
    k=np.array(q['weights'],dtype=float).reshape(q['kh'],q['kw'])
    if q['norm']==1:k/=sum(k.ravel())
    if q['norm']==2:k/=q['divisor']
    return k,q['ax'],q['ay']

def linear(rgb,transfer):
    if not np.all(np.isfinite(rgb)) or np.any(rgb<0) or np.any(rgb>1):raise Invalid()
    return np.where(rgb<=.04045,rgb/12.92,((rgb+.055)/1.055)**2.4) if transfer else rgb.copy()
def encoded(rgb,transfer):
    return np.where(rgb<=.0031308,12.92*rgb,1.055*np.maximum(rgb,0)**(1/2.4)-.055) if transfer else rgb

def oracle(q,quantize=True):
    c,h,w=q['c'],q['h'],q['w'];typ=q['type'];maximum=255 if typ=='u8' else 65535 if typ=='u16' else 1
    source=np.array([value(v) for v in q['values']],dtype=DTYPES[typ]).astype(float).reshape(c,h,w)
    x0,y0,ow,oh=q['roi'];out=source[:,y0:y0+oh,x0:x0+ow].copy()
    selection=np.array(q.get('selection',[255]*(w*h))).reshape(h,w)
    valid=np.array(q.get('validity',[1]*(w*h))).reshape(h,w)
    matrix,ax,ay=weights(q);is_sharp=q['kind']=='unsharp';luma=is_sharp and q['mode']==1
    if is_sharp and q['amount']==0:return {'values':out.ravel().tolist()}
    def sample(x,y,channel):
        sx,sy=mapped(x,w,q['border']),mapped(y,h,q['border'])
        if sx is None or sy is None:v=q['constant'][channel] if q['constant'] else 0
        else:
            if not valid[sy,sx]:raise Invalid()
            v=source[channel,sy,sx]
        if not math.isfinite(v):raise Invalid()
        if is_sharp and q['units']==1 and not 0<=v<=maximum:raise Invalid()
        return v
    def rgb_at(x,y):return linear(np.array([sample(x,y,i)/maximum for i in range(3)]),q['transfer'])
    try:
        for yy in range(oh):
            for xx in range(ow):
                x,y=x0+xx,y0+yy;coverage=selection[y,x]/255
                if not coverage:continue
                for channel in range(1 if luma else c):
                    if not luma and not q['affected'][channel]:continue
                    terms=[]
                    for ky in range(matrix.shape[0]):
                        for kx in range(matrix.shape[1]):
                            coeff=matrix[ky,kx]
                            if coeff==0:continue
                            sign=-1 if q['op']==1 else 1
                            sx,sy=x+sign*(kx-ax),y+sign*(ky-ay)
                            datum=float(rgb_at(sx,sy)@Y) if luma else sample(sx,sy,channel)
                            terms.append(float(coeff)*datum)
                    filtered=math.fsum(terms)
                    if not math.isfinite(filtered):raise Invalid()
                    if luma:
                        rgb=rgb_at(x,y);l=float(rgb@Y);detail=l-filtered
                        if abs(detail)<=q['threshold']:continue
                        desired=np.clip(l+q['amount']*detail,0,1)
                        scaled=rgb*(desired/l) if l>0 else np.zeros(3)
                        result=encoded(np.clip(rgb+coverage*(scaled-rgb),0,1),q['transfer'])*maximum
                        if quantize:
                            result=np.floor(np.clip(result,0,maximum)+.5) if maximum>1 else result.astype(DTYPES[typ]).astype(float)
                        out[:3,yy,xx]=result
                    else:
                        original=source[channel,y,x]
                        if is_sharp:
                            original=sample(x,y,channel);detail=original-filtered
                            threshold=q['threshold']*(maximum if q['units']==1 else 1)
                            if abs(detail)<=threshold:continue
                            result=original+q['amount']*detail
                        else:result=filtered+q['bias']
                        if coverage<1:original=sample(x,y,channel);result=original+coverage*(result-original)
                        if not math.isfinite(result):raise Invalid()
                        if 'clip' in q:result=np.clip(result,*q['clip'])
                        if quantize:
                            if maximum>1:result=math.floor(min(maximum,max(0,result))+.5)
                            else:result=float(DTYPES[typ](result))
                        if not math.isfinite(result):raise Invalid()
                        out[channel,yy,xx]=result
    except Invalid:return {'error':'invalidSample'}
    return {'values':out.ravel().tolist()}

def cases():
    rng=np.random.default_rng(241)
    for typ in DTYPES:
        maximum=255 if typ=='u8' else 65535 if typ=='u16' else 1
        for w,h in [(1,1),(2,3),(7,5)]:
            raw=rng.random((4,h,w));raw=np.floor(raw*maximum+.5) if maximum>1 else raw
            base=dict(type=typ,w=w,h=h,c=4,values=raw.ravel().tolist(),roi=[0,0,w,h],affected=[True,True,True,False],constant=[.3*maximum]*4,bias=0,layout=0,kind='conv',split=False,op=0,norm=0,divisor=1,kw=1,kh=1,weights=[1],ax=0,ay=0)
            for border in range(5):
                for op in range(2):
                    for k,ax,ay in [(np.array([[1,-2],[0,3],[2,-1]]),0,2),(np.array([[0,1,0],[1,-4,1],[0,1,0]]),1,1),(np.array([[1,2,1]]),2,0)]:
                        q=dict(base,border=border,op=op,kw=k.shape[1],kh=k.shape[0],weights=k.ravel().tolist(),ax=ax,ay=ay,layout=border%4)
                        yield q
                    q=dict(base,border=border,op=op,split=True,hx=[1,3,2],hy=[1,2],ax=0,ay=1,norm=1,layout=op+1)
                    yield q
                    yield dict(q,norm=0)
                    yield dict(q,norm=2,divisor=3)
                for mode in range(2):
                    q=dict(base,kind='unsharp',sigma=.8,radius=2,amount=1.5,threshold=.01 if mode else .01*maximum,mode=mode,units=1 if mode else 0,transfer=1,border=border,layout=border%4)
                    yield q
            for i in range(4):
                q=dict(base,border=1,kw=2,kh=2,weights=[1,-1,2,3],ax=i%2,ay=i//2,norm=2,divisor=3,bias=.1*maximum,clip=[.1*maximum,.8*maximum])
                q['selection']=[[0,128,255][j%3] for j in range(w*h)]
                q['validity']=[int(j%5!=0) for j in range(w*h)]
                yield q
            for amount in (0,1):
                q=dict(base,kind='unsharp',sigma=1e-100,radius=3,amount=amount,threshold=0,mode=0,units=0,transfer=0,border=0)
                yield q
    for typ in DTYPES:
        maximum=255 if typ=='u8' else 65535 if typ=='u16' else 1
        for pattern in ('impulse','constant','checker','signed'):
            if pattern=='signed' and typ in ('u8','u16'):continue
            v=np.zeros((1,5,7))
            if pattern=='impulse':v[0,2,3]=maximum
            elif pattern=='constant':v[:]=.37*maximum
            elif pattern=='checker':v[0]=(np.indices((5,7)).sum(axis=0)%2)*maximum
            else:v[0]=(np.arange(35).reshape(5,7)-17)/7
            if maximum>1:v=np.floor(v+.5)
            for border in range(5):
                yield dict(type=typ,w=7,h=5,c=1,values=v.ravel().tolist(),roi=[1,1,5,3],affected=[True],constant=[.3*maximum],bias=0,layout=2,kind='conv',split=False,op=1,norm=1,divisor=1,kw=3,kh=2,weights=[1,2,1,3,2,3],ax=1,ay=0,border=border)
                yield dict(type=typ,w=7,h=5,c=1,values=v.ravel().tolist(),roi=[0,0,7,5],affected=[True],constant=[0],bias=0,layout=3,kind='unsharp',split=False,op=0,norm=0,divisor=1,kw=1,kh=1,weights=[1],ax=0,ay=0,border=border,sigma=1.1,radius=3,amount=1.7,threshold=.02*maximum,mode=0,units=0,transfer=0)

    # Fractional coverage needs its original even when the kernel center is zero.
    for typ in ('f32','f64'):
        for coverage in (0,128,255):
            yield dict(type=typ,w=3,h=1,c=1,values=[2,'nan',4],roi=[1,0,1,1],affected=[True],constant=[0],bias=0,layout=3,kind='conv',split=False,op=0,norm=0,divisor=1,kw=3,kh=1,weights=[1,0,1],ax=1,ay=0,border=0,selection=[0,coverage,0],validity=[1,0,1])

def main():
    p=argparse.ArgumentParser();p.add_argument('executable',type=Path);p.add_argument('--report',type=Path);a=p.parse_args()
    assert scipy.__version__=='1.17.1',scipy.__version__;requests=list(cases())
    with tempfile.TemporaryDirectory() as tmp:
        path=Path(tmp)/'cases.json';path.write_text(json.dumps(requests))
        actual=json.loads(subprocess.check_output([str(a.executable.resolve()),str(path)],text=True))
    maximum_error={k:0. for k in DTYPES};failures=0;half_boundaries=0;scipy_cases=0;scipy_max=0.
    for index,(q,got) in enumerate(zip(requests,actual,strict=True)):
        expected=oracle(q)
        if 'error' in expected:
            assert got==expected,(index,q,got,expected);failures+=1;continue
        assert 'values' in got,(index,q,got)
        wanted=np.array([value(v) for v in expected['values']]);observed=np.array([value(v) for v in got['values']]);finite=np.isfinite(wanted)
        assert np.array_equal(np.isnan(wanted),np.isnan(observed)),(index,q,got)
        delta=np.abs(wanted[finite]-observed[finite]);err=float(delta.max(initial=0));maximum_error[q['type']]=max(maximum_error[q['type']],err)
        tol=1 if q['type'] in ('u8','u16') else 2e-6 if q['type']=='f32' else 2e-14
        assert err<=tol,(index,q,err,got,expected)
        if err and q['type'] in ('u8','u16'):
            raw=np.array(oracle(q,False)['values']);limit=255 if q['type']=='u8' else 65535
            raw=np.clip(raw,0,limit);distance=np.abs((raw-np.floor(raw))-.5)
            assert np.all(distance[np.abs(wanted-observed)>0]<1e-8),(index,q,raw,observed)
            half_boundaries+=1
        if q['kind']=='conv' and q['type']=='f64' and 'selection' not in q :
            matrix,ax,ay=weights(q);source=np.array(q['values']).reshape(q['c'],q['h'],q['w']);control=source.copy()
            for c,selected in enumerate(q['affected']):
                if selected:
                    fn=ndimage.convolve if q['op'] else ndimage.correlate
                    control[c]=fn(source[c],matrix,output=np.float64,mode=['nearest','reflect','mirror','wrap','constant'][q['border']],cval=q['constant'][c],origin=(ay-matrix.shape[0]//2,ax-matrix.shape[1]//2))+q['bias']
            x0,y0,ow,oh=q['roi'];err2=float(np.max(np.abs(control[:,y0:y0+oh,x0:x0+ow].ravel()-observed)));assert err2<2e-14,(index,q,err2);scipy_cases+=1;scipy_max=max(scipy_max,err2)
    report=dict(cases=len(requests),expected_failures=failures,max_absolute_error=maximum_error,integer_half_boundary_cases=half_boundaries,scipy_version=scipy.__version__,scipy_cases=scipy_cases,scipy_max_error=scipy_max)
    print(json.dumps(report,indent=2))
    if a.report:a.report.write_text(json.dumps(report,indent=2)+'\n')
if __name__=='__main__':main()
