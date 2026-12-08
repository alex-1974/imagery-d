module core_review;
import imagery.watershed;
import imagery.threshold : ThresholdInput,ThresholdSignal,ThresholdMissing;
import imagery.raster_ops : ImageOperationLimits,RasterImageError,ImageSampleDomain;
import imagery.mask_topology : MaskConnectivity;
import imagery.result : Result;
import raster : RasterView,RasterLease,OwnedByteResource,PlaneByteLayout,Region2D,tryAdoptMallocResource,tryImportOwnedRaster;
import std.exception : enforce;
import std.stdio : writeln;
import std.algorithm.mutation : move;
import core.stdc.stdlib : malloc,free;
import std.math : isFinite;

// Setup only. Fresh initialized POD memory, padded planar/interleaved layouts,
// optional reversal. raster-d validates and adopts all storage.
RasterLease!T fixture(T)(size_t w,size_t h,size_t channels=1,uint layout=0) @trusted {
    bool planar=(layout&1)!=0,rx=(layout&2)!=0,ry=(layout&4)!=0;
    const step=planar?1:channels,row=w*step+3,plane=row*h+5;
    const count=planar?plane*channels:row*h;
    auto memory=cast(T*)malloc(count*T.sizeof);enforce(memory !is null);memory[0..count]=0;
    auto planes=new PlaneByteLayout[channels];
    foreach(c;0..channels){
        const origin=(planar?c*plane:c)+(rx?(w-1)*step:0)+(ry?(h-1)*row:0);
        planes[c]=PlaneByteLayout(origin*T.sizeof,(ry?-cast(ptrdiff_t)row:cast(ptrdiff_t)row)*T.sizeof,(rx?-cast(ptrdiff_t)step:cast(ptrdiff_t)step)*T.sizeof);
    }
    OwnedByteResource backing;
    if(!tryAdoptMallocResource(memory,count*T.sizeof,backing)){free(memory);enforce(false);}
    RasterLease!T outOwner;enforce(tryImportOwnedRaster!T(backing,planes,Region2D(0,0,w,h),outOwner).ok);
    return outOwner;
}
void put(T,V)(ref RasterLease!T im,size_t c,size_t x,size_t y,V v) @safe {
    bool ok;scope auto view=im.tryWritableView(ok);enforce(ok&&view.trySetSample(c,x,y,cast(T)v));
}
T get(T)(scope RasterView!T im,size_t c,size_t x,size_t y) @safe {
    T v;enforce(im.trySample(c,x,y,v));return v;
}
alias WS=Result!(RasterLease!uint,RasterImageError);
ImageOperationLimits ample() @safe {return ImageOperationLimits(100_000_000,100_000_000);}
WS flood(T)(ref RasterLease!T e,ref RasterLease!uint m,WatershedOptions o=WatershedOptions.init) @safe {
    return e.view.tryMarkerWatershedOwned(m.view,Region2D(0,0,e.view.width,e.view.height),ThresholdInput.init,o,ample());
}
void error(ref WS r,RasterImageError expected) @safe {enforce(r.hasError&&!r.hasValue&&r.error()==expected);}

