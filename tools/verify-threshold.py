#!/usr/bin/env python3
"""Independent exact histogram, Decimal neighborhood and SciPy/skimage controls."""
import argparse
import bisect
import copy
from decimal import Decimal,localcontext
from fractions import Fraction
import json
import math
from pathlib import Path
import subprocess
import tempfile
import numpy as np
import scipy
from scipy import ndimage
import skimage
from skimage.filters import threshold_otsu,threshold_local,threshold_sauvola

DTYPES={'u8':np.uint8,'u16':np.uint16,'f32':np.float32,'f64':np.float64}
Y=np.array([87098/409605,175762/245763,12673/175545])
D=Decimal.from_float
class Invalid(Exception):pass

def finite_number(v):return float(v)
def histogram(h,lo,hi):
    if not 2<=len(h)<=65536 or not math.isfinite(lo) or not math.isfinite(hi) or lo>=hi or sum(h)>2**64-1:return {'error':'invalidParameter'}
    n=sum(h)
    if not n:return {'error':'invalidSample'}
    weighted=sum(i*c for i,c in enumerate(h));prefix=0;left=0;best=None;index=next(i for i,v in enumerate(h) if v)
    for i,c in enumerate(h[:-1]):
        left+=c;prefix+=i*c
        if not left or left==n:continue
        score=Fraction((weighted*left-prefix*n)**2,left*(n-left))
        if best is None or score>best:best=score;index=i
    f=(index+.5)/len(h)
    # High-precision convex center: compare numerically, not a production helper.
    with localcontext() as ctx:
        ctx.prec=1200
        value=float(D(lo)*(1-D(f))+D(hi)*D(f))
    return dict(threshold=value,samples=n,bin=index,bins=len(h),degenerate=sum(c>0 for c in h)==1)

def reflect(i,n,mode):
    if 0<=i<n:return i
    if mode==4:return None
    if mode==0:return max(0,min(i,n-1))
    if n==1:return 0
    if mode==3:return i%n
    # Fold through a independently constructed periodic lookup table.
    period=list(range(n))+list(range(n-1,-1,-1)) if mode==1 else list(range(n))+list(range(n-2,0,-1))
    return period[i%len(period)]

def source_data(q):
    a=np.array([finite_number(v) for v in q['values']],dtype=DTYPES[q['type']]).astype(np.float64).reshape(q['c'],q['h'],q['w'])
    maximum=255 if q['type']=='u8' else 65535 if q['type']=='u16' else 1
    if q['signal']==0:
        a=a[q['plane']]
        if q['domain']==1:a=a/maximum
        good=np.isfinite(a)
        if q['domain']==1:good&=(a>=0)&(a<=1)
    else:
        rgb=a[[q['red'],q['green'],q['blue']]]/maximum
        good=np.isfinite(rgb).all(axis=0)&(rgb>=0).all(axis=0)&(rgb<=1).all(axis=0)
        if q['signal']==2:
            with np.errstate(invalid='ignore'):rgb=np.where(rgb<=.04045,rgb/12.92,((rgb+.055)/1.055)**2.4)
        a=np.einsum('c,cyx->yx',Y,rgb)
    good&=np.array(q.get('validity',[1]*(q['w']*q['h']))).reshape(q['h'],q['w'])!=0
    return a,good

def predicate(v,t,comparison,upper=0,left=True,right=True):
    if comparison==0:return v>t
    if comparison==1:return v>=t
    if comparison==2:return v<t
    if comparison==3:return v<=t
    inside=(v>=t if left else v>t) and (v<=upper if right else v<upper)
    return inside if comparison==4 else not inside

