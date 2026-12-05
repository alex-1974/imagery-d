#!/usr/bin/env python3
"""Independent 2-D pixel-cell/kernel oracle and Pillow float-mode comparison.

Uses Fraction for nearest/area/unwidened linear coefficients, a direct Cartesian
sum (no production row cache), independently stated sRGB equations, and pinned
Pillow 12.3.0 F-mode as a second implementation for widened reconstruction.
"""
import argparse
from fractions import Fraction as F
import json
import math
from pathlib import Path
import subprocess
import tempfile
import numpy as np
import PIL
from PIL import Image


def axis(n, m, j, kind, aa):
    if kind == 0:
        return [(min(n-1, ((2*j+1)*n)//(2*m)), F(1))]
    if kind == 2:
        return [(i, F(min((j+1)*n, (i+1)*m)-max(j*n, i*m), n))
                for i in range(j*n//m, ((j+1)*n-1)//m+1)]
    center = F((2*j+1)*n-m, 2*m)
    if kind == 1 and (not aa or n <= m):
        low = math.floor(center)
        terms = {}
        for i, w in [(low, 1-(center-low)), (low+1, center-low)]:
            i = min(n-1, max(0, i))
            terms[i] = terms.get(i, F(0))+w
        return list(terms.items())
    scale = max(1, n/m) if aa else 1
    support = (1 if kind == 1 else 2 if kind == 3 else 3)*scale
    terms = []
    for i in range(max(0, math.ceil(float(center)-support)), min(n-1, math.floor(float(center)+support))+1):
        x = abs((i-float(center))/scale)
        if kind == 1:
            w = max(0, 1-x)
        elif kind == 3:
            w = (1.5*x**3-2.5*x*x+1 if x < 1 else -.5*x**3+2.5*x*x-4*x+2 if x < 2 else 0)
        else:
            w = 1 if x == 0 else 0 if x >= 3 or x == math.floor(x) else math.sin(math.pi*x)*math.sin(math.pi*x/3)/(math.pi*x)**2*3
        terms.append((i, w))
    total = sum(w for _, w in terms)
    return [(i, w/total) for i, w in terms]


def oracle(q, quantize=True):
    v = np.array(q['values'], dtype={'u8': 'uint8', 'u16': 'uint16', 'f32': 'float32', 'f64': 'float64'}[q['type']]).astype(float).reshape(q['c'], q['h'], q['w'])
    x0, y0, w, h = q['roi']
    v = v[:, y0:y0+h, x0:x0+w].transpose(1, 2, 0).copy()
    mask = np.array(q.get('mask', [1]*(q['w']*q['h']))).reshape(q['h'], q['w'])[y0:y0+h, x0:x0+w]
    color = q['pixels'] != 0
    maximum = 255 if q['type'] == 'u8' else 65535 if q['type'] == 'u16' else 1
    if q['validity'] and q['filter'] in (3, 4):
        return {'error': 'invalidParameter'}
    if color:
        v /= maximum
        if q['c'] == 3:
            v = np.concatenate([v, np.ones((h, w, 1))], axis=2)
        if q['pixels'] in (1, 2):
            rgb = v[:, :, :3]
            v[:, :, :3] = np.where(rgb <= .04045, rgb/12.92, ((rgb+.055)/1.055)**2.4)
        if q['pixels'] != 5:
            v[:, :, :3] *= v[:, :, 3:4]
    out = []
    for y in range(q['th']):
        row = []
        for x in range(q['tw']):
            support = [(sy, sx, float(wx*wy)) for sy, wy in axis(h,q['th'],y,q['filter'],q['aa']) for sx, wx in axis(w,q['tw'],x,q['filter'],q['aa']) if wx*wy != 0]
            if not q['validity'] and any(not mask[sy,sx] for sy,sx,_ in support):
                return {'error': 'invalidSample'}
            support = [(sy,sx,wgt) for sy,sx,wgt in support if mask[sy,sx]]
            den = math.fsum(t[2] for t in support)
            if den <= 0:
                return {'error': 'invalidSample'}
            result = np.array([math.fsum(v[sy,sx,c]*wgt for sy,sx,wgt in support)/den for c in range(v.shape[2])])
            if color:
                result[3] = np.clip(result[3], 0, 1)
                result[:3] = np.clip(result[:3], 0, result[3])
                quant_alpha = math.floor(result[3]*maximum+.5) if maximum > 1 else np.float32(result[3]) if q['type']=='f32' else result[3]
                if quant_alpha == 0:
                    result[:3] = 0
                if q['pixels'] != 5:
                    result[:3] = result[:3]/result[3] if result[3] else 0
                if q['pixels'] in (1, 2):
                    rgb = result[:3]
                    result[:3] = np.where(rgb <= .0031308, rgb*12.92, 1.055*np.maximum(rgb,0)**(1/2.4)-.055)
                result = result[:q['c']]*maximum
            elif 'clip' in q:
                result = np.clip(result,*q['clip'])
            if maximum > 1 and quantize:
                result = np.floor(np.clip(result,0,maximum)+.5)
            elif q['type'] == 'f32' and quantize:
                result = result.astype(np.float32).astype(float)
            row.append(result)
        out.append(row)
    return {'values': np.array(out).transpose(2,0,1).ravel().tolist()}


def cases():
    for alpha in (255,128):
        v=np.zeros((4,1,3),dtype=int);v[3]=255;v[:3,0,1]=255;v[3,0,1]=alpha
        yield dict(type='u8',w=3,h=1,c=4,tw=2,th=1,roi=[0,0,3,1],values=v.ravel().tolist(),filter=2,aa=True,pixels=2,validity=0,layout=0)
    for filt in (0,1,2,3,4):
        v=np.indices((64,64)).sum(axis=0)%2
        yield dict(type='f64',w=64,h=64,c=1,tw=9,th=7,roi=[0,0,64,64],values=v.ravel().tolist(),filter=filt,aa=True,pixels=0,validity=0,layout=0)
    rng = np.random.default_rng(239)
    for typ in ('u8','u16','f32','f64'):
        for w,h,tw,th in [(3,1,2,1),(7,5,3,2),(5,3,9,7),(9,7,4,11),(8,6,8,6)]:
            for pattern in ('random','checker','impulse','constant'):
                c = 1 if pattern != 'random' else 3
                v = rng.random((c,h,w))
                if pattern == 'checker': v[0] = np.indices((h,w)).sum(axis=0)%2
                if pattern == 'impulse': v[:]=0;v[:,h//2,w//2]=1
                if pattern == 'constant': v[:]=.37
                if typ in ('u8','u16'): v=np.floor(v*(255 if typ=='u8' else 65535)+.5)
                for filt in range(5):
                    for aa in (True,False):
                        yield dict(type=typ,w=w,h=h,c=c,tw=tw,th=th,roi=[0,0,w,h],values=v.ravel().tolist(),filter=filt,aa=aa,pixels=0,validity=0,layout=filt%4)
        for mode in range(1,6):
            c=3 if mode in (1,3) else 4
            v=rng.random((c,5,7))
            if c==4:
                v[3,2,3]=0
                if mode==5: v[:3]*=v[3:4]
            if typ in ('u8','u16'): v=np.floor(v*(255 if typ=='u8' else 65535)+.5)
            for filt in range(5):
                yield dict(type=typ,w=7,h=5,c=c,tw=3,th=4,roi=[1,1,5,3],values=v.ravel().tolist(),filter=filt,aa=True,pixels=mode,validity=0,layout=filt%4)
        for filt in range(5):
            for exclusion in (0,1):
                v=np.arange(35)%11
                for mask in ([1]*35,[int(i%3!=0) for i in range(35)],[0]*35):
                    yield dict(type=typ,w=7,h=5,c=1,tw=3,th=2,roi=[1,1,5,3],values=v.tolist(),filter=filt,aa=True,pixels=0,validity=exclusion,mask=mask,layout=2,clip=[2,8])


def main():
    parser=argparse.ArgumentParser();parser.add_argument('executable',type=Path);parser.add_argument('--report',type=Path)
    args=parser.parse_args();requests=list(cases())
    with tempfile.TemporaryDirectory() as tmp:
        path=Path(tmp)/'cases.json';path.write_text(json.dumps(requests))
        actual=json.loads(subprocess.check_output([str(args.executable.resolve()),str(path)],text=True))
    rgba=[np.array(g['values']).reshape(4,2).T.astype(int).tolist() for g in actual[:2]]
    assert rgba==[[[156,156,156,255]]*2,[[124,124,124,213]]*2],rgba
    area=np.array(actual[4]['values']);checker={str(requests[i]['filter']):float(np.sqrt(np.mean((np.array(actual[i]['values'])-area)**2))) for i in range(2,7)}
    assert checker['2']==0 and checker['4']<checker['0']/10,checker
    worst=0.; integer_boundary=0; checked=0; errors=0
    for i,(q,got) in enumerate(zip(requests,actual,strict=True)):
        expected=oracle(q)
        if 'error' in expected:
            assert got==expected,(i,q,expected,got);errors+=1;continue
        assert 'values' in got,(i,q,got)
        delta=np.abs(np.array(expected['values'])-got['values']);err=float(delta.max(initial=0))
        # Single final quantization may differ by one at floating half boundaries.
        tol=1 if q['type'] in ('u8','u16') else 2e-6 if q['type']=='f32' else 3e-12
        assert err<=tol,(i,q,err,expected,got)
        if err>0 and q['type'] in ('u8','u16'):
            raw=np.clip(np.array(oracle(q,quantize=False)['values']),0,255 if q['type']=='u8' else 65535)
            distance=np.abs((raw-np.floor(raw))-.5)
            assert np.all(distance[delta>0]<1e-8),(i,q,raw,delta)
            integer_boundary+=1
        if q['type']=='f64':worst=max(worst,err)
        checked+=len(delta)
    assert PIL.__version__=='12.3.0',PIL.__version__
    pillow_max=0.
    # Compare only antialiased scalar F mode: Pillow has a float32 intermediate;
    # its integer modes quantize between passes and have a different contract.
    for q,got in zip(requests,actual):
        if q['type']!='f32' or q['pixels'] or q['c']!=1 or q['filter'] not in (1,3,4) or not q['aa'] or 'mask' in q:continue
        v=np.array(q['values'],dtype=np.float32).reshape(q['h'],q['w'])
        im=Image.fromarray(v).resize((q['tw'],q['th']),resample={1:Image.Resampling.BILINEAR,3:Image.Resampling.BICUBIC,4:Image.Resampling.LANCZOS}[q['filter']])
        err=float(np.abs(np.asarray(im,dtype=float).ravel()-got['values']).max(initial=0))
        assert err<2e-6,(q,err)
        pillow_max=max(pillow_max,err)
    report=dict(rgba_3_to_2=rgba,checkerboard_rmse_vs_area=checker,cases=len(requests),samples=checked,expected_failures=errors,max_double_error=worst,integer_cases_with_one_quantum_boundary_difference=integer_boundary,pillow_version=PIL.__version__,pillow_f_max_error=pillow_max)
    print(json.dumps(report,indent=2))
    if args.report:args.report.write_text(json.dumps(report,indent=2)+'\n')
if __name__=='__main__':main()
