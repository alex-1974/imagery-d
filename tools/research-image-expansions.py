#!/usr/bin/env python3
"""Reproducible candidate measurements for imagery issues 247, 249 and 250.

Research only. No automatic production admission or semantic interpretation.
"""
import argparse,hashlib,json,math,os,platform,resource,statistics,subprocess,tempfile,time,tracemalloc
from pathlib import Path
import numpy as np
import scipy
from scipy import ndimage
import skimage
from skimage import data,color,draw,restoration,registration,transform
from skimage.metrics import peak_signal_noise_ratio

def measured(call):
    rounds=[]
    for i in range(8):
        start=time.perf_counter_ns();out=call();elapsed=(time.perf_counter_ns()-start)/1e6
        if i>=3:rounds.append(elapsed)
        del out
    # Memory observation is separate from timing; tracing overhead does not
    # contaminate the release-vs-reference latency comparison.
    tracemalloc.start();out=call();_,peak=tracemalloc.get_traced_memory();tracemalloc.stop()
    return out,dict(rounds_ms=rounds,median_ms=statistics.median(rounds),python_traced_peak_bytes=peak,process_highwater_rss_bytes=resource.getrusage(resource.RUSAGE_SELF).ru_maxrss*1024,result_array_bytes=sum(x.nbytes for x in out) if isinstance(out,tuple) else out.nbytes)

def psnr(a,b):return float(peak_signal_noise_ratio(a,b,data_range=1))
def restoration_cases(consumer):
    rng=np.random.default_rng(247);yy,xx=np.indices((128,128))
    photograph=transform.resize(color.rgb2gray(data.astronaut()),(128,128),anti_aliasing=True).astype(np.float32)
    shapes=(.1+.5*((xx>24)&(xx<95)&(yy>35)&(yy<90))+.2*np.exp(-((xx-35)**2+(yy-70)**2)/150)).astype(np.float32)
    texture=(.5+.2*np.sin(xx/2.5)*np.cos(yy/3)+.2*np.sin((xx+yy)/19)).astype(np.float32)
    cases=[];requests=[]
    for name,clean in [('synthetic-shapes',shapes),('synthetic-texture',texture),('NASA-astronaut',photograph)]:
        for sigma in [.03,.08]:
            noisy=(clean+rng.normal(0,sigma,clean.shape)).astype(np.float32)
            cases.append((name,clean,noisy,sigma))
            for method in ['gaussian','median','bilateral']:requests.append(dict(w=128,h=128,method=method,values=noisy.ravel().tolist()))
    with tempfile.TemporaryDirectory() as tmp:
        q=Path(tmp)/'baseline.json';q.write_text(json.dumps(requests))
        baselines=json.loads(subprocess.check_output([str(consumer.resolve()),str(q)],text=True))
    records=[]
    for i,(name,clean,noisy,sigma) in enumerate(cases):
        base=[]
        for j,method in enumerate(['gaussian','median','bilateral']):
            r=baselines[3*i+j];output=np.array(r.pop('values')).reshape(clean.shape);base.append(dict(method='imagery-'+method,psnr_db=psnr(clean,output),**r))
        for factor in [.8,1.2]:
            out,cost=measured(lambda:restoration.denoise_nl_means(noisy,patch_size=5,patch_distance=6,h=factor*sigma,sigma=sigma,fast_mode=True,preserve_range=True,channel_axis=None))
            records.append(dict(image=name,sha256=hashlib.sha256(clean.tobytes()).hexdigest(),noise_model='independent additive Gaussian, unclipped Float32',sigma=sigma,noisy_psnr_db=psnr(clean,noisy),candidate='fast non-local means',parameters=dict(patch_size=5,patch_distance=6,h=factor*sigma,sigma=sigma),psnr_db=psnr(clean,out),baseline=base,**cost))
    blur=[];psf=np.full((7,7),1/49.)
    for name,clean in [('synthetic-shapes',shapes),('NASA-astronaut',photograph)]:
        blurred=ndimage.convolve(clean,psf,mode='reflect')
        for photons in [200,2000]:
            observation=(rng.poisson(np.maximum(0,blurred)*photons)/photons).astype(np.float32)
            for iterations,size in [(10,7),(30,7),(30,3)]:
                kernel=np.full((size,size),1/(size*size))
                out,cost=measured(lambda:restoration.richardson_lucy(observation,kernel,num_iter=iterations,clip=False))
                blur.append(dict(image=name,blur_model='7x7 uniform PSF with reflect synthesis',noise_model='Poisson photon counts',photons=photons,observed_psnr_db=psnr(clean,observation),observed_interior_psnr_db=psnr(clean[8:-8,8:-8],observation[8:-8,8:-8]),candidate='Richardson-Lucy',parameters=dict(iterations=iterations,assumed_psf_size=size,clip=False),psnr_db=psnr(clean,out),interior_psnr_db=psnr(clean[8:-8,8:-8],out[8:-8,8:-8]),outside_unit_fraction=float(np.mean((out<0)|(out>1))),**cost))
    return dict(denoising=records,deconvolution=blur)

