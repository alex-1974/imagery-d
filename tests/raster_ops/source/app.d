module app;
import imagery.raster_ops;
import imagery.presentation.levels : tryLevelsOwned, Levels;
import imagery.analysis.raster_adapters : tryReadPlane;
import raster : RasterView, RasterLease, Region2D, OwnedByteResource, PlaneByteLayout,
    tryAdoptMallocResource, tryImportOwnedRaster;
import std.exception : enforce;
import std.math : abs, exp, sqrt, isNaN, signbit;
import std.meta : AliasSeq;
import std.stdio : writeln;
import core.stdc.stdlib : malloc;

private T sample(T)(size_t c, size_t x, size_t y) @safe
{
    const value = (c * 37 + x * 17 + y * 29) % 256;
    static if (is(T == ubyte)) return cast(T)value;
    else static if (is(T == ushort)) return cast(T)(value * 257);
    else return cast(T)(value / 255.0);
}

// Test-only raw fixture import. Production APIs never receive the pointer.
private RasterLease!T fixture(T)(size_t w, size_t h, size_t channels,
    bool interleaved = true, bool reverseX = false, bool reverseY = false) @trusted
{
    const step = interleaved ? channels : 1;
    const row = w * step + 3;
    const plane = interleaved ? 0 : row * h + 5;
    const count = interleaved ? row * h : plane * channels;
    auto memory = cast(T*)malloc(count * T.sizeof); enforce(memory !is null);
    memory[0 .. count] = cast(T)0;
    auto layouts = new PlaneByteLayout[channels];
    foreach(c;0..channels)
    {
        const origin = (interleaved ? c : c * plane) + (reverseX ? (w-1)*step : 0) + (reverseY ? (h-1)*row : 0);
        const dx = reverseX ? -cast(ptrdiff_t)step : cast(ptrdiff_t)step;
        const dy = reverseY ? -cast(ptrdiff_t)row : cast(ptrdiff_t)row;
        layouts[c] = PlaneByteLayout(origin*T.sizeof, dy*cast(ptrdiff_t)T.sizeof, dx*cast(ptrdiff_t)T.sizeof);
        foreach(y;0..h) foreach(x;0..w)
            memory[cast(ptrdiff_t)origin + cast(ptrdiff_t)x*dx + cast(ptrdiff_t)y*dy] = sample!T(c,x,y);
    }
    OwnedByteResource backing; enforce(tryAdoptMallocResource(memory,count*T.sizeof,backing));
    RasterLease!T owner;
    enforce(tryImportOwnedRaster!T(backing,layouts,Region2D(0,0,w,h),owner).ok);
    return owner;
}

private void fillMask(ref RasterLease!ubyte owner, ubyte value) @safe
{
    bool writable; scope auto view = owner.tryWritableView(writable); enforce(writable);
    foreach(y;0..view.height) foreach(x;0..view.width) enforce(view.trySetSample(0,x,y,value));
}
private double get(T)(scope RasterView!T view,size_t c,size_t x,size_t y) @safe
{ T value;enforce(view.trySample(c,x,y,value));return value; }
private void set(T)(ref RasterLease!T owner,size_t c,size_t x,size_t y,T value) @safe
{ bool writable;scope auto view=owner.tryWritableView(writable);enforce(writable&&view.trySetSample(c,x,y,value)); }
private double normalized(T)(T value) @safe
{
    static if(is(T==ubyte)||is(T==ushort))return cast(float)value/T.max;
    else return value;
}

// Independent direct 2D reference, not the production separable primitive.
private double gaussianReference(T)(size_t c,size_t x,size_t y) @safe
{
    enum sigma=.75, radius=2, w=7,h=5;
    double sum=0,weights=0;
    foreach(dy;-radius..radius+1)foreach(dx;-radius..radius+1)
    {
        const xx=cast(size_t)(cast(long)x+dx<0?0:cast(long)x+dx>=w?w-1:cast(long)x+dx);
        const yy=cast(size_t)(cast(long)y+dy<0?0:cast(long)y+dy>=h?h-1:cast(long)y+dy);
        const weight=exp(-(dx*dx+dy*dy)/(2*sigma*sigma));
        sum+=normalized(sample!T(c,xx,yy))*weight;weights+=weight;
    }
    return sum/weights;
}

