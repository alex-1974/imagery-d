module app;
import imagery.mask_topology;
import imagery.resize : ResizeFilter,ResizePixels,ResizeOptions,ResizeValidity,ResizeClip;
import imagery.convolution : FilterBorder;
import imagery.raster_ops : ImageOperationLimits,RasterImageError;
import raster : RasterView,RasterLease,OwnedByteResource,PlaneByteLayout,Region2D,tryAdoptMallocResource,tryImportOwnedRaster;
import std.exception : enforce;
import std.stdio : writeln;
import std.json : JSONValue,JSONType,parseJSON;
import std.file : readText;
import std.conv : to;
import std.meta : AliasSeq;
import std.math : abs;
import core.stdc.stdlib : malloc,free;
// Test-only allocation: every byte offset lies in the fresh allocation; raster-d
// validates layouts and owns the adopted malloc block. No raw pointer escapes.
private RasterLease!T fixture(T)(size_t w,size_t h,size_t channels=1,bool interleaved=true,bool rx=false,bool ry=false) @trusted
{
    const step=interleaved?channels:1,row=w*step+3,plane=interleaved?0:row*h+5;
    const count=interleaved?row*h:plane*channels;
    auto memory=cast(T*)malloc(count*T.sizeof);enforce(memory !is null);memory[0..count]=0;
    auto layouts=new PlaneByteLayout[channels];
    foreach(c;0..channels)
    {
        const origin=(interleaved?c:c*plane)+(rx?(w-1)*step:0)+(ry?(h-1)*row:0);
        const dx=rx?-cast(ptrdiff_t)step:cast(ptrdiff_t)step,dy=ry?-cast(ptrdiff_t)row:cast(ptrdiff_t)row;
        layouts[c]=PlaneByteLayout(origin*T.sizeof,dy*T.sizeof,dx*T.sizeof);
        foreach(y;0..h)foreach(x;0..w)
        {
            const n=(x*17+y*31+c*47)%256;
            static if(is(T==ubyte))const value=cast(T)n;
            else static if(is(T==ushort))const value=cast(T)(n*257);
            else const value=cast(T)(n/255.0);
            memory[cast(ptrdiff_t)origin+cast(ptrdiff_t)x*dx+cast(ptrdiff_t)y*dy]=value;
        }
    }
    OwnedByteResource resource;
    if(!tryAdoptMallocResource(memory,count*T.sizeof,resource)){free(memory);enforce(false);}
    RasterLease!T owner;enforce(tryImportOwnedRaster!T(resource,layouts,Region2D(0,0,w,h),owner).ok);return owner;
}
private T get(T)(scope RasterView!T view,size_t c,size_t x,size_t y) @safe
{T value;enforce(view.trySample(c,x,y,value));return value;}
private void set(T)(ref RasterLease!T image,size_t c,size_t x,size_t y,T value) @safe
{bool writable;scope auto view=image.tryWritableView(writable);enforce(writable&&view.trySetSample(c,x,y,value));}
private ImageOperationLimits limits() @safe{return ImageOperationLimits(64_000_000,64_000_000);}

