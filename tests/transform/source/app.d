module app;
import imagery.transform;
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

private void equal(T)(scope RasterView!T a,scope RasterView!T b) @safe
{
    enforce(a.width==b.width&&a.height==b.height&&a.planeCount==b.planeCount);
    foreach(c;0..a.planeCount)foreach(y;0..a.height)foreach(x;0..a.width)
    {
        const left=get(a,c,x,y),right=get(b,c,x,y);
        import std.bitmanip : nativeToLittleEndian;
        enforce(nativeToLittleEndian(left)==nativeToLittleEndian(right));
    }
}
private void laws(T)() @safe
{
    auto source=fixture!T(9,7,4);const region=Region2D(1,1,7,5);
    foreach(o;0..8)
    {
        auto base=source.view.tryOrientOwned(region,cast(ImageOrientation)o,limits());enforce(base.hasValue);auto expected=base.value();
        foreach(layout;0..8)
        {
            auto other=fixture!T(9,7,4,(layout&1)==0,(layout&2)!=0,(layout&4)!=0);
            auto r=other.view.tryOrientOwned(region,cast(ImageOrientation)o,limits());enforce(r.hasValue);auto candidate=r.value();equal(expected.view,candidate.view);
        }
        // Every reflection and the half-turn are involutions; quarter turns are mutual inverses.
        const inverse=o==5?ImageOrientation.counterclockwise90:o==6?ImageOrientation.clockwise90:cast(ImageOrientation)o;
        auto back=expected.view.tryOrientOwned(Region2D(0,0,expected.view.width,expected.view.height),inverse,limits());enforce(back.hasValue);auto restored=back.value();
        auto cropStatus=source.view.tryOrientOwned(region,ImageOrientation.identity,limits());enforce(cropStatus.hasValue);auto crop=cropStatus.value();equal(restored.view,crop.view);
        ImageHomography matrix;WarpGrid grid;
        enforce(region.tryOrientationGeometry(cast(ImageOrientation)o,matrix,grid).hasValue);
        WarpRequest exactRequest;exactRequest.source=region;exactRequest.forward=matrix;exactRequest.grid=grid;
        WarpPlan exactPlan;enforce(exactRequest.tryPrepareWarp(exactPlan).hasValue);
        WarpOptions exactOptions;exactOptions.filter=ResizeFilter.nearest;
        auto exactStatus=source.view.tryWarpOwned(exactPlan,exactOptions,limits());enforce(exactStatus.hasValue);auto exact=exactStatus.value();equal(exact.view,expected.view);
    }
    WarpRequest req;req.source=region;req.expand=true;WarpPlan plan;enforce(req.tryPrepareWarp(plan).hasValue);
    foreach(filter;[ResizeFilter.nearest,ResizeFilter.bilinear,ResizeFilter.bicubic,ResizeFilter.lanczos3])
    {
        WarpOptions options;options.filter=filter;
        auto r=source.view.tryWarpOwned(plan,options,limits());enforce(r.hasValue);auto output=r.value();
        foreach(c;0..4)foreach(y;0..5)foreach(x;0..7)enforce(get(output.view,c,x,y)==get(source.view,c,x+1,y+1));
    }
    req.expand=false;req.grid=WarpGrid(11,8,-.25,.125);req.forward.matrix=[1.,.04,.3,-.05,1.,-.2,.001,-.002,1.];enforce(req.tryPrepareWarp(plan).hasValue);
    foreach(mode;[ResizePixels.numeric,ResizePixels.srgbRgba,ResizePixels.linearRgba])
    foreach(filter;[ResizeFilter.nearest,ResizeFilter.bilinear,ResizeFilter.bicubic,ResizeFilter.lanczos3])
    foreach(border;[FilterBorder.replicate,FilterBorder.reflect,FilterBorder.mirror,FilterBorder.wrap,FilterBorder.constant])
    {
        WarpOptions options;options.samples.pixels=mode;options.filter=filter;options.border=border;
        WarpWorkspace workspace;auto fullStatus=source.view.tryWarpOwned(plan,options,limits(),workspace);enforce(fullStatus.hasValue);auto full=fullStatus.value();
        auto r=source.view.tryWarpOwned(plan,options,limits(),workspace,Region2D(3,2,5,4));enforce(r.hasValue);auto crop=r.value();
        foreach(c;0..4)foreach(y;0..4)foreach(x;0..5)enforce(get(crop.view,c,x,y)==get(full.view,c,x+3,y+2));
        foreach(layout;0..8)
        {
            auto other=fixture!T(9,7,4,(layout&1)==0,(layout&2)!=0,(layout&4)!=0);
            auto r2=other.view.tryWarpOwned(plan,options,limits(),workspace,Region2D(3,2,5,4));enforce(r2.hasValue);auto owner=r2.value();equal(crop.view,owner.view);
        }
    }
}
private void edgeCases() @safe
{
    auto source=fixture!double(3,2);WarpRequest req;req.source=Region2D(0,0,3,2);req.expand=true;WarpPlan plan;enforce(req.tryPrepareWarp(plan).hasValue);
    auto saved=plan;req.forward.matrix[]=0;enforce(req.tryPrepareWarp(plan).hasError&&plan.grid==saved.grid);
    req.forward=ImageHomography.init;req.forward.matrix[6]=1;req.forward.matrix[8]=0;enforce(req.tryPrepareWarp(plan).hasError);
    req.forward=ImageHomography.init;req.forward.matrix[2]=.25;enforce(req.tryPrepareWarp(plan).hasValue&&plan.grid.width==4&&plan.grid.originX==0);
    req.expand=false;req.grid=WarpGrid(3,2);req.forward=ImageHomography.init;enforce(req.tryPrepareWarp(plan).hasValue);
    WarpOptions options;auto cap=limits();cap.maxResultBytes=47;
    enforce(source.view.tryWarpOwned(plan,options,cap).error()==RasterImageError.budgetExceeded);
    cap=limits();cap.maxWorkBytes=0;enforce(source.view.tryWarpOwned(plan,options,cap).error()==RasterImageError.budgetExceeded);
    options.filter=ResizeFilter.area;enforce(source.view.tryWarpOwned(plan,options,limits()).error()==RasterImageError.invalidParameter);options.filter=ResizeFilter.bilinear;
    options.footprintX=0;enforce(source.view.tryWarpOwned(plan,options,limits()).hasError);options.footprintX=1;
    auto valid=fixture!ubyte(3,2);foreach(y;0..2)foreach(x;0..3)set(valid,0,x,y,cast(ubyte)1);set(valid,0,1,0,cast(ubyte)0);
    // At an integer center, zero-weight invalid neighbors impose no dependency.
    auto exact=source.view.tryWarpOwned(plan,options,limits(),Region2D(0,0,1,1),valid.view);enforce(exact.hasValue);
    enforce(source.view.tryWarpOwned(plan,options,limits(),Region2D(1,0,1,1),valid.view).error()==RasterImageError.invalidSample);
    options.samples.validity=ResizeValidity.exclude;enforce(source.view.tryWarpOwned(plan,options,limits(),Region2D(1,0,1,1),valid.view).hasError);
    options.samples.validity=ResizeValidity.strict;req.forward.matrix[2]=1e100;enforce(req.tryPrepareWarp(plan).hasValue);
    double[1] fill=[.75];options.outsideValues=fill[];
    auto outside=source.view.tryWarpOwned(plan,options,limits(),Region2D.init,valid.view);enforce(outside.hasValue);auto outOwner=outside.value();enforce(get(outOwner.view,0,1,0)==.75);
    // A fixed-grid inverse horizon is fill, but cannot extend periodically.
    req.forward.matrix=[1.,0,0,0,1,0,1.,0,1.];enforce(req.tryPrepareWarp(plan).hasValue);
    auto horizon=source.view.tryWarpOwned(plan,options,limits(),Region2D(1,0,1,1));enforce(horizon.hasValue);auto horizonOwner=horizon.value();enforce(get(horizonOwner.view,0,0,0)==.75);
    options.border=FilterBorder.wrap;enforce(source.view.tryWarpOwned(plan,options,limits()).hasError);options=WarpOptions.init;
    req.forward=ImageHomography.init;enforce(req.tryPrepareWarp(plan).hasValue);
    foreach(y;0..2)foreach(x;0..3)set(source,0,x,y,double.max);
    auto huge=source.view.tryWarpOwned(plan,options,limits());enforce(huge.hasValue);auto hugeOwner=huge.value();enforce(get(hugeOwner.view,0,1,0)==double.max);
    // Final-publication cancellation never returns the partially built owner.
    cap=limits();size_t calls=0;cap.cancelled=() @safe {++calls;return false;};
    auto completed=source.view.tryWarpOwned(plan,options,cap);enforce(completed.hasValue);const last=calls;
    calls=0;cap.cancelled=() @safe {return ++calls==last;};enforce(source.view.tryWarpOwned(plan,options,cap).error()==RasterImageError.cancelled);
    cap=limits();cap.cancelled=() @safe {throw new Exception("query");};bool caught=false;
    try {auto r=source.view.tryWarpOwned(plan,options,cap);} catch(Exception e){caught=true;} enforce(caught);
    // Independent result lifetime after both source and Result release.
    auto result=source.view.tryOrientOwned(req.source,ImageOrientation.transpose,limits());enforce(result.hasValue);auto retained=result.value();source=RasterLease!double.init;result=typeof(result).init;enforce(get(retained.view,0,0,0)==double.max);
    // Same-size initialized union reinterpretation is test-only; every double bit
    // pattern is representable and the union never exposes a pointer or a borrow.
    auto bits=fixture!double(2,1);set(bits,0,0,0,fromBits(0xfff8_1234_5678_9abcUL));set(bits,0,1,0,-0.0);
    auto orientedStatus=bits.view.tryOrientOwned(Region2D(0,0,2,1),ImageOrientation.flipX,limits());enforce(orientedStatus.hasValue);auto oriented=orientedStatus.value();
    enforce(rawBits(get(oriented.view,0,1,0))==0xfff8_1234_5678_9abcUL&&rawBits(get(oriented.view,0,0,0))==0x8000_0000_0000_0000UL);
    writeln("TRANSFORM_EDGE_CONTRACTS=PASS");
}
// Test-only, same-size initialized union access; all bit patterns are valid.
private ulong rawBits(double value) @trusted
{union Bits {double value;ulong bits;} Bits bits;bits.value=value;return bits.bits;}
private double fromBits(ulong value) @trusted
{union Bits {double value;ulong bits;} Bits bits;bits.bits=value;return bits.value;}
private double number(JSONValue v)
{return v.type==JSONType.integer?cast(double)v.integer:v.type==JSONType.uinteger?cast(double)v.uinteger:v.floating;}
private JSONValue run(T)(JSONValue q)
{
    const w=q["w"].integer,h=q["h"].integer,c=q["c"].integer,layout=q["layout"].integer;
    auto source=fixture!T(w,h,c,(layout&1)==0,(layout&2)!=0,(layout&4)!=0);
    foreach(plane;0..c)foreach(y;0..h)foreach(x;0..w)set(source,plane,x,y,cast(T)number(q["values"][plane*w*h+y*w+x]));
    auto rv=q["roi"].array;const roi=Region2D(rv[0].integer,rv[1].integer,rv[2].integer,rv[3].integer);
    WarpRequest req;req.source=roi;req.expand=q["expand"].boolean;
    req.grid=WarpGrid(q["width"].integer,q["height"].integer,number(q["ox"]),number(q["oy"]));
    foreach(i;0..9)req.forward.matrix[i]=number(q["matrix"][i]);
    WarpPlan plan;auto prepared=req.tryPrepareWarp(plan);
    if(prepared.hasError)return JSONValue(["error":JSONValue(to!string(prepared.error()))]);
    WarpOptions o;o.filter=cast(ResizeFilter)q["filter"].integer;o.samples.pixels=cast(ResizePixels)q["pixels"].integer;o.samples.validity=cast(ResizeValidity)q["missing"].integer;o.border=cast(FilterBorder)q["border"].integer;
    o.footprintX=number(q["fx"]);o.footprintY=number(q["fy"]);double[] fill;foreach(v;q["fill"].array)fill~=number(v);o.outsideValues=fill;
    auto valid=fixture!ubyte(w,h);foreach(y;0..h)foreach(x;0..w)set(valid,0,x,y,cast(ubyte)q["validity"][y*w+x].integer);
    Region2D window;auto a=q["window"].array;if(a.length)window=Region2D(a[0].integer,a[1].integer,a[2].integer,a[3].integer);
    auto r=source.view.tryWarpOwned(plan,o,limits(),window,valid.view);
    if(r.hasError)return JSONValue(["error":JSONValue(to!string(r.error()))]);
    auto owner=r.value();JSONValue[] values;foreach(plane;0..c)foreach(y;0..owner.view.height)foreach(x;0..owner.view.width)values~=JSONValue(cast(double)get(owner.view,plane,x,y));
    return JSONValue(["values":JSONValue(values),"width":JSONValue(owner.view.width),"height":JSONValue(owner.view.height),"ox":JSONValue(plan.grid.originX),"oy":JSONValue(plan.grid.originY)]);
}
private void benchmark()
{
    import core.time : MonoTime;import core.memory : GC;import std.algorithm : sort;
    JSONValue[] records;
    auto source=fixture!float(256,192,3);const roi=Region2D(0,0,256,192);
    WarpRequest request;request.source=roi;request.grid=WarpGrid(256,192);
    request.forward.matrix=[1.,.04,.3,-.05,1.,-.2,.0001,-.0002,1.];
    foreach(kind;["orient","nearest","bilinear","bicubic","lanczos3"])
    foreach(oneShot;[false,true])
    {
        WarpOptions options;options.filter=kind=="nearest"?ResizeFilter.nearest:kind=="bilinear"?ResizeFilter.bilinear:kind=="bicubic"?ResizeFilter.bicubic:ResizeFilter.lanczos3;options.border=FilterBorder.replicate;
        WarpPlan plan;const preparation=MonoTime.currTime;enforce(request.tryPrepareWarp(plan).hasValue);
        const preparationNs=(MonoTime.currTime-preparation).total!"nsecs";
        WarpWorkspace workspace;double[] times;double checksum=0;size_t allocated;
        foreach(round;0..8)
        {
            const before=GC.stats.allocatedInCurrentThread;const start=MonoTime.currTime;
            auto result=kind=="orient"?source.view.tryOrientOwned(roi,ImageOrientation.clockwise90,limits()):
                oneShot?source.view.tryWarpOwned(plan,options,limits()):source.view.tryWarpOwned(plan,options,limits(),workspace);
            enforce(result.hasValue);auto output=result.value();
            const elapsed=(MonoTime.currTime-start).total!"nsecs"/1e6;
            const used=GC.stats.allocatedInCurrentThread-before;
            if(round>=3){times~=elapsed;allocated+=used;}
            foreach(c;0..output.view.planeCount)foreach(y;0..output.view.height)foreach(x;0..output.view.width)checksum+=get(output.view,c,x,y);
        }
        JSONValue r;r["kind"]=JSONValue(kind);r["one_shot"]=JSONValue(oneShot);r["rounds_ms"]=JSONValue(times);times.sort;r["median_ms"]=JSONValue(times[2]);
        r["preparation_ns"]=JSONValue(preparationNs);r["gc_bytes_per_round"]=JSONValue(allocated/5);r["workspace_bytes"]=JSONValue(workspace.payloadBytes);r["result_bytes"]=JSONValue(256*192*3*4);r["checksum"]=JSONValue(checksum);records~=r;
    }
    writeln(JSONValue(records));
}
void main(string[] args)
{
    if(args.length==2&&args[1]=="--benchmark"){benchmark();return;}
    if(args.length==2)
    {
        JSONValue[] output;foreach(q;parseJSON(readText(args[1])).array)
        {switch(q["type"].str){case "u8":output~=run!ubyte(q);break;case "u16":output~=run!ushort(q);break;case "f32":output~=run!float(q);break;case "f64":output~=run!double(q);break;default:enforce(false);}}
        writeln(JSONValue(output));return;
    }
    static foreach(T;AliasSeq!(ubyte,ushort,float,double))laws!T();edgeCases();writeln("TRANSFORM_CONSUMER=PASS");
}