def oracle(q):
    if q['kind']=='hist':return histogram(q['counts'],q['lower'],q['upper'])
    data,valid=source_data(q);x0,y0,w,h=q['roi'];n=q['w']*q['h']
    member=np.array(q.get('estimation',[1]*n)).reshape(q['h'],q['w'])!=0
    application=np.array(q.get('application',[255]*n)).reshape(q['h'],q['w'])
    if q['kind']=='otsu':
        samples=[]
        for y in range(y0,y0+h):
            for x in range(x0,x0+w):
                if not member[y,x]:continue
                if not valid[y,x]:
                    if q['missing']:return {'error':'invalidSample'}
                    continue
                v=float(data[y,x])
                if q['range'] and not q['lower']<=v<=q['upper']:
                    if q['outside']==0:return {'error':'invalidSample'}
                    if q['outside']==1:continue
                    v=max(q['lower'],min(q['upper'],v))
                samples.append(v)
        if not samples:return {'error':'invalidSample'}
        if min(samples)==max(samples):return dict(threshold=samples[0],samples=len(samples),bin=0,bins=0,degenerate=True)
        lo,hi=(q['lower'],q['upper']) if q['range'] else (min(samples),max(samples))
        # The contract declares rounded binary64 uniform edges. Construct all
        # edges, then use an upper-bound lookup rather than production's guess.
        edges=[]
        for i in range(q['bins']+1):
            f=i/q['bins'];v=lo*(1-f)+hi*f
            if not math.isfinite(v):
                scale=max(abs(lo),abs(hi));v=min(1,max(-1,lo/scale*(1-f)+hi/scale*f))*scale
            edges.append(max(lo,min(hi,v)))
        counts=[0]*q['bins']
        for v in samples:counts[min(q['bins']-1,max(0,bisect.bisect_right(edges,v)-1))]+=1
        return histogram(counts,lo,hi)
    out=np.zeros((2,h,w));thresholds=np.full((h,w),np.nan);observations=np.zeros((h,w));scale=max(1e-300,float(np.max(np.abs(data[valid]),initial=0)))
    radius=q.get('radius',0);weights=np.ones((2*radius+1,2*radius+1))
    if q.get('method')==1:
        with np.errstate(over='ignore'):axis=np.exp(-.5*(np.arange(-radius,radius+1)/q['sigma'])**2)
        axis/=axis.sum();weights=np.outer(axis,axis)
    with localcontext() as ctx:
        ctx.prec=1200
        for yy in range(h):
            for xx in range(w):
                x,y=x0+xx,y0+yy;apply=application[y,x]
                if apply not in (0,255):return {'error':'invalidMask'}
                if not apply:continue
                center_good=valid[y,x];v=float(data[y,x]);observations[yy,xx]=v
                if q['kind']!='field' and not center_good:
                    if q['missing']:return {'error':'invalidSample'}
                    continue
                if q['kind']=='fixed':t=q['lower']
                else:
                    entries=[]
                    for dy in range(-radius,radius+1):
                        for dx in range(-radius,radius+1):
                            weight=float(weights[dy+radius,dx+radius])
                            if weight==0:continue
                            sx,sy=reflect(x+dx,q['w'],q['border']),reflect(y+dy,q['h'],q['border'])
                            if sx is None or sy is None:
                                z=q['constant'];good=math.isfinite(z) and (q['signal']==0 and q['domain']==0 or 0<=z<=1)
                            else:
                                if not member[sy,sx]:continue
                                z=float(data[sy,sx]);good=valid[sy,sx]
                            if not good:
                                if q['missing']:return {'error':'invalidSample'}
                                continue
                            entries.append((D(z),D(weight)))
                    if not entries:
                        if q['missing']:return {'error':'invalidSample'}
                        continue
                    mass=sum(b for a,b in entries);mean=sum(a*b for a,b in entries)/mass
                    if q['method']==2 and q['k']:
                        variance=sum(b*(a-mean)**2 for a,b in entries)/mass
                        relative=float(variance.sqrt())/q['dynamic_range']
                        if not math.isfinite(relative):return {'error':'invalidSample'}
                        factor=1+q['k']*(relative-1)
                        t=float(mean)*factor-q['offset']
                    else:t=float(mean)-q['offset']
                    if not math.isfinite(t):return {'error':'invalidSample'}
                thresholds[yy,xx]=t
                if q['kind']=='field':out[:,yy,xx]=t,1
                else:out[:,yy,xx]=255*predicate(v,t,q['comparison'],q.get('upper',0),q.get('include_lower',True),q.get('include_upper',True)),255
    return dict(values=out.ravel().tolist(),thresholds=thresholds.ravel().tolist(),observations=observations.ravel().tolist(),scale=scale)