private size_t layouts(T)() @safe
{
    size_t checked;
    foreach(channels;[1UL,3UL,4UL])foreach(interleaved;[false,true])
    foreach(rx;[false,true])foreach(ry;[false,true])
    {
        auto input=fixture!T(7,5,channels,interleaved,rx,ry);
        const roi=Region2D(1,1,5,3);
        auto resized=input.view().tryResizeNearestOwned(roi,4,2,ImageOperationLimits(1_000_000,0));
        enforce(resized.hasValue);
        auto nearest=resized.value();
        foreach(y;0..2)foreach(x;0..4)foreach(c;0..channels)
        {
            // Small exact rational center reference, independent of production Cent arithmetic.
            const sx=roi.x+((2*x+1)*roi.width)/(2*4),sy=roi.y+((2*y+1)*roi.height)/(2*2);
            enforce(get(nearest.view(),c,x,y)==sample!T(c,sx,sy));++checked;
        }
        T[] packed=new T[15];enforce(input.view().tryReadPlane(0,roi,packed).hasValue);
        foreach(i,v;packed)enforce(v==sample!T(0,roi.x+i%5,roi.y+i/5));
        static if(!is(T==double))
        {
            auto affected=new bool[channels];affected[]=true;if(channels==4)affected[3]=false;
            const limits=ImageOperationLimits(1_000_000,1_000_000);
            auto blurredResult=input.view().tryGaussianBlurOwned(roi,affected,.75f,ImageSampleDomain.normalized,limits);
            enforce(blurredResult.hasValue);auto blurred=blurredResult.value();
            foreach(y;0..3)foreach(x;0..5)foreach(c;0..channels)
            {
                const want=affected[c]?gaussianReference!T(c,roi.x+x,roi.y+y):normalized(sample!T(c,roi.x+x,roi.y+y));
                enforce(abs(get(blurred.view(),c,x,y)-want)<2e-6);++checked;
            }
            // A smaller ROI must equal the corresponding whole-source pixels exactly.
            auto wholeResult=input.view().tryGaussianBlurOwned(Region2D(0,0,7,5),affected,.75f,ImageSampleDomain.normalized,limits);
            enforce(wholeResult.hasValue);auto whole=wholeResult.value();
            auto cropResult=input.view().tryGaussianBlurOwned(Region2D(3,2,2,1),affected,.75f,ImageSampleDomain.normalized,limits);
            enforce(cropResult.hasValue);auto crop=cropResult.value();
            foreach(c;0..channels)foreach(x;0..2)enforce(get(crop.view(),c,x,0)==get(whole.view(),c,x+3,2));
            auto toneResult=blurred.view().tryLevelsOwned(Region2D(0,0,5,3),affected,Levels(0,1,2,0,1),1_000_000);
            enforce(toneResult.hasValue);auto tone=toneResult.value();
            auto finalResult=tone.view().tryResizeNearestOwned(Region2D(0,0,5,3),3,2,limits);
            enforce(finalResult.hasValue);auto finalImage=finalResult.value();
            input=RasterLease!T.init;blurred=RasterLease!float.init;tone=RasterLease!float.init;
            foreach(y;0..2)foreach(x;0..3)foreach(c;0..channels)
            {
                const sx=roi.x+((2*x+1)*5)/(2*3),sy=roi.y+((2*y+1)*3)/(2*2);
                const value=affected[c]?sqrt(gaussianReference!T(c,sx,sy)):normalized(sample!T(c,sx,sy));
                enforce(abs(get(finalImage.view(),c,x,y)-value)<3e-6);++checked;
            }
        }
    }
    return checked;
}