def hough_cases():
    rng=np.random.default_rng(249);records=[]
    for fraction,noise,masked in [(1.,0.,False),(.5,.01,False),(.25,.02,True)]:
        edges=np.zeros((128,128),bool);edges[32,:]=True;edges[:,80]=True
        edges&=rng.random(edges.shape)<fraction;edges|=rng.random(edges.shape)<noise
        if masked:edges[:,50:65]=False
        angles=np.linspace(-np.pi/2,np.pi/2,360,endpoint=False)
        out,cost=measured(lambda:transform.hough_line(edges,theta=angles));space,theta,rho=out
        peaks=transform.hough_line_peaks(space,theta,rho,threshold=.35*space.max(),min_distance=5,min_angle=5,num_peaks=8)
        estimates=list(zip(peaks[1].tolist(),peaks[2].tolist()));errors=[];matched=set()
        for gt_angle,gt_rho in [(0.,80.),(-np.pi/2,-32.)]:
            candidates=[]
            for i,(t,r) in enumerate(estimates):
                dot=math.cos(t-gt_angle);candidates.append((math.degrees(math.acos(min(1.,abs(dot)))),abs(r*(1 if dot>=0 else -1)-gt_rho),i))
            best=min(candidates,key=lambda x:x[0]+x[1]) if candidates else (90.,128.,-1)
            errors.append(dict(angle_degrees=best[0],rho_pixels=best[1]));
            if best[0]<=1 and best[1]<=2:matched.add(best[2])
        records.append(dict(kind='line',size=[128,128],retained_fraction=fraction,noise_density=noise,missing_band=masked,theta_bins=360,rho_quantum_pixels=1,threshold_fraction=.35,estimates=estimates,ground_truth_errors=errors,false_peaks=len(estimates)-len(matched),accumulator_bytes=space.nbytes,confidence='vote count, not a probability; masked denominator is not renormalized',timing_scope='accumulator only; peak extraction excluded',**cost))
        edges=np.zeros((128,128),bool);rr,cc=draw.circle_perimeter(64,70,18,shape=edges.shape);edges[rr,cc]=True
        edges&=rng.random(edges.shape)<fraction;edges|=rng.random(edges.shape)<noise
        if masked:edges[:,50:65]=False
        radii=np.array([12,18,24]);space,cost=measured(lambda:transform.hough_circle(edges,radii,normalize=True));peaks=transform.hough_circle_peaks(space,radii,total_num_peaks=5,min_xdistance=10,min_ydistance=10,threshold=.25*space.max(),normalize=True)
        scores,cx,cy,rs=peaks;estimates=list(zip(cx.tolist(),cy.tolist(),rs.tolist(),scores.tolist()))
        good=[(math.hypot(x-70,y-64),abs(r-18)) for x,y,r,_ in estimates]
        matched=sum(e<=2 and r==0 for e,r in good)
        records.append(dict(kind='circle',size=[128,128],retained_fraction=fraction,noise_density=noise,missing_band=masked,radii=radii.tolist(),threshold_fraction=.25,estimates=estimates,ground_truth_errors=good,false_peaks=len(estimates)-matched,accumulator_bytes=space.nbytes,confidence='fraction of full discrete circle perimeter, not mask-adjusted probability',peak_ranking='perimeter-normalized accumulator divided by radius (hough_circle_peaks normalize=True)',timing_scope='accumulator only; peak extraction excluded',**cost))
    for name,edges in [('empty',np.zeros((128,128),bool)),('noise-only',rng.random((128,128))<.01)]:
        space,theta,rho=transform.hough_line(edges,theta=np.linspace(-np.pi/2,np.pi/2,360,endpoint=False))
        peaks=transform.hough_line_peaks(space,theta,rho,threshold=.35*space.max(),min_distance=5,min_angle=5,num_peaks=8)
        records.append(dict(kind='line-negative-control',scene=name,peaks=len(peaks[0]),false_peaks=len(peaks[0]),maximum_votes=int(space.max()),ground_truth_shapes=0))
        radii=np.array([12,18,24]);space=transform.hough_circle(edges,radii,normalize=True)
        peaks=transform.hough_circle_peaks(space,radii,total_num_peaks=5,min_xdistance=10,min_ydistance=10,threshold=.25*space.max(),normalize=True)
        records.append(dict(kind='circle-negative-control',scene=name,peaks=len(peaks[0]),false_peaks=len(peaks[0]),maximum_votes=float(space.max()),ground_truth_shapes=0))
    return records