def cases():
    rng=np.random.default_rng(242)
    for n in (2,3,4,8,17,256,1024):
        for i in range(12):yield dict(kind='hist',counts=rng.integers(0,100000,size=n).tolist(),lower=-7.,upper=13.)
    for h in ([1,2,1],[1,0,1],[0,2,0,0],[0,0],[2**64-1,0],[2**64-1,1],*[[(2**64-4)//3+d for d in shape] for shape in [(0,1,0),(0,1,1),(1,0,0),(0,0,1)]]):
        yield dict(kind='hist',counts=h,lower=-1.,upper=1.)
    large=[0]*65536;large[0]=(2**64-4)//3;large[32767]=(2**64-4)//3+1;large[-1]=(2**64-4)//3
    yield dict(kind='hist',counts=large,lower=-1.,upper=1.)
    for bins in (2,3,7,256):
        yield dict(type='f64',w=3,h=1,c=1,values=[-1.7976931348623157e308,0,1.7976931348623157e308],roi=[0,0,3,1],signal=0,domain=0,plane=0,red=0,green=1,blue=2,layout=2,missing=0,kind='otsu',bins=bins,range=0,lower=0,upper=1,outside=0)
    for typ in DTYPES:
        maximum=255 if typ=='u8' else 65535 if typ=='u16' else 1
        for w,h in ((1,1),(2,3),(7,5)):
            raw=rng.random((4,h,w));raw=np.floor(raw*maximum+.5) if maximum>1 else raw
            base=dict(type=typ,w=w,h=h,c=4,values=raw.ravel().tolist(),roi=[0,0,w,h],signal=0,domain=0,plane=2,red=2,green=0,blue=1,layout=0,missing=0)
            for comparison in range(6):
                for left,right in ((True,True),(False,False),(True,False),(False,True)):
                    yield dict(base,kind='fixed',comparison=comparison,lower=.3*maximum,upper=.7*maximum,include_lower=left,include_upper=right,layout=comparison%8)
            for bins in (2,7,256):
                for mode in range(3):
                    q=dict(base,kind='otsu',bins=bins,range=int(mode>0),lower=.2*maximum,upper=.8*maximum,outside=mode)
                    q['estimation']=[int(i%4!=0) for i in range(w*h)];yield q
            for method in range(3):
                for border in range(5):
                    for kind in ('field','adaptive'):
                        yield dict(base,kind=kind,method=method,border=border,radius=2,sigma=.8,offset=.013*maximum,k=.2,dynamic_range=.5*maximum,constant=.3*maximum,comparison=border%4,layout=border%8)
            for signal in (1,2):
                for method in range(3):
                    q=dict(base,kind='field',signal=signal,method=method,border=2,radius=2,sigma=1.1,offset=.01,k=.3,dynamic_range=.5,constant=0,comparison=0,layout=7)
                    yield q;yield dict(q,kind='adaptive')
            q=dict(base,kind='field',method=1,border=0,radius=2,sigma=.7,offset=0,k=.2,dynamic_range=1,constant=0,comparison=0,layout=6)
            q['estimation']=[int(i%3!=0) for i in range(w*h)];q['validity']=[int(i%5!=0) for i in range(w*h)];q['application']=[255 if i%4!=0 else 0 for i in range(w*h)]
            yield q;yield dict(q,kind='adaptive');yield dict(q,missing=1)
    for method in range(3):
        yield dict(type='f64',w=3,h=1,c=1,values=[.1,.4,.9],roi=[0,0,3,1],signal=0,domain=0,plane=0,red=0,green=1,blue=2,layout=2,missing=0,kind='field',method=method,border=1,radius=128,sigma=32,offset=.01,k=.2,dynamic_range=.5,constant=0,comparison=0)
    for comparison in range(6):
        for left,right in ((True,True),(False,False),(True,False),(False,True)):
            yield dict(type='f64',w=3,h=1,c=1,values=[0,1,2],roi=[0,0,3,1],signal=0,domain=0,plane=0,red=0,green=1,blue=2,layout=7,missing=0,kind='fixed',comparison=comparison,lower=1,upper=1,include_lower=left,include_upper=right)
    raw=rng.random((35,33))
    for method in range(3):
        yield dict(type='f64',w=33,h=35,c=1,values=raw.ravel().tolist(),roi=[16,17,1,1],signal=0,domain=0,plane=0,red=0,green=1,blue=2,layout=6,missing=0,kind='field',method=method,border=1,radius=128,sigma=32,offset=0,k=.2,dynamic_range=.5,constant=0,comparison=0)
    raw=np.full((35,33),1e-138);raw[17,16]=np.nextafter(1e-138,np.inf)
    yield dict(type='f64',w=33,h=35,c=1,values=raw.ravel().tolist(),roi=[16,17,1,1],signal=0,domain=0,plane=0,red=0,green=1,blue=2,layout=6,missing=0,kind='field',method=2,border=1,radius=128,sigma=32,offset=0,k=.2,dynamic_range=1e-156,constant=0,comparison=0)
    for profile in ('ordinary','flat','tiny'):
        raw=rng.random((35,33))
        if profile=='flat':raw=.5+raw*1e-12
        if profile=='tiny':raw=(1+raw)*1e-280
        for method in range(3):
            q=dict(type='f64',w=33,h=35,c=1,values=raw.ravel().tolist(),roi=[0,0,33,35],signal=0,domain=0,plane=0,red=0,green=1,blue=2,layout=6,missing=0,kind='field',method=method,border=1,radius=3,sigma=1.1,offset=0,k=.2,dynamic_range=3e-280 if profile=='tiny' else .5,constant=0,comparison=0)
            yield q
    # Finite HDR and large-offset variance, center holes and absolute comparison boundaries.
    for scale,offset in ((1e-280,0),(1,0),(1e280,0),(1e140,1e150)):
        raw=np.array([-2,-1,0,1,2,3,-3,2,-1],dtype=float)*scale+offset
        for method in range(3):
            yield dict(type='f64',w=3,h=3,c=1,values=raw.tolist(),roi=[0,0,3,3],signal=0,domain=0,plane=0,red=0,green=1,blue=2,layout=6,missing=0,kind='field',method=method,border=0,radius=1,sigma=.9,offset=.01*scale,k=.2,dynamic_range=4*max(scale,abs(offset)),constant=0,comparison=0)
    for value in (0,1,-1,1.7976931348623157e308):
        for method in range(3):
            yield dict(type='f64',w=3,h=1,c=1,values=[value]*3,roi=[0,0,3,1],signal=0,domain=0,plane=0,red=0,green=1,blue=2,layout=3,missing=0,kind='field',method=method,border=1,radius=2,sigma=1,offset=0,k=.2,dynamic_range=1.7976931348623157e308,constant=0,comparison=0)

def main():
    p=argparse.ArgumentParser();p.add_argument('consumer',type=Path);p.add_argument('--report',type=Path);a=p.parse_args()
    assert np.__version__=='2.5.5' and scipy.__version__=='1.18.1' and skimage.__version__=='0.26.0'
    requests=list(cases())
    with tempfile.TemporaryDirectory() as tmp:
        path=Path(tmp)/'requests.json';path.write_text(json.dumps(requests,allow_nan=False))
        observed=json.loads(subprocess.check_output([str(a.consumer.resolve()),str(path)],text=True))
    worst_field=0.;worst_otsu=0.;failures=0;histograms=0;boundary_differences=0;scipy_cases=0;scipy_error=0.;skimage_histograms=0;skimage_sauvola=0
    for i,(q,got) in enumerate(zip(requests,observed,strict=True)):
        expected=oracle(q)
        if 'error' in expected:
            assert got==expected,(i,q,got,expected);failures+=1;continue
        assert 'error' not in got,(i,q,got)
        if q['kind'] in ('hist','otsu'):
            for key in ('samples','bin','bins','degenerate'):assert got[key]==expected[key],(i,key,q,got,expected)
            error=abs(got['threshold']-expected['threshold'])/max(abs(q.get('lower',0)),abs(q.get('upper',0)),abs(expected['threshold']),1e-300)
            assert error<4e-16,(i,q,error,got,expected);worst_otsu=max(worst_otsu,error)
            if q['kind']=='hist' and sum(q['counts'])<2**32 and not expected['degenerate']:
                centers=np.linspace(q['lower'],q['upper'],len(q['counts']),endpoint=False)+(q['upper']-q['lower'])/(2*len(q['counts']))
                control=threshold_otsu(hist=(np.array(q['counts'],dtype=np.float64),centers));assert abs(control-got['threshold'])<1e-12;skimage_histograms+=1
            histograms+=1;continue
        v=np.array(got['values']).reshape(2,q['roi'][3],q['roi'][2]);e=np.array(expected['values']).reshape(v.shape)
        np.testing.assert_array_equal(v[1],e[1],err_msg=str((i,q)))
        if q['kind']=='field':
            # Relative to measurement scale, never a hidden absolute unit tolerance.
            err=float(np.max(np.abs(v[0]-e[0]),initial=0))/expected['scale'];worst_field=max(worst_field,err)
            assert err<3e-15,(i,q,err,v,e)
            if q['signal']==0 and 'estimation' not in q and 1e-100<max(abs(float(x)) for x in q['values'])<1e6 and q['w']*q['h']>1 and (q['method']!=2 or np.std(np.array(q['values'],dtype=float))>1e-8):
                source,_=source_data(q);mode=['nearest','reflect','mirror','wrap','constant'][q['border']];side=2*q['radius']+1
                if q['method']==1:
                    control=ndimage.gaussian_filter(source,q['sigma'],radius=q['radius'],mode=mode,cval=q['constant'],output=np.float64)-q['offset']
                else:
                    mean=ndimage.uniform_filter(source,side,mode=mode,cval=q['constant'],output=np.float64)
                    if q['method']==0:control=mean-q['offset']
                    else:
                        squared=ndimage.uniform_filter(source*source,side,mode=mode,cval=q['constant']**2,output=np.float64)
                        deviation=np.sqrt(np.maximum(0,squared-mean*mean));control=mean*(1+q['k']*(deviation/q['dynamic_range']-1))-q['offset']
                x0,y0,ow,oh=q['roi'];control=control[y0:y0+oh,x0:x0+ow]
                delta=float(np.max(abs(control-v[0])))/expected['scale'];assert delta<5e-15,(i,q,delta);scipy_error=max(scipy_error,delta);scipy_cases+=1
                if q['method']==2 and q['border']==2:
                    external=threshold_sauvola(source,side,k=q['k'],r=q['dynamic_range'])-q['offset']
                    external=external[y0:y0+oh,x0:x0+ow]
                    delta=float(np.max(abs(external-v[0])))/expected['scale'];assert delta<5e-15,(i,q,delta);skimage_sauvola+=1
        else:
            delta=v[0]!=e[0]
            if np.any(delta):
                assert q['kind']=='adaptive',(i,q,v,e)
                t=np.array(expected['thresholds']).reshape(delta.shape);z=np.array(expected['observations']).reshape(delta.shape)
                assert np.all(abs(t[delta]-z[delta])<=3e-15*expected['scale']),(i,q,v,e)
                boundary_differences+=int(delta.sum())
    report=dict(gates=dict(otsu_scaled=4e-16,field_scaled=3e-15,local_reference_scaled=5e-15),cases=len(requests),expected_failures=failures,exact_otsu_cases=histograms,otsu_scaled_error=worst_otsu,field_scaled_error=worst_field,boundary_mask_differences=boundary_differences,skimage_histogram_controls=skimage_histograms,skimage_sauvola_controls=skimage_sauvola,local_reference_controls=scipy_cases,local_reference_max_error=scipy_error)
    print(json.dumps(report,indent=2))
    if a.report:a.report.write_text(json.dumps(report,indent=2)+'\n')
if __name__=='__main__':main()