// Independent specification interpreter: append-only discovery log and a linear
// selection over every live item. No heap, no copied production queue code.
struct Pending {size_t pixel; double height; uint basin; bool live;}
uint[] reference(size_t w,size_t h,const(double)[] e,const(uint)[] m,const(ubyte)[] active,bool eight,bool lines) @safe {
    const n=w*h;auto outp=new uint[3*n];auto discovered=new bool[n];Pending[] log;
    foreach(i;0..n){outp[n+i]=active[i]!=0;if(active[i]&&m[i]){outp[i]=m[i];discovered[i]=true;log~=Pending(i,e[i],m[i],true);}}
    while(true){
        size_t selected=size_t.max;
        foreach(k;0..log.length)if(log[k].live&&(selected==size_t.max||log[k].height<log[selected].height))selected=k;
        if(selected==size_t.max)break;
        const current=log[selected];log[selected].live=false;
        const x=current.pixel%w,y=current.pixel/w;size_t[] neighbors;
        foreach(yy;y?y-1:y..(y+1<h?y+2:h))foreach(xx;x?x-1:x..(x+1<w?x+2:w)){
            if(xx==x&&yy==y)continue;
            if(!eight&&xx!=x&&yy!=y)continue;
            const other=yy*w+xx;if(active[other])neighbors~=other;
        }
        if(lines&&m[current.pixel]==0){
            bool blocked=false;
            foreach(other;neighbors)if(outp[other]&&outp[other]!=current.basin)blocked=true;
            if(blocked){outp[2*n+current.pixel]=1;continue;}
            outp[current.pixel]=current.basin;
        }
        foreach(other;neighbors)if(!discovered[other]){
            discovered[other]=true;
            if(!lines)outp[other]=current.basin;
            double height=current.height>e[other]?current.height:e[other];
            log~=Pending(other,height,current.basin,true);
        }
    }
    return outp;
}
size_t cases;
void compare(T)(size_t w,size_t h,double[] heights,uint[] seeds,ubyte[] active,uint layout,bool eight,bool lines,bool roiCase=false) @safe {
    const sw=w+(roiCase?2:0),sh=h+(roiCase?2:0),ox=roiCase?1:0,oy=ox;
    auto e=fixture!T(sw,sh,2,layout);auto m=fixture!uint(sw,sh,2,layout^6);auto a=fixture!ubyte(sw,sh,1,layout^2);
    bool invalid=false;auto actual=new double[w*h];
    foreach(y;0..h)foreach(x;0..w){const i=y*w+x;put(e,1,ox+x,oy+y,heights[i]);put(m,1,ox+x,oy+y,seeds[i]);put(a,0,ox+x,oy+y,active[i]);actual[i]=cast(T)heights[i];if(!active[i]&&seeds[i])invalid=true;}
    ThresholdInput input;input.plane=1;WatershedOptions options;options.markerPlane=1;
    options.connectivity=eight?MaskConnectivity.eight:MaskConnectivity.four;
    options.lines=lines?WatershedLinePolicy.blockConflicts:WatershedLinePolicy.none;
    auto status=e.view.tryMarkerWatershedOwned(m.view,Region2D(ox,oy,w,h),input,options,ample(),a.view);
    ++cases;
    if(invalid){error(status,RasterImageError.invalidSample);return;}
    enforce(status.hasValue);auto output=status.value();
    // Release Result and inputs before reading the independently retained output.
    status=WS.init;e=RasterLease!T.init;m=RasterLease!uint.init;a=RasterLease!ubyte.init;
    auto retained=output;auto transferred=move(retained);output=RasterLease!uint.init;
    enforce(retained.view.planeCount==0);
    enforce(transferred.view.width==w&&transferred.view.height==h&&transferred.view.planeCount==3);
    auto want=reference(w,h,actual,seeds,active,eight,lines);
    foreach(c;0..3)foreach(y;0..h)foreach(x;0..w){
        const got=get(transferred.view,c,x,y),expected=want[c*w*h+y*w+x];
        if(got!=expected){writeln("MISMATCH case=",cases," shape=",w,"x",h," eight=",eight," lines=",lines," cxy=",c,",",x,",",y," got=",got," expected=",expected," e=",actual," seeds=",seeds," active=",active);enforce(false);}
    }
}
ulong state=0x1870a520246;
uint random() @safe {state^=state<<13;state^=state>>7;state^=state<<17;return cast(uint)state;}
void exhaustive() @safe {
    foreach(bits;0u..16)foreach(labels;0u..81)foreach(mask;0u..16){
        double[] e=new double[4];uint[] m=new uint[4];ubyte[] a=new ubyte[4];uint code=labels;
        foreach(i;0..4){e[i]=(bits>>i)&1;m[i]=[0u,7u,uint.max][code%3];code/=3;a[i]=cast(ubyte)((mask>>i)&1);}
        foreach(eight;[false,true])foreach(lines;[false,true])compare!double(2,2,e,m,a,0,eight,lines);
    }
    writeln("EXHAUSTIVE_2X2=PASS cases=",cases);
}
void randomized() @safe {
    foreach(trial;0..6000){
        const w=1+random()%9,h=1+random()%8;double[] e=new double[w*h];uint[] m=new uint[w*h];ubyte[] a=new ubyte[w*h];
        foreach(i;0..w*h){e[i]=cast(double)(random()%8);const code=random()%8;m[i]=code==0?7:code==1?uint.max:0;a[i]=cast(ubyte)(random()%7!=0);if(m[i])a[i]=1;}
        const layout=random()%8;bool eight=(random()&1)!=0,lines=(random()&1)!=0;
        final switch(trial%4){case 0:compare!ubyte(w,h,e,m,a,layout,eight,lines,true);break;case 1:compare!ushort(w,h,e,m,a,layout,eight,lines,true);break;case 2:compare!float(w,h,e,m,a,layout,eight,lines,true);break;case 3:compare!double(w,h,e,m,a,layout,eight,lines,true);break;}
    }
    writeln("RANDOM_LAYOUT_ROI_TYPES=PASS cases=",cases);
}
void boundaries() @safe {
    auto e=fixture!double(5,1);auto m=fixture!uint(5,1);auto a=fixture!ubyte(5,1);
    foreach(x;0..5){put(a,0,x,0,1);put(e,0,x,0,0);put(m,0,x,0,x==0?uint.max:x==4?7:0);}
    auto limits=ImageOperationLimits(60,185); // 5*(12 output + 37 work), separately capped
    auto r=e.view.tryMarkerWatershedOwned(m.view,Region2D(0,0,5,1),ThresholdInput.init,WatershedOptions.init,limits,a.view);
    enforce(r.hasValue);auto outp=r.value();uint[] expected=[uint.max,uint.max,uint.max,7,7];
    foreach(x;0..5)enforce(get(outp.view,0,x,0)==expected[x]);
    limits.maxResultBytes=59;auto rb=e.view.tryMarkerWatershedOwned(m.view,Region2D(0,0,5,1),ThresholdInput.init,WatershedOptions.init,limits);error(rb,RasterImageError.budgetExceeded);
    limits=ImageOperationLimits(60,184);auto wb=e.view.tryMarkerWatershedOwned(m.view,Region2D(0,0,5,1),ThresholdInput.init,WatershedOptions.init,limits);error(wb,RasterImageError.budgetExceeded);
    auto zero=e.view.tryMarkerWatershedOwned(m.view,Region2D(0,0,5,1),ThresholdInput.init,WatershedOptions.init,ImageOperationLimits.init);error(zero,RasterImageError.budgetExceeded);
    auto empty=e.view.tryMarkerWatershedOwned(m.view,Region2D(0,0,0,1),ThresholdInput.init,WatershedOptions.init,ample());error(empty,RasterImageError.invalidRegion);
    auto badroi=e.view.tryMarkerWatershedOwned(m.view,Region2D(size_t.max,0,1,1),ThresholdInput.init,WatershedOptions.init,ample());error(badroi,RasterImageError.invalidRegion);
    auto noSource=RasterView!double.init.tryMarkerWatershedOwned(m.view,Region2D(0,0,1,1),ThresholdInput.init,WatershedOptions.init,ample());error(noSource,RasterImageError.invalidSource);
    auto wrong=fixture!uint(4,1);auto shape=e.view.tryMarkerWatershedOwned(wrong.view,Region2D(0,0,5,1),ThresholdInput.init,WatershedOptions.init,ample());error(shape,RasterImageError.invalidParameter);
    auto badmask=fixture!ubyte(5,1,2);auto maskstatus=e.view.tryMarkerWatershedOwned(m.view,Region2D(0,0,5,1),ThresholdInput.init,WatershedOptions.init,ample(),badmask.view);error(maskstatus,RasterImageError.invalidMask);
    WatershedOptions opt;opt.markerPlane=1;auto plane=flood(e,m,opt);error(plane,RasterImageError.invalidChannels);
    opt=WatershedOptions.init;opt.lines=cast(WatershedLinePolicy)255;auto line=flood(e,m,opt);error(line,RasterImageError.invalidParameter);
    opt=WatershedOptions.init;opt.connectivity=cast(MaskConnectivity)255;auto connectivity=flood(e,m,opt);error(connectivity,RasterImageError.invalidParameter);
    opt=WatershedOptions.init;opt.missing=cast(ThresholdMissing)255;auto missing=flood(e,m,opt);error(missing,RasterImageError.invalidParameter);
    foreach(v;[double.nan,double.infinity,-double.infinity]){
        put(e,0,2,0,v);auto excluded=flood(e,m);enforce(excluded.hasValue);auto owned=excluded.value();foreach(c;0..3)enforce(get(owned.view,c,2,0)==0);
        opt=WatershedOptions.init;opt.missing=ThresholdMissing.reject;auto rejected=flood(e,m,opt);error(rejected,RasterImageError.invalidSample);
        put(m,0,2,0,uint.max);auto seeded=flood(e,m);error(seeded,RasterImageError.invalidSample);put(m,0,2,0,0);
    }
    put(e,0,2,0,0);put(a,0,0,0,0);auto inactive=e.view.tryMarkerWatershedOwned(m.view,Region2D(0,0,5,1),ThresholdInput.init,WatershedOptions.init,ample(),a.view);error(inactive,RasterImageError.invalidSample);
    // All-invalid and unseeded components still have explicit valid/ridge planes.
    foreach(x;0..5){put(m,0,x,0,0);put(a,0,x,0,0);}
    auto absent=e.view.tryMarkerWatershedOwned(m.view,Region2D(0,0,5,1),ThresholdInput.init,WatershedOptions.init,ample(),a.view);enforce(absent.hasValue);auto ao=absent.value();foreach(x;0..5)foreach(c;0..3)enforce(get(ao.view,c,x,0)==0);
    auto unseeded=flood(e,m);enforce(unseeded.hasValue);auto uo=unseeded.value();foreach(x;0..5){enforce(get(uo.view,0,x,0)==0&&get(uo.view,1,x,0)==1&&get(uo.view,2,x,0)==0);}
    // Level order has priority over marker source order; high seed remains protected.
    put(m,0,0,0,7);put(m,0,4,0,uint.max);put(e,0,0,0,100);put(e,0,4,0,-1);
    auto priorities=flood(e,m);enforce(priorities.hasValue);auto po=priorities.value();enforce(get(po.view,0,0,0)==7);foreach(x;1..5)enforce(get(po.view,0,x,0)==uint.max);
    // All n seeds present: exact heap allocation must accommodate n entries.
    auto full=fixture!double(257,1);auto seeds=fixture!uint(257,1);foreach(x;0..257){put(full,0,x,0,cast(double)(257-x));put(seeds,0,x,0,x%2?7:uint.max);}
    foreach(lines;[false,true]){opt=WatershedOptions.init;opt.lines=lines?WatershedLinePolicy.blockConflicts:WatershedLinePolicy.none;auto all=flood(full,seeds,opt);enforce(all.hasValue);auto so=all.value();foreach(x;0..257)enforce(get(so.view,0,x,0)==(x%2?7:uint.max)&&get(so.view,2,x,0)==0);}
    writeln("BOUNDARIES_MISSING_MARKER_UINTMAX_BUDGET=PASS");
}
void cancellation() @safe {
    auto e=fixture!double(600,1);auto m=fixture!uint(600,1);put(m,0,0,0,uint.max);
    foreach(target;1..9){
        size_t calls;auto lim=ample();lim.cancelled=(){return ++calls==target;};
        auto r=e.view.tryMarkerWatershedOwned(m.view,Region2D(0,0,600,1),ThresholdInput.init,WatershedOptions.init,lim);
        error(r,RasterImageError.cancelled);enforce(calls==target);
        enforce(get(m.view,0,0,0)==uint.max&&get(e.view,0,599,0)==0);
    }
    size_t calls;auto lim=ample();lim.cancelled=(){++calls;return false;};
    auto ok=e.view.tryMarkerWatershedOwned(m.view,Region2D(0,0,600,1),ThresholdInput.init,WatershedOptions.init,lim);enforce(ok.hasValue&&calls==8);
    auto sentinel=new Exception("cancel-query sentinel");bool caught;lim.cancelled=(){throw sentinel;};
    try{auto r=e.view.tryMarkerWatershedOwned(m.view,Region2D(0,0,600,1),ThresholdInput.init,WatershedOptions.init,lim);}catch(Exception ex){enforce(ex is sentinel);caught=true;}
    enforce(caught);writeln("CANCEL_ALL_8_CHECKPOINTS_EXCEPTION_INPUT_STABILITY=PASS");
}
void measurements() @safe {
    auto e=fixture!double(5,1,4,7);auto m=fixture!uint(5,1);put(m,0,0,0,7);put(m,0,4,0,uint.max);
    // In raw units any finite value is allowed. Normalized floats require [0,1].
    foreach(x;0..5)put(e,0,x,0,0.5);put(e,0,2,0,2.0);
    ThresholdInput input;input.domain=ImageSampleDomain.normalized;
    auto normalized=e.view.tryMarkerWatershedOwned(m.view,Region2D(0,0,5,1),input,WatershedOptions.init,ample());enforce(normalized.hasValue);auto no=normalized.value();enforce(get(no.view,1,2,0)==0);
    auto raw=flood(e,m);enforce(raw.hasValue);auto ro=raw.value();enforce(get(ro.view,1,2,0)==1);
    foreach(signal;[ThresholdSignal.linearLuminance,ThresholdSignal.srgbLuminance]){
        input=ThresholdInput.init;input.signal=signal;input.red=2;input.green=0;input.blue=1;
        foreach(x;0..5){put(e,0,x,0,0.5);put(e,1,x,0,0.5);put(e,2,x,0,0.5);put(e,3,x,0,double.nan);}
        auto alpha=e.view.tryMarkerWatershedOwned(m.view,Region2D(0,0,5,1),input,WatershedOptions.init,ample());enforce(alpha.hasValue);auto owned=alpha.value();foreach(x;0..5)enforce(get(owned.view,1,x,0)==1);
        put(e,2,2,0,1.1);auto domain=e.view.tryMarkerWatershedOwned(m.view,Region2D(0,0,5,1),input,WatershedOptions.init,ample());enforce(domain.hasValue);auto d=domain.value();enforce(get(d.view,1,2,0)==0);
        input.blue=input.green;auto dup=e.view.tryMarkerWatershedOwned(m.view,Region2D(0,0,5,1),input,WatershedOptions.init,ample());error(dup,RasterImageError.invalidParameter);
    }
    writeln("THRESHOLD_MEASUREMENT_NORMALIZATION_RGB_ALPHA=PASS");
}
// Huge logical broadcast rasters keep the physical resource tiny; the public
// import validates zero-stride alias layouts. Tests never traverse giant ROIs.
RasterLease!T broadcast(T)(size_t w,size_t h) @trusted {
    auto memory=cast(T*)malloc(T.sizeof);enforce(memory !is null);*memory=0;
    OwnedByteResource backing;
    if(!tryAdoptMallocResource(memory,T.sizeof,backing)){free(memory);enforce(false);}
    RasterLease!T owner;
    enforce(tryImportOwnedRaster!T(backing,[PlaneByteLayout(0,0,0)],Region2D(0,0,w,h),owner).ok);
    return owner;
}
void extraEdges() @safe {
    auto e=broadcast!double(cast(size_t)uint.max+1,1);
    auto m=broadcast!uint(cast(size_t)uint.max+1,1);
    size_t calls;auto lim=ImageOperationLimits(size_t.max,size_t.max);lim.cancelled=(){++calls;return true;};
    auto tooMany=e.view.tryMarkerWatershedOwned(m.view,Region2D(0,0,cast(size_t)uint.max+1,1),ThresholdInput.init,WatershedOptions.init,lim);
    error(tooMany,RasterImageError.budgetExceeded);enforce(calls==0);
    // Checked payload overflow is rejected before snapshot or cancellation.
    e=broadcast!double(cast(size_t)1<<32,cast(size_t)1<<32);m=broadcast!uint(cast(size_t)1<<32,cast(size_t)1<<32);
    auto overflow=e.view.tryMarkerWatershedOwned(m.view,Region2D(0,0,cast(size_t)1<<32,cast(size_t)1<<32),ThresholdInput.init,WatershedOptions.init,lim);
    error(overflow,RasterImageError.invalidRegion);enforce(calls==0);
    double[] heights=[-double.max,-double.min_normal, -0.0,0.0,double.min_normal,double.max];
    uint[] markers=[7,0,0,0,0,uint.max];ubyte[] active=[1,1,1,1,1,1];
    foreach(eight;[false,true])foreach(lines;[false,true])compare!double(6,1,heights,markers,active,7,eight,lines);
    auto field=fixture!double(5,1);auto seeds=fixture!uint(5,1);
    put(seeds,0,0,0,7);put(seeds,0,4,0,uint.max);put(field,0,0,0,100);put(field,0,4,0,-1);
    WatershedOptions opt;opt.lines=WatershedLinePolicy.blockConflicts;
    auto result=flood(field,seeds,opt);enforce(result.hasValue);auto owner=result.value();
    uint[] expected=[7,0,uint.max,uint.max,uint.max];
    foreach(x;0..5){enforce(get(owner.view,0,x,0)==expected[x]);enforce(get(owner.view,2,x,0)==(x==1?1:0));}
    // Protected high seed is still only queued when the conflicting candidate
    // is popped: labels of unpopped seeds must participate in blockConflicts.
    writeln("VIRTUAL_UINT_COUNT_OVERFLOW_EXTREME_LEVELS_PROTECTED_CONFLICT=PASS");
}
void main() @safe {boundaries();cancellation();measurements();extraEdges();exhaustive();randomized();writeln("CORE_REVIEW=PASS cases=",cases);}