def flow_cases():
    rng=np.random.default_rng(250);base_reference=ndimage.gaussian_filter(rng.random((128,128)),1).astype(np.float32);yy,xx=np.indices(base_reference.shape)
    records=[]
    for name,dy,dx,deform,occlusion in [('zero',0.,0.,False,False),('translation',2.,-3.,False,False),('deformation',.5,-1.,True,False),('occlusion',2.,-3.,False,True),('flat-ambiguous',2.,-3.,False,False)]:
        reference=np.ones_like(base_reference) if name=='flat-ambiguous' else base_reference
        fy=np.full(reference.shape,dy);fx=np.full(reference.shape,dx)
        if deform:fy+=.5*np.sin(xx/16);fx+=.5*np.sin(yy/16)
        moving=ndimage.map_coordinates(reference,[yy-fy,xx-fx],order=1,mode='constant',cval=0).astype(np.float32)
        if name=='flat-ambiguous':moving=np.ones_like(reference)
        ty=yy.astype(float)+dy;tx=xx.astype(float)+dx
        if deform:
            for _ in range(30):ty=yy+dy+.5*np.sin(tx/16);tx=xx+dx+.5*np.sin(ty/16)
        gt=np.array([ty-yy,tx-xx]);truth=np.ones(reference.shape,bool);truth[:12]=False;truth[-12:]=False;truth[:,:12]=False;truth[:,-12:]=False
        occluded=np.zeros(reference.shape,bool)
        if occlusion:moving[40:80,40:80]=rng.random((40,40));occluded=(ty>=40)&(ty<80)&(tx>=40)&(tx<80);truth&=~occluded
        for algorithm in ['ilk','tvl1']:
            call=(lambda:registration.optical_flow_ilk(reference,moving,radius=7,num_warp=10,dtype=np.float32)) if algorithm=='ilk' else (lambda:registration.optical_flow_tvl1(reference,moving,attachment=15,tightness=.3,num_warp=5,num_iter=10,dtype=np.float32))
            flow,cost=measured(call);back=registration.optical_flow_ilk(moving,reference,radius=7,num_warp=10,dtype=np.float32) if algorithm=='ilk' else registration.optical_flow_tvl1(moving,reference,attachment=15,tightness=.3,num_warp=5,num_iter=10,dtype=np.float32)
            mapped=[yy+flow[0],xx+flow[1]];returned=np.array([ndimage.map_coordinates(b,mapped,order=1,mode='constant',cval=np.nan) for b in back]);fb=np.linalg.norm(flow+returned,axis=0);epe=np.linalg.norm(flow-gt,axis=0)
            records.append(dict(scene=name,algorithm=algorithm,direction='reference integer center -> moving center = p + (dy,dx)',units='pixels on supplied pair, no time normalization',mean_endpoint_error_pixels=float(epe[truth].mean()),p95_endpoint_error_pixels=float(np.quantile(epe[truth],.95)),fb_consistency_mean_pixels=float(np.nanmean(fb[truth])),occluded_false_confident_fraction=float(np.mean(fb[occluded]<1)) if occluded.any() else None,confidence_rule='forward/backward discrepancy < 1 pixel, heuristic only',timing_scope='forward solver only; reverse solver and confidence evaluation excluded',**cost))
    invalid=base_reference.copy();invalid[40:80,40:80]=np.nan
    try:
        import warnings
        with np.errstate(all='ignore'),warnings.catch_warnings():
            warnings.simplefilter('ignore');probe=registration.optical_flow_ilk(invalid,base_reference,radius=7,num_warp=10,dtype=np.float32)
        records.append(dict(scene='unavailable observations represented as NaN',algorithm='ilk',nonfinite_output_fraction=float(np.mean(~np.isfinite(probe))),scope='probe only; this backend has no availability-mask contract'))
    except Exception as error:records.append(dict(scene='unavailable observations represented as NaN',algorithm='ilk',exception=type(error).__name__,scope='backend rejects this representation; no public validity API'))
    first,second=data.vortex();a=transform.resize(first,(128,128),anti_aliasing=True).astype(np.float32);b=transform.resize(second,(128,128),anti_aliasing=True).astype(np.float32)
    flow,cost=measured(lambda:registration.optical_flow_ilk(a,b,radius=7,num_warp=10,dtype=np.float32));warped=ndimage.map_coordinates(b,[yy+flow[0],xx+flow[1]],order=1,mode='constant',cval=np.nan)
    common=np.isfinite(warped)
    records.append(dict(scene='public PIV challenge B1 vortex pair, skimage.data.vortex',algorithm='ilk',sha256=[hashlib.sha256(first.tobytes()).hexdigest(),hashlib.sha256(second.tobytes()).hexdigest()],downsampled_shape=[128,128],unwarped_mean_absolute_residual=float(np.mean(abs(a-b))),common_support_pixels=int(common.sum()),common_support_fraction=float(common.mean()),common_unwarped_mean_absolute_residual=float(np.mean(abs(a[common]-b[common]))),warped_mean_absolute_residual=float(np.nanmean(abs(a-warped))),common_warped_mean_absolute_residual=float(np.mean(abs(a[common]-warped[common]))),ground_truth='not supplied by this loader; residual is not endpoint-error ground truth',timing_scope='forward solver only; warping and residual evaluation excluded',**cost))
    return records

