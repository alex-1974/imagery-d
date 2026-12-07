#!/usr/bin/env python3
"""Independent seed geometry, component, footprint and morphology references."""
import argparse,collections,itertools,json,math,subprocess,tempfile
from pathlib import Path
import numpy as np
from fractions import Fraction
import scipy
from scipy import ndimage
import skimage
from skimage.morphology import thin,reconstruction

def neighborhood(y,x,h,w,eight):
    for dy,dx in itertools.product(range(-1,2),repeat=2):
        if not (dx or dy) or (not eight and dx and dy):continue
        yy,xx=y+dy,x+dx
        if 0<=yy<h and 0<=xx<w:yield yy,xx

def reference(q):
    x,y,w,h=q['roi'];shape=(q['h'],q['w']);selection=np.s_[y:y+h,x:x+w]
    value=np.array(q['values'],dtype=bool).reshape(shape)[selection].copy()
    valid=(np.array(q['internal'],dtype=bool)&np.array(q['validity'],dtype=bool)).reshape(shape)[selection].copy()
    value&=valid
    if q['kind']=='distance':
        if not math.isfinite(q['sx']) or not math.isfinite(q['sy']) or q['sx']<=0 or q['sy']<=0:return {'error':'invalidParameter'}
        seeds=[(yy,xx) for yy,xx in itertools.product(range(h),range(w)) if valid[yy,xx] and not value[yy,xx]]
        if q['outside']:
            seeds+=list(itertools.product([-1,h],range(-1,w+1)))+list(itertools.product(range(h),[-1,w]))
        seeds=sorted(seeds);out=np.zeros((4,h,w));sx2=Fraction(q['sx'])**2;sy2=Fraction(q['sy'])**2
        for yy,xx in itertools.product(range(h),range(w)):
            if not valid[yy,xx] or not seeds:continue
            measured=[math.hypot((xx-sx)*q['sx'],(yy-sy)*q['sy']) for sy,sx in seeds]
            # Exact dyadic squares establish nearest-source ordering even when
            # rounded hypot values lose a very small orthogonal component.
            best=min(range(len(seeds)),key=lambda i:((xx-seeds[i][1])**2*sx2+(yy-seeds[i][0])**2*sy2,*seeds[i]));sy,sx=seeds[best]
            if not math.isfinite(measured[best]):return {'error':'invalidSample'}
            out[:,yy,xx]=[measured[best],sx+x,sy+y,1]
        return {'values':out.ravel()}
    if q['kind']=='thin':value=thin(value)
    if q['kind']=='morph':
        def operation(src,dilate):
            result=np.zeros_like(src)
            for yy,xx in itertools.product(range(h),range(w)):
                if not valid[yy,xx]:continue
                observations=[]
                for dx,dy in q['offsets']:
                    nx,ny=xx+(-dx if dilate else dx),yy+(-dy if dilate else dy)
                    observations.append(bool(src[ny,nx]) if 0<=nx<w and 0<=ny<h else q['outside'])
                result[yy,xx]=any(observations) if dilate else all(observations)
            return result
        value=operation(value,q['operation'] in (0,3))
        if q['operation'] in (2,3):value=operation(value,q['operation']==2)
    if q['kind']=='cleanup':
        structure=ndimage.generate_binary_structure(2,2 if q['connectivity'] else 1)
        labels,count=ndimage.label(value,structure)
        for label in range(1,count+1):
            member=labels==label
            if int(member.sum())<q['minimum']:value[member]=False
        structure=ndimage.generate_binary_structure(2,1 if q['connectivity'] else 2)
        labels,count=ndimage.label((~value)&valid,structure)
        for label in range(1,count+1):
            member=labels==label
            border=member[0].any() or member[-1].any() or member[:,0].any() or member[:,-1].any()
            unknown=any(not valid[ny,nx] for yy,xx in zip(*np.where(member)) for ny,nx in neighborhood(yy,xx,h,w,not q['connectivity']))
            if q['holes'] and int(member.sum())<=q['holes'] and not border and not unknown:value[member]=True
    if q['kind']=='reconstruct':
        marker=np.array(q['marker'],dtype=bool).reshape(shape)[selection].copy()
        valid&=np.array(q['marker_validity'],dtype=bool).reshape(shape)[selection]
        dual=q['operation']==1
        if np.any((~marker if dual else marker)&(value if dual else ~value)&valid):return {'error':'invalidParameter'}
        allowed=(~value if dual else value)&valid;reached=(~marker if dual else marker)&valid
        queue=collections.deque(zip(*np.where(reached)))
        while queue:
            yy,xx=queue.popleft()
            for ny,nx in neighborhood(yy,xx,h,w,q['connectivity']==1):
                if allowed[ny,nx] and not reached[ny,nx]:reached[ny,nx]=True;queue.append((ny,nx))
        value=(~reached if dual else reached)&valid
        # A separate grayscale morphology implementation confirms the flood.
        a=marker.astype(float);b=value.astype(float)  # replaced with original constraint below
        constraint=np.array(q['values'],dtype=bool).reshape(shape)[selection]
        a[~valid]=1 if dual else 0;constraint=constraint.copy();constraint[~valid]=dual
        external=reconstruction(a,constraint.astype(float),method='erosion' if dual else 'dilation',footprint=ndimage.generate_binary_structure(2,2 if q['connectivity'] else 1))
        np.testing.assert_array_equal((external!=0)&valid,value)
    return {'values':np.array([value.astype(float)*255,valid.astype(float)*255]).ravel()}

