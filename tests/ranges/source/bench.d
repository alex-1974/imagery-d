module bench;

import imagery : gaussianBlur, ImageOpResult;
import imagery.ranges;
import imagery.analysis.feature_regions : Source, Sample;
import imagery.analysis.feature_overviews : resampleFeatureSource, FeatureResampling;
import raster : RasterView, RasterLease, RasterPlaneWindow, Region2D, withPlane;
import core.memory : GC;
import core.time : MonoTime;
import std.algorithm : map, filter, fold, sort, max;
import std.exception : enforce;
import std.json : JSONValue;
import std.math : abs, exp;
import std.range : iota, zip;

// Test-only lazy spatial cursor. It recomputes a separable Gaussian at each
// requested sample, rather than caching a horizontal plane. No production API.
private struct LazyBlur
{
    const(float)[] input;
    size_t width, height, first, last;
    float[7] weights;
    @property bool empty() const @safe { return first == last; }
    @property size_t length() const @safe { return last-first; }
    @property LazyBlur save() @safe { return this; }
    void popFront() @safe { ++first; }
    void popBack() @safe { --last; }
    @property float front() @safe { return this[0]; }
    @property float back() @safe { return this[length-1]; }
    float opIndex(size_t index) @safe
    {
        const x=(first+index)%width,y=(first+index)/width;
        float result=0;
        foreach (ky; 0 .. 7)
        {
            long yy=cast(long)y+cast(long)ky-3;
            if(yy<0)yy=0; else if(yy>=height)yy=cast(long)height-1;
            float row=0;
            foreach(kx; 0 .. 7)
            {
                long xx=cast(long)x+cast(long)kx-3;
                if(xx<0)xx=0; else if(xx>=width)xx=cast(long)width-1;
                row+=input[cast(size_t)yy*width+cast(size_t)xx]*weights[kx];
            }
            result+=row*weights[ky];
        }
        return result;
    }
}

private float tone(float input) @safe pure nothrow @nogc
{
    double result=(cast(double)input-.5)*1.1+.6;
    if(result<0)result=0; else if(result>1)result=1;
    return cast(float)result;
}

// Bounded scalar 2x cell-area reduction for the composition experiment only.
// The general public raster resize extension remains #239.
private void reduce2(R)(R input,size_t width,size_t height,scope float[] output) @safe
{
    foreach(y;0..height/2) foreach(x;0..width/2)
    {
        const p=2*y*width+2*x;
        output[y*(width/2)+x]=(input[p]+input[p+1]+input[p+width]+input[p+width+1])*.25f;
    }
}

private ImageOpResult checkedStage(scope const(float)[] input,size_t w,size_t h,
    ref float[] blurred,scope float[] toned) @safe
{
    auto result=input.gaussianBlur(w,h,1,blurred);
    if(result.hasError)return result;
    foreach(i,v;blurred)toned[i]=tone(v);
    return result;
}

JSONValue compositionEvidence() @safe
{
    JSONValue[] records;
    foreach(shape; [[256,192],[512,384]])
    {
        const w=cast(size_t)shape[0],h=cast(size_t)shape[1],n=w*h;
        auto input=new float[n],blurred=new float[n],toned=new float[n];
        foreach(i,ref v;input)v=cast(float)((i*37+i/17)%251)/250;
        float[][4] output;
        foreach(ref values;output)values=new float[n/4];
        float[7] weights;float sum=0;
        foreach(i,ref v;weights){const d=cast(float)(cast(int)i-3);v=exp(-d*d/2);sum+=v;}
        foreach(ref v;weights)v/=sum;
        auto run=(size_t mode) @safe {
            if(mode==3)
            {
                auto cursor=LazyBlur(input,w,h,0,n,weights);
                reduce2(cursor.map!tone,w,h,output[mode]);
            }
            else if(mode==1)
            {
                enforce(checkedStage(input,w,h,blurred,toned).hasValue);
                reduce2(toned,w,h,output[mode]);
            }
            else
            {
                enforce(input.gaussianBlur(w,h,1,blurred).hasValue);
                if(mode==0)
                {
                    foreach(i,v;blurred)toned[i]=tone(v);
                    reduce2(toned,w,h,output[mode]);
                }
                else reduce2(blurred.map!tone,w,h,output[mode]);
            }
        };
        foreach(mode;0..4)run(mode);
        double[4] maxErrors=0;
        foreach(mode;0..4)foreach(i,v;output[mode])
            maxErrors[mode]=max(maxErrors[mode],abs(cast(double)v-output[0][i]));
        foreach(error;maxErrors)enforce(error<=1e-6,"composition pixel mismatch");

        // Check the experiment's fixed 2x reducer against the actual public
        // scalar source resampling contract, outside the measurement clock.
        Source source;source.identity="composition-control";source.revision="1";
        source.grid="pixel";source.band="scalar";source.unit="1";source.width=w;source.height=h;
        source.read=(Region2D r,scope Sample[] values) @safe {
            foreach(i,ref v;values)v=Sample(toned[(r.y+i/r.width)*w+r.x+i%r.width],[0,0,0],true);
        };
        auto selected=source.resampleFeatureSource(w/2,h/2,1,FeatureResampling.areaScalar);
        auto sampled=new Sample[n/4]; selected.read(Region2D(0,0,w/2,h/2),sampled);
        foreach(i,v;sampled)enforce(v.valid&&abs(v.scalar-output[0][i])<=1e-6);

        double[21][4] times;
        ulong[4] allocations=0;
        foreach(warm;0..5)foreach(mode;0..4)run(mode);
        foreach(round;0..21)foreach(shift;0..4)
        {
            const mode=(round+shift)%4;
            const allocated=GC.stats().allocatedInCurrentThread;
            const start=MonoTime.currTime;run(mode);
            times[mode][round]=(MonoTime.currTime-start).total!"nsecs"/1e6;
            allocations[mode]=GC.stats().allocatedInCurrentThread-allocated;
        }
        foreach(mode;0..4)
        {
            const raw=times[mode];
            sort(times[mode][]);
            JSONValue r;
            r["raw_ms"]=JSONValue(raw[]);
            r["width"]=JSONValue(w);r["height"]=JSONValue(h);r["mode"]=JSONValue(mode);
            r["median_ms"]=JSONValue(times[mode][10]);r["min_ms"]=JSONValue(times[mode][0]);
            r["max_ms"]=JSONValue(times[mode][$-1]);r["gc_bytes_per_call"]=JSONValue(allocations[mode]);
            // Active algorithm payload, excluding common input, retained
            // harness comparison buffers and allocator/GC metadata, not RSS.
            r["logical_peak_payload_bytes"]=JSONValue((mode<2?3*n:mode==2?2*n:0)*float.sizeof+
                n/4*float.sizeof+7*float.sizeof);
            r["max_abs_error"]=JSONValue(maxErrors[mode]);records~=r;
        }
    }
    JSONValue root;root["composition"]=JSONValue(records);
    root["composition_modes"]=JSONValue(["eager","checked-eager-helper","pointwise-lazy","uncached-spatial-lazy"]);
    root["rounds"]=JSONValue(21);root["warmups"]=JSONValue(5);
    return root;
}