private void failuresAndMasks() @safe
{
    auto input=fixture!float(7,5,4);
    auto mask=fixture!ubyte(7,5,1,false,true,true);fillMask(mask,255);
    auto validity=fixture!ubyte(7,5,1);fillMask(validity,1);
    const roi=Region2D(1,1,5,3);
    bool[4] affected=[true,true,true,false];
    const limits=ImageOperationLimits(1_000_000,1_000_000);
    auto badShape=fixture!ubyte(1,1,1);
    enforce(input.view().tryGaussianBlurOwned(roi,affected[],.75f,ImageSampleDomain.raw,limits,badShape.view()).error()==RasterImageError.invalidMask);
    enforce(input.view().tryGaussianBlurOwned(roi,affected[0..1],.75f,ImageSampleDomain.raw,limits).error()==RasterImageError.invalidChannels);
    foreach(sigma;[float.nan,float.infinity,0.0f,-1.0f,float.max])
        enforce(input.view().tryGaussianBlurOwned(roi,affected[],sigma,ImageSampleDomain.raw,limits).error()==RasterImageError.invalidParameter);
    enforce(input.view().tryGaussianBlurOwned(roi,affected[],.75f,ImageSampleDomain.raw,ImageOperationLimits(1,1_000_000)).error()==RasterImageError.budgetExceeded);
    enforce(input.view().tryGaussianBlurOwned(roi,affected[],.75f,ImageSampleDomain.raw,ImageOperationLimits(1_000_000,1)).error()==RasterImageError.budgetExceeded);
    enforce(input.view().tryResizeNearestOwned(roi,0,2,limits).error()==RasterImageError.invalidParameter);
    enforce(input.view().tryResizeNearestOwned(Region2D(6,0,2,1),2,2,limits).error()==RasterImageError.invalidRegion);
    enforce(input.view().tryResizeNearestOwned(roi,size_t.max,2,limits).error()==RasterImageError.invalidParameter);
    enforce(input.view().tryResizeNearestOwned(roi,2,2,ImageOperationLimits(1,0)).error()==RasterImageError.budgetExceeded);
    auto cancelledLimits=ImageOperationLimits(limits.maxResultBytes,limits.maxWorkBytes);cancelledLimits.cancelled=() @safe {return true;};
    enforce(input.view().tryResizeNearestOwned(roi,2,2,cancelledLimits).error()==RasterImageError.cancelled);
    size_t queries;cancelledLimits.cancelled=() @safe {return ++queries>4;};
    enforce(input.view().tryGaussianBlurOwned(roi,affected[],.75f,ImageSampleDomain.raw,cancelledLimits).error()==RasterImageError.cancelled);
    cancelledLimits.cancelled=() @safe {throw new Exception("cancel query");};
    bool threw;try{auto unexpected=input.view().tryResizeNearestOwned(roi,2,2,cancelledLimits);enforce(false,"expected cancellation-query exception");}catch(Exception e){threw=e.msg=="cancel query";}
    enforce(threw);
    foreach(weight;[cast(ubyte)0,128,255])
    {
        fillMask(mask,cast(ubyte)weight);
        auto mapped=input.view().tryGaussianBlurOwned(roi,affected[],.75f,ImageSampleDomain.normalized,limits,mask.view(),validity.view());
        enforce(mapped.hasValue);auto owner=mapped.value();
        foreach(y;0..3)foreach(x;0..5)foreach(c;0..4)
        {
            const original=sample!float(c,x+1,y+1);
            const want=c==3?original:original+(weight/255.0)*(gaussianReference!float(c,x+1,y+1)-original);
            enforce(abs(get(owner.view(),c,x,y)-want)<2e-6);
        }
    }
    foreach(y;0..5)foreach(x;0..7)
        set(mask,0,x,y,cast(ubyte)([0,128,255][(x+2*y)%3]));
    auto varying=input.view().tryGaussianBlurOwned(roi,affected[],.75f,ImageSampleDomain.normalized,limits,mask.view(),validity.view());
    enforce(varying.hasValue);auto varyingOwner=varying.value();
    foreach(y;0..3)foreach(x;0..5)
    {
        const weight=[0,128,255][(x+1+2*(y+1))%3]/255.0;
        const original=sample!float(0,x+1,y+1);
        const want=original+weight*(gaussianReference!float(0,x+1,y+1)-original);
        enforce(abs(get(varyingOwner.view(),0,x,y)-want)<2e-6);
    }
    fillMask(validity,0);
    enforce(input.view().tryGaussianBlurOwned(roi,affected[],.75f,ImageSampleDomain.normalized,limits,mask.view(),validity.view()).error()==RasterImageError.invalidSample);
    enforce(input.view().tryResizeNearestOwned(roi,2,2,limits,validity.view()).error()==RasterImageError.invalidSample);
    fillMask(validity,1);set(validity,0,0,0,cast(ubyte)0);
    // Gaussian needs its halo; nearest only tests samples selected by the target.
    enforce(input.view().tryGaussianBlurOwned(roi,affected[],.75f,ImageSampleDomain.normalized,limits,mask.view(),validity.view()).hasError);
    enforce(input.view().tryResizeNearestOwned(roi,1,1,limits,validity.view()).hasValue);
    set(input,0,1,1,float.nan);fillMask(mask,0);
    enforce(input.view().tryGaussianBlurOwned(roi,affected[],.75f,ImageSampleDomain.raw,limits,mask.view()).error()==RasterImageError.invalidSample);
    set(input,0,1,1,2.0f);
    enforce(input.view().tryGaussianBlurOwned(roi,affected[],.75f,ImageSampleDomain.normalized,limits).error()==RasterImageError.invalidSample);
    enforce(input.view().tryGaussianBlurOwned(roi,affected[],.75f,ImageSampleDomain.raw,limits).hasValue);
    set(input,3,1,1,float.nan);
    auto preserved=input.view().tryGaussianBlurOwned(roi,affected[],.75f,ImageSampleDomain.raw,limits);
    enforce(preserved.hasValue);auto owner=preserved.value();enforce(isNaN(get(owner.view(),3,0,0)));
    auto exact=input.view().tryResizeNearestOwned(Region2D(1,1,1,1),2,2,limits);
    enforce(exact.hasValue);auto copied=exact.value();enforce(isNaN(get(copied.view(),3,1,1)));
    set(input,3,1,1,-0.0f);
    auto zero=input.view().tryResizeNearestOwned(Region2D(1,1,1,1),2,2,limits);
    enforce(zero.hasValue);auto signed=zero.value();enforce(signbit(get(signed.view(),3,0,0)));
    enforce(get(input.view(),0,1,1)==2); // none of the operations changed the input
}