def base(a,kind,index):
    h,w=a.shape
    return dict(kind=kind,w=w,h=h,values=(a.astype(int)*255).ravel().tolist(),internal=[1]*(w*h),validity=[1]*(w*h),roi=[0,0,w,h],layout=index%8)
def cases():
    for bits in range(512):
        a=np.array([bool(bits&(1<<i)) for i in range(9)]).reshape(3,3)
        q=base(a,'distance',bits);q.update(sx=2. if bits%2 else 1.,sy=.75 if bits%2 else 1.,outside=bits%5==0);yield q
        yield base(a,'thin',bits)
        q=base(a,'cleanup',bits);q.update(minimum=2,holes=2,connectivity=bits%2);yield q
        if bits<128:
            for operation in range(4):
                q=base(a,'morph',bits);q.update(offsets=[[0,0],[1,0],[0,-1]],operation=operation,outside=bits%2==0);yield q
            for operation,connectivity in itertools.product(range(2),repeat=2):
                q=base(a,'reconstruct',bits);marker=a.copy()
                if operation:marker[0,:]=True
                else:marker[0,:]=False
                q.update(marker=(marker.astype(int)*255).ravel().tolist(),marker_validity=[1]*9,operation=operation,connectivity=connectivity);yield q
    rng=np.random.default_rng(243)
    for i in range(24):
        a=rng.random((13,17))>.45;internal=(rng.random(a.size)>.1).astype(int).tolist();valid=(rng.random(a.size)>.07).astype(int).tolist()
        for kind in ['distance','thin','cleanup']:
            q=base(a,kind,i);q['internal']=internal;q['validity']=valid;q['roi']=[1,2,13,9]
            if kind=='distance':q.update(sx=10.**(-200 if i%3==0 else i%5),sy=10.**(200 if i%3==0 else 0),outside=i%2==0)
            if kind=='cleanup':q.update(minimum=3,holes=4,connectivity=i%2)
            yield q
    for shape in [(1,1),(1,7),(9,1),(2,2)]:
        for foreground in (False,True):
            a=np.full(shape,foreground)
            for kind in ['distance','thin','cleanup']:
                q=base(a,kind,3)
                if kind=='distance':q.update(sx=.25,sy=3.,outside=True)
                if kind=='cleanup':q.update(minimum=2,holes=4,connectivity=1)
                yield q
    # Equal dominant y distances must still compare the tiny x contribution.
    a=np.ones((3,5),bool);a[0,4]=False;a[2,1]=False
    for scale in [1.,2.**200,2.**-200]:
        q=base(a,'distance',6);q.update(sx=1e-200*scale,sy=1e200*scale,outside=False);yield q
    q=base(np.ones((3,3),bool),'distance',0);q.update(sx=0.,sy=1.,outside=False);yield q
    yy,xx=np.indices((17,23));disk=(xx-11)**2+(yy-8)**2<=64
    for sx,sy in [(1.,1.),(.1,1.1),(2.7,math.pi),(2.**-200,2.**-199)]:
        q=base(disk,'distance',5);q.update(sx=sx,sy=sy,outside=False);yield q
    ring=disk&((xx-11)**2+(yy-8)**2>9)
    yield base(ring,'thin',7)