def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--track',choices=['restoration','hough','flow'],required=True);p.add_argument('--consumer',type=Path);p.add_argument('--output',type=Path,required=True);args=p.parse_args()
    assert np.__version__=='2.5.5' and scipy.__version__=='1.18.1' and skimage.__version__=='0.26.0'
    result=restoration_cases(args.consumer) if args.track=='restoration' else hough_cases() if args.track=='hough' else flow_cases()
    report=dict(date='2026-12-07',baseline='be828ae9ef6198357f8575f3c1a2d002e1e301ef',numpy=np.__version__,scipy=scipy.__version__,skimage=skimage.__version__,python=platform.python_version(),platform=platform.platform(),cpu=next(v.split(':',1)[1].strip() for v in Path('/proc/cpuinfo').read_text().splitlines() if v.startswith('model name')),affinity=sorted(os.sched_getaffinity(0)),frequency_control='host defaults, background/thermal movement not controlled',warmups=3,measured_rounds=5,memory_scope='Python traced peak may omit C/native allocations. Process highwater RSS includes interpreter, inputs, imports and earlier cases; it is a conservative process observation, not per-call scratch or an enforceable native budget.',results=result)
    report['memory_observation']='Tracing is a separate extra call after the timed rounds; it does not contaminate latency.'
    if args.consumer:
        report['D_baseline']=dict(compiler='LDC 1.43.0 ordinary DUB release, no bounds override',consumer_source_sha256=hashlib.sha256(Path('tests/expansion-research/source/app.d').read_bytes()).hexdigest(),consumer_binary_sha256=hashlib.sha256(args.consumer.read_bytes()).hexdigest(),primitive_source_sha256=hashlib.sha256(Path('source/imagery/analysis/primitives.d').read_bytes()).hexdigest(),parameters='Gaussian sigma 1; median fixed 3x3; bilateral spatial sigma 1, range sigma .1; same Float32 inputs, JSON transfer and fixture preparation outside timing')
    args.output.parent.mkdir(parents=True,exist_ok=True);args.output.write_text(json.dumps(report,indent=2,allow_nan=False)+'\n');print('RESEARCH_MEASUREMENTS=PASS',args.track,args.output)
if __name__=='__main__':main()