private double traversalSum(size_t mode,scope RasterView!float view,
    ref ImageSamples!(float,ImageRangeLifetime.retained) kept,size_t width,size_t height)
@safe nothrow @nogc
{
    double sum=0;
    if(mode==0)
    {
        const ok=withPlane(view,0,(scope ref const RasterPlaneWindow!float plane) @safe nothrow @nogc {
            foreach(y;0..height){auto row=plane.row(y);foreach(x;0..width)sum+=row.load(x);}
        });
        if(!ok)return double.nan;
    }
    else if(mode==2)sum=kept.save.map!(v=>cast(double)v).fold!"a+b"(0.0);
    else
    {
        const status=view.withImageSamples(0,Region2D(0,0,width,height),
            (scope ImageSamples!float values) @safe nothrow @nogc {
                if(mode==1)sum=values.map!(v=>cast(double)v).fold!"a+b"(0.0);
                else
                {
                    auto validity=iota(0,width*height).map!(i=>i%7!=0);
                    sum=zip(values,validity).filter!(p=>p[1]).map!(p=>cast(double)p[0]).fold!"a+b"(0.0);
                }
            });
        if(status.hasError)return double.nan;
    }
    return sum;
}

JSONValue traversalEvidence(RasterLease!float owner,size_t width,size_t height) @safe
{
    scope auto view=owner.view();const roi=Region2D(0,0,width,height);
    ImageSamples!(float,ImageRangeLifetime.retained) kept;
    enforce(owner.tryRetainImageSamples(0,roi,kept).hasValue);
    double reference=0,masked=0;
    enforce(withPlane(view,0,(scope ref const RasterPlaneWindow!float plane) @safe nothrow @nogc {
        foreach(y;0..height){auto row=plane.row(y);foreach(x;0..width){const v=row.load(x);reference+=v;
            if((y*width+x)%7!=0)masked+=v;}}
    }));
    auto run=(size_t mode) @safe {
        const sum=traversalSum(mode,view,kept,width,height);
        enforce(sum==(mode==3?masked:reference),"range reduction mismatch");
    };
    double[21][4] times;ulong[4] allocations=0;
    foreach(warm;0..5)foreach(mode;0..4)run(mode);
    foreach(round;0..21)foreach(shift;0..4)
    {
        const mode=(round+shift)%4,allocated=GC.stats().allocatedInCurrentThread;
        const start=MonoTime.currTime;run(mode);
        times[mode][round]=(MonoTime.currTime-start).total!"nsecs"/1e6;
        allocations[mode]=GC.stats().allocatedInCurrentThread-allocated;
        enforce(allocations[mode]==0,"range traversal allocated GC bytes");
    }
    JSONValue[] records;
    foreach(mode;0..4)
    {
        const raw=times[mode];
        sort(times[mode][]);JSONValue r;r["raw_ms"]=JSONValue(raw[]);r["mode"]=JSONValue(mode);
        r["median_ms"]=JSONValue(times[mode][10]);r["min_ms"]=JSONValue(times[mode][0]);
        r["max_ms"]=JSONValue(times[mode][$-1]);r["gc_bytes_per_call"]=JSONValue(allocations[mode]);records~=r;
    }
    JSONValue root;root["traversal"]=JSONValue(records);
    root["traversal_modes"]=JSONValue(["prepared-plane","borrowed-range","retained-range","borrowed-mask-zip"]);
    root["width"]=JSONValue(width);root["height"]=JSONValue(height);
    return root;
}