private void ownershipAndExtremeSamples() @safe
{
    const roi=Region2D(0,0,2,1);
    bool[1] affected=[true];
    const limits=ImageOperationLimits(4096,4096);
    auto input=fixture!float(2,1,1);
    set(input,0,0,0,-0.0f);set(input,0,1,0,.25f);
    auto status=input.view().tryGaussianBlurOwned(roi,affected[],float.min_normal/2,ImageSampleDomain.raw,limits);
    enforce(status.hasValue);auto kept=status.value();status=typeof(status).init;
    enforce(signbit(get(kept.view(),0,0,0))&&get(kept.view(),0,1,0)==.25);
    set(input,0,1,0,.75f);enforce(get(kept.view(),0,1,0)==.25); // source/output never alias
    input=RasterLease!float.init;
    auto mapped=kept.view().tryResizeNearestOwned(roi,3,1,limits);
    enforce(mapped.hasValue);auto copied=mapped.value();mapped=typeof(mapped).init;kept=RasterLease!float.init;
    enforce(get(copied.view(),0,2,0)==.25&&signbit(get(copied.view(),0,0,0)));
    auto doubles=fixture!double(2,1,1,false,true,true);
    set(doubles,0,0,0,double.infinity);set(doubles,0,1,0,double.nan);
    auto raw=doubles.view().tryResizeNearestOwned(roi,3,1,limits);
    enforce(raw.hasValue);auto exact=raw.value();raw=typeof(raw).init;doubles=RasterLease!double.init;
    enforce(get(exact.view(),0,0,0)==double.infinity&&isNaN(get(exact.view(),0,2,0)));
}

private void benchmark() @safe
{
    import std.datetime.stopwatch : StopWatch, AutoStart;
    import std.algorithm : sort;
    import core.memory : GC;
    import std.json : JSONValue;
    enum w=256,h=192;
    auto input=fixture!ubyte(w,h,4,true,true,true);
    bool[4] affected=[true,true,true,false];
    const limits=ImageOperationLimits(4_000_000,4_000_000);
    double[] milliseconds;size_t allocated;double checksum=0;
    foreach(round;0..24)
    {
        const before=GC.stats().allocatedInCurrentThread;auto watch=StopWatch(AutoStart.yes);
        auto blurResult=input.view().tryGaussianBlurOwned(Region2D(0,0,w,h),affected[],1,ImageSampleDomain.normalized,limits);
        enforce(blurResult.hasValue);auto blur=blurResult.value();
        auto toneResult=blur.view().tryLevelsOwned(Region2D(0,0,w,h),affected[],Levels(0,1,2,0,1),4_000_000);
        enforce(toneResult.hasValue);auto tone=toneResult.value();
        auto resizeResult=tone.view().tryResizeNearestOwned(Region2D(0,0,w,h),128,96,limits);
        enforce(resizeResult.hasValue);auto resized=resizeResult.value();
        watch.stop();const value=get(resized.view(),0,64,48);enforce(!isNaN(value)&&value>=0&&value<=1);checksum+=value;
        if(round>=3){milliseconds~=watch.peek.total!"nsecs"/1e6;allocated+=GC.stats().allocatedInCurrentThread-before;}
    }
    auto sorted=milliseconds.dup.sort;
    JSONValue report;report["workload"]=JSONValue("256x192 RGBA8 signed-stride: Gaussian sigma=1 -> Levels gamma=2 -> 128x96 nearest");
    report["rounds_ms"]=JSONValue(milliseconds);report["median_ms"]=JSONValue(sorted[sorted.length/2]);
    report["min_ms"]=JSONValue(sorted[0]);report["max_ms"]=JSONValue(sorted[$-1]);
    report["gc_bytes_per_round"]=JSONValue(allocated/21);report["checksum"]=JSONValue(checksum);
    report["active_pixel_scratch_upper_bound_bytes"]=JSONValue(2*w*h*4*float.sizeof+128*96*4*float.sizeof+3*w*h*float.sizeof+7*float.sizeof);
    writeln(report.toString());
}

void main(string[] args)
{
    if(args.length>1&&args[1]=="--bench"){benchmark();return;}
    size_t count;
    static foreach(T;AliasSeq!(ubyte,ushort,float,double))count+=layouts!T();
    failuresAndMasks();ownershipAndExtremeSamples();writeln("RASTER_OPERATOR_CONTRACT=PASS; independent sample checks=",count);
}