def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('consumer',type=Path);p.add_argument('--report',type=Path);args=p.parse_args()
    assert np.__version__=='2.5.5' and scipy.__version__=='1.18.1' and skimage.__version__=='0.26.0'
    requests=list(cases())
    with tempfile.TemporaryDirectory() as tmp:
        path=Path(tmp)/'queries.json';path.write_text(json.dumps(requests))
        observed=json.loads(subprocess.check_output([str(args.consumer.resolve()),str(path)],text=True))
    counts=collections.Counter();errors=0;worst=relative_worst=0.;distance_controls=topology_laws=0
    for i,(q,actual) in enumerate(zip(requests,observed,strict=True)):
        expected=reference(q);counts[q['kind']]+=1
        if 'error' in expected:assert actual==expected,(i,q,actual,expected);errors+=1;continue
        assert 'error' not in actual,(i,q,actual)
        if q['kind']=='distance':
            w,h=q['roi'][2:];a=np.array(actual['values']).reshape(4,h,w);b=expected['values'].reshape(4,h,w)
            np.testing.assert_array_equal(a[1:],b[1:],err_msg=str((i,q)))
            scale=max(q['sx'],q['sy'],float(np.max(abs(b[0]),initial=0)));error=float(np.max(abs(a[0]-b[0]),initial=0))/scale;worst=max(worst,error)
            assert error<5e-16,(i,q,error,a,b)
            np.testing.assert_array_equal(a[0][b[0]==0],b[0][b[0]==0])
            relative=float(np.max(np.divide(abs(a[0]-b[0]),abs(b[0]),out=np.zeros_like(b[0]),where=b[0]!=0),initial=0));relative_worst=max(relative_worst,relative)
            assert relative<1e-15,(i,q,relative,a,b)
            if all(q['validity']) and all(q['internal']) and any(v==0 for v in q['values']) and 1e-100<min(q['sx'],q['sy'])<=max(q['sx'],q['sy'])<1e100:
                value=np.array(q['values'],dtype=bool).reshape(q['h'],q['w']);padding=1 if q['outside'] else 0
                external=ndimage.distance_transform_edt(np.pad(value,padding),sampling=[q['sy'],q['sx']])
                if padding:external=external[1:-1,1:-1]
                np.testing.assert_allclose(a[0],external,rtol=3e-15,atol=0);distance_controls+=1
        else:
            np.testing.assert_array_equal(actual['values'],expected['values'],err_msg=str((i,q)))
            if q['kind']=='thin':
                x,y,w,h=q['roi'];valid=(np.array(q['internal'],dtype=bool)&np.array(q['validity'],dtype=bool)).reshape(q['h'],q['w'])[y:y+h,x:x+w]
                before=np.array(q['values'],dtype=bool).reshape(q['h'],q['w'])[y:y+h,x:x+w]&valid
                after=np.array(actual['values']).reshape(2,h,w)[0]!=0
                assert ndimage.label(before,np.ones((3,3)))[1]==ndimage.label(after,np.ones((3,3)))[1],(i,q,'foreground components')
                assert ndimage.label(~np.pad(before,1))[1]==ndimage.label(~np.pad(after,1))[1],(i,q,'background holes')
                topology_laws+=2
    report=dict(cases=len(requests),families=counts,expected_failures=errors,distance_scaled_error=worst,distance_gate=5e-16,distance_relative_error=relative_worst,distance_relative_gate=1e-15,scipy_distance_controls=distance_controls,topology_laws=topology_laws,numpy=np.__version__,scipy=scipy.__version__,skimage=skimage.__version__)
    print(json.dumps(report,indent=2))
    if args.report:args.report.write_text(json.dumps(report,indent=2)+'\n')
if __name__=='__main__':main()