private void contracts() @safe
{
    auto source=fixture!ubyte(5,5,2);const roi=Region2D(0,0,5,5);const input=MaskInput(0,1);
    foreach(y;0..5)foreach(x;0..5){set(source,0,x,y,cast(ubyte)255);set(source,1,x,y,cast(ubyte)255);}set(source,0,1,1,cast(ubyte)0);
    auto distance=source.view.tryDistanceTransformOwned(roi,input,DistanceOptions(2,1),limits());enforce(distance.hasValue);auto field=distance.value();
    import std.math : hypot;
    foreach(y;0..5)foreach(x;0..5)
    {const expected=hypot(2.*(cast(long)x-1),cast(double)y-1);enforce(expected==0?get(field.view,0,x,y)==0:abs(get(field.view,0,x,y)/expected-1)<1e-15);enforce(get(field.view,1,x,y)==1&&get(field.view,2,x,y)==1&&get(field.view,3,x,y)==1);}
    MaskCleanupOptions cleanup;cleanup.maxHolePixels=1;
    auto cleaned=source.view.tryCleanMaskOwned(roi,input,cleanup,limits());enforce(cleaned.hasValue);auto clean=cleaned.value();enforce(get(clean.view,0,1,1)==255);
    // Unknown contact does not become an artificial fillable enclosed hole.
    set(source,1,1,0,cast(ubyte)0);auto barrier=source.view.tryCleanMaskOwned(roi,input,cleanup,limits());enforce(barrier.hasValue);auto kept=barrier.value();enforce(get(kept.view,0,1,1)==0&&get(kept.view,1,1,0)==0);
    auto block=fixture!ubyte(2,2);foreach(y;0..2)foreach(x;0..2)set(block,0,x,y,cast(ubyte)255);
    auto thin=block.view.trySkeletonizeOwned(Region2D(0,0,2,2),MaskInput.init,limits());enforce(thin.hasValue);auto skeleton=thin.value();size_t count=0;
    foreach(y;0..2)foreach(x;0..2)count+=get(skeleton.view,0,x,y)!=0;enforce(count==1,"2x2 topology representative lost");
    auto noSeed=block.view.tryDistanceTransformOwned(Region2D(0,0,2,2),MaskInput.init,DistanceOptions.init,limits());enforce(noSeed.hasValue);auto undefined=noSeed.value();enforce(get(undefined.view,3,0,0)==0);
    auto exterior=block.view.tryDistanceTransformOwned(Region2D(0,0,2,2),MaskInput.init,DistanceOptions(1,1,true),limits());enforce(exterior.hasValue);auto edged=exterior.value();enforce(get(edged.view,0,0,0)==1&&get(edged.view,2,0,0)==-1);
    auto line=fixture!ubyte(3,1);set(line,0,0,0,cast(ubyte)0);set(line,0,1,0,cast(ubyte)255);set(line,0,2,0,cast(ubyte)0);
    auto tie=line.view.tryDistanceTransformOwned(Region2D(0,0,3,1),MaskInput.init,DistanceOptions.init,limits());enforce(tie.hasValue);auto tied=tie.value();enforce(get(tied.view,1,1,0)==0);
    auto anisotropic=line.view.tryDistanceTransformOwned(Region2D(0,0,3,1),MaskInput.init,DistanceOptions(1e-300,1e300),limits());enforce(anisotropic.hasValue);auto scaled=anisotropic.value();enforce(get(scaled.view,0,1,0)==1e-300);
    auto scientific=fixture!ubyte(5,3);foreach(y;0..3)foreach(x;0..5)set(scientific,0,x,y,cast(ubyte)255);
    set(scientific,0,4,0,cast(ubyte)0);set(scientific,0,1,2,cast(ubyte)0);
    auto precise=scientific.view.tryDistanceTransformOwned(Region2D(0,0,5,3),MaskInput.init,DistanceOptions(1e-200,1e200),limits());enforce(precise.hasValue);auto nearest=precise.value();
    enforce(get(nearest.view,1,1,1)==1&&get(nearest.view,2,1,1)==2,"Tiny orthogonal contribution lost in nearest-background ordering");
    auto marker=fixture!ubyte(3,1);set(marker,0,0,0,cast(ubyte)0);set(marker,0,1,0,cast(ubyte)255);set(marker,0,2,0,cast(ubyte)0);
    foreach(x;0..3)set(line,0,x,0,cast(ubyte)255);
    auto reconstruction=marker.view.tryReconstructMaskOwned(line.view,Region2D(0,0,3,1),MaskInput.init,MaskInput.init,MaskReconstruction.dilation,MaskConnectivity.four,limits());enforce(reconstruction.hasValue);auto reached=reconstruction.value();
    foreach(x;0..3)enforce(get(reached.view,0,x,0)==255);
    MaskOffset[1] shift=[MaskOffset(1,0)];auto shifted=marker.view.tryMaskMorphologyOwned(Region2D(0,0,3,1),MaskInput.init,shift[],MaskMorphology.dilate,limits());enforce(shifted.hasValue);auto moved=shifted.value();enforce(get(moved.view,0,1,0)==0&&get(moved.view,0,2,0)==255);
    auto cap=limits();cap.maxWorkBytes=0;enforce(source.view.trySkeletonizeOwned(roi,input,cap).error()==RasterImageError.budgetExceeded);
    cap=limits();cap.maxResultBytes=49;enforce(source.view.tryCleanMaskOwned(roi,input,cleanup,cap).error()==RasterImageError.budgetExceeded);
    cap=limits();cap.cancelled=() @safe {return true;};enforce(source.view.tryDistanceTransformOwned(roi,input,DistanceOptions.init,cap).error()==RasterImageError.cancelled);
    cap=limits();cap.cancelled=() @safe {throw new Exception("cancel");};bool caught=false;
    try {auto r=source.view.tryCleanMaskOwned(roi,input,cleanup,cap);} catch(Exception e){caught=true;} enforce(caught);
    auto retained=field;source=RasterLease!ubyte.init;distance=typeof(distance).init;enforce(get(retained.view,3,4,4)==1);
    writeln("MASK_TOPOLOGY_CONTRACTS=PASS");
}
private JSONValue serialized(R)(ref R result)
{
    if(result.hasError)return JSONValue(["error":JSONValue(to!string(result.error()))]);
    auto owner=result.value();JSONValue[] values;foreach(c;0..owner.view.planeCount)foreach(y;0..owner.view.height)foreach(x;0..owner.view.width)values~=JSONValue(cast(double)get(owner.view,c,x,y));
    return JSONValue(["values":JSONValue(values)]);
}
private JSONValue run(JSONValue q)
{
    const w=q["w"].integer,h=q["h"].integer,layout=q["layout"].integer;
    auto source=fixture!ubyte(w,h,2,(layout&1)==0,(layout&2)!=0,(layout&4)!=0);
    auto validity=fixture!ubyte(w,h);foreach(y;0..h)foreach(x;0..w)
    {const i=y*w+x;set(source,0,x,y,cast(ubyte)q["values"][i].integer);set(source,1,x,y,cast(ubyte)q["internal"][i].integer);set(validity,0,x,y,cast(ubyte)q["validity"][i].integer);}
    auto a=q["roi"].array;const roi=Region2D(a[0].integer,a[1].integer,a[2].integer,a[3].integer);const input=MaskInput(0,1);
    switch(q["kind"].str)
    {
        case "distance":
            auto o=DistanceOptions(q["sx"].floating,q["sy"].floating,q["outside"].boolean);
            auto r=source.view.tryDistanceTransformOwned(roi,input,o,limits(),validity.view);return serialized(r);
        case "thin":
            auto r=source.view.trySkeletonizeOwned(roi,input,limits(),validity.view);return serialized(r);
        case "morph":
            MaskOffset[] offsets;foreach(v;q["offsets"].array)offsets~=MaskOffset(cast(int)v[0].integer,cast(int)v[1].integer);
            auto r=source.view.tryMaskMorphologyOwned(roi,input,offsets,cast(MaskMorphology)q["operation"].integer,limits(),q["outside"].boolean,validity.view);return serialized(r);
        case "cleanup":
            auto o=MaskCleanupOptions(q["minimum"].integer,q["holes"].integer,cast(MaskConnectivity)q["connectivity"].integer);
            auto r=source.view.tryCleanMaskOwned(roi,input,o,limits(),validity.view);return serialized(r);
        case "reconstruct":
            auto marker=fixture!ubyte(w,h,2);foreach(y;0..h)foreach(x;0..w){const i=y*w+x;set(marker,0,x,y,cast(ubyte)q["marker"][i].integer);set(marker,1,x,y,cast(ubyte)q["marker_validity"][i].integer);}
            auto r=marker.view.tryReconstructMaskOwned(source.view,roi,input,input,cast(MaskReconstruction)q["operation"].integer,cast(MaskConnectivity)q["connectivity"].integer,limits(),validity.view);return serialized(r);
        default:enforce(false);return JSONValue.init;
    }
}
private void benchmark()
{
    import core.time : MonoTime;import core.memory : GC;import std.algorithm : sort;
    import imagery.analysis.feature_components : componentScratchBytes;
    enum w=128,h=96,n=w*h;
    auto source=fixture!ubyte(w,h,2),marker=fixture!ubyte(w,h,2);
    foreach(y;0..h)foreach(x;0..w)
    {
        const dx=cast(long)x-64,dy=cast(long)y-48;
        const member=(dx*dx+dy*dy<32*32&&dx*dx+dy*dy>6*6)||((x*17+y*31)%89==0);
        set(source,0,x,y,cast(ubyte)(member?255:0));set(source,1,x,y,cast(ubyte)255);
        set(marker,0,x,y,cast(ubyte)(member&&x==64&&y==32?255:0));set(marker,1,x,y,cast(ubyte)255);
    }
    const roi=Region2D(0,0,w,h),input=MaskInput(0,1);
    MaskCleanupOptions cleanup;cleanup.minObjectPixels=3;cleanup.maxHolePixels=4;
    MaskOffset[5] offsets=[MaskOffset(0,0),MaskOffset(-1,0),MaskOffset(1,0),MaskOffset(0,-1),MaskOffset(0,1)];
    JSONValue[] records;
    JSONValue measure(F)(string kind,F operation,size_t work)
    {
        double[] times;size_t allocated;double checksum=0;JSONValue output;
        foreach(round;0..8)
        {
            GC.collect();const before=GC.stats.allocatedInCurrentThread;const start=MonoTime.currTime;
            auto result=operation(limits());enforce(result.hasValue);auto owner=result.value();
            const elapsed=(MonoTime.currTime-start).total!"nsecs"/1e6;
            const used=GC.stats.allocatedInCurrentThread-before;
            if(round>=3){times~=elapsed;allocated+=used;}
            if(round==7){output=serialized(result);foreach(c;0..owner.view.planeCount)foreach(y;0..h)foreach(x;0..w)checksum+=get(owner.view,c,x,y);}
        }
        // Discover the exact admitted work cap outside timing. This also checks
        // both sides of each data-dependent cleanup admission boundary.
        size_t low=0,high=64_000_000;
        while(low<high)
        {
            const mid=low+(high-low)/2;auto cap=limits();cap.maxWorkBytes=mid;
            auto probe=operation(cap);if(probe.hasValue)high=mid;else {enforce(probe.error()==RasterImageError.budgetExceeded);low=mid+1;}
        }
        work=low;
        JSONValue record;record["kind"]=JSONValue(kind);record["rounds_ms"]=JSONValue(times);times.sort;record["median_ms"]=JSONValue(times[2]);
        record["gc_bytes_per_round"]=JSONValue(allocated/5);record["work_payload_bytes"]=JSONValue(work);record["result_bytes"]=JSONValue(kind=="distance"?n*32:n*2);record["checksum"]=JSONValue(checksum);record["output"]=output;return record;
    }
    records~=measure("distance",(ImageOperationLimits cap){return source.view.tryDistanceTransformOwned(roi,input,DistanceOptions(2,1),cap);},2*n+8*n+h*size_t.sizeof+(h+1)*size_t.sizeof);
    records~=measure("thin",(ImageOperationLimits cap){return source.view.trySkeletonizeOwned(roi,input,cap);},3*n);
    records~=measure("cleanup",(ImageOperationLimits cap){return source.view.tryCleanMaskOwned(roi,input,cleanup,cap);},7*n+1+componentScratchBytes(n));
    records~=measure("reconstruct",(ImageOperationLimits cap){return marker.view.tryReconstructMaskOwned(source.view,roi,input,input,MaskReconstruction.dilation,MaskConnectivity.eight,cap);},n*(4+size_t.sizeof));
    records~=measure("morph",(ImageOperationLimits cap){return source.view.tryMaskMorphologyOwned(roi,input,offsets[],MaskMorphology.opening,cap);},3*n+offsets.length*MaskOffset.sizeof);
    writeln(JSONValue(records));
}
void main(string[] args)
{
    if(args.length==2&&args[1]=="--benchmark"){benchmark();return;}
    if(args.length==2){JSONValue[] outValues;foreach(q;parseJSON(readText(args[1])).array)outValues~=run(q);writeln(JSONValue(outValues));return;}
    contracts();writeln("MASK_TOPOLOGY_CONSUMER=PASS");
}
