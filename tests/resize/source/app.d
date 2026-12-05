module app;
import imagery.resize;
import imagery.raster_ops : ImageOperationLimits, RasterImageError, tryResizeNearestOwned;
import raster : RasterView, RasterLease, OwnedByteResource, PlaneByteLayout, Region2D,
    tryAdoptMallocResource, tryImportOwnedRaster;
import std.exception : enforce;
import std.stdio : writeln;
import std.json : JSONValue,JSONType,parseJSON;
import std.file : readText;
import std.conv : to;
import std.meta : AliasSeq;
import std.math : abs;
import core.stdc.stdlib : malloc,free;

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

private void basic(T)() @safe
{
    auto image=fixture!T(9,7,3);
    foreach(mode;[ResizePixels.numeric,ResizePixels.srgbRgb,ResizePixels.linearRgb])
    foreach(filter;[ResizeFilter.nearest,ResizeFilter.bilinear,ResizeFilter.area,ResizeFilter.bicubic,ResizeFilter.lanczos3])
    {
        const roi=Region2D(1,1,7,5);
        auto status=image.view.tryResizeOwned(roi,4,3,filter,ResizeOptions(mode),limits());enforce(status.hasValue);
        auto output=status.value();enforce(output.view.width==4&&output.view.height==3);
        ResizePlan plan;
        auto request=ResizePlanRequest(7,5,4,3,filter,true,1_000_000,2_000_000);
        enforce(request.tryPrepareResize(plan).hasValue);ResizeWorkspace workspace;
        foreach(y;0..3)
        {
            auto partStatus=image.view.tryResizeOwned(roi,plan,ResizeOptions(mode),limits(),workspace,Region2D(0,y,4,1));
            enforce(partStatus.hasValue);auto part=partStatus.value();
            foreach(c;0..3)foreach(x;0..4)enforce(get(part.view,c,x,0)==get(output.view,c,x,y));
        }
        foreach(y;0..3)foreach(x;0..4)
        {
            auto partStatus=image.view.tryResizeOwned(roi,plan,ResizeOptions(mode),limits(),workspace,Region2D(x,y,1,1));
            enforce(partStatus.hasValue);auto part=partStatus.value();
            foreach(c;0..3)enforce(get(part.view,c,0,0)==get(output.view,c,x,y),T.stringof~" filter="~to!string(filter)~" channel="~to!string(c)~" x="~to!string(x)~" y="~to!string(y)~" part="~to!string(get(part.view,c,0,0))~" full="~to!string(get(output.view,c,x,y)));
        }
        foreach(interleaved;[false,true])foreach(rx;[false,true])foreach(ry;[false,true])
        {
            auto variant=fixture!T(9,7,3,interleaved,rx,ry);
            auto sameStatus=variant.view.tryResizeOwned(roi,plan,ResizeOptions(mode),limits(),workspace);
            enforce(sameStatus.hasValue);auto same=sameStatus.value();
            foreach(c;0..3)foreach(y;0..3)foreach(x;0..4)enforce(get(same.view,c,x,y)==get(output.view,c,x,y));
        }
    }
    auto request=ThumbnailRequest(5,5);ThumbnailGeometry geometry;
    request.fit=ThumbnailFit.pad;
    auto thumb=image.view.tryThumbnailOwned(Region2D(0,0,9,7),request,ResizeOptions.init,limits(),geometry);
    enforce(thumb.hasValue);auto thumbnail=thumb.value();
    enforce(thumbnail.view.width==5&&thumbnail.view.height==5&&geometry.content.height==4);
    RasterLease!T retained;
    OverviewSize[2] grids=[OverviewSize(5,3),OverviewSize(3,1)];size_t delivered;
    auto generated=image.view.tryGenerateOverviews(Region2D(0,0,9,7),grids[],ResizeFilter.area,
        ResizeOptions.init,limits(),(size_t index,RasterLease!T level) @safe {
            auto directStatus=image.view.tryResizeOwned(Region2D(0,0,9,7),grids[index].width,grids[index].height,ResizeFilter.area,ResizeOptions.init,limits());
            enforce(directStatus.hasValue);auto direct=directStatus.value();
            foreach(c;0..3)foreach(y;0..grids[index].height)foreach(x;0..grids[index].width)
                enforce(get(level.view,c,x,y)==get(direct.view,c,x,y));
            if(index==1)retained=level;return true;},delivered);
    enforce(generated.hasValue&&delivered==2&&retained.view.width==3);
    image=RasterLease!T.init;enforce(retained.view.height==1);
}

private void alpha() @safe
{
    auto source=fixture!ubyte(3,1,4);
    foreach(c;0..3){set(source,c,0,0,cast(ubyte)0);set(source,c,1,0,cast(ubyte)255);set(source,c,2,0,cast(ubyte)0);}
    foreach(x;0..3)set(source,3,x,0,cast(ubyte)255);
    auto options=ResizeOptions(ResizePixels.srgbRgba);
    foreach(a;[cast(ubyte)255,cast(ubyte)128])
    {
        set(source,3,1,0,a);
        auto status=source.view.tryResizeOwned(Region2D(0,0,3,1),2,1,ResizeFilter.area,options,limits());
        enforce(status.hasValue);auto output=status.value();
        foreach(x;0..2)foreach(c;0..4)
            enforce(get(output.view,c,x,0)==(c==3?(a==255?255:213):(a==255?156:124)));
    }
}

private void failureContracts() @safe
{
    const roi=Region2D(0,0,3,1);auto image=fixture!double(3,1);
    ResizePlan plan;auto req=ResizePlanRequest(3,1,2,1,ResizeFilter.area,true,4096,8192);
    enforce(req.tryPrepareResize(plan).hasValue);const bytes=plan.payloadBytes;
    auto saved=plan;req.maxPlanBytes=bytes-1;
    enforce(req.tryPrepareResize(plan).error()==RasterImageError.budgetExceeded&&plan.payloadBytes==bytes);
    req.maxPlanBytes=bytes;req.maxWorkBytes=bytes*2-1;
    enforce(req.tryPrepareResize(plan).error()==RasterImageError.budgetExceeded);
    req.maxWorkBytes=bytes*2;req.cancelled=() @safe{return true;};
    enforce(req.tryPrepareResize(plan).error()==RasterImageError.cancelled&&plan.width==saved.width);
    req.cancelled=() @safe{throw new Exception("cancel query");};
    bool caught=false;try{cast(void)req.tryPrepareResize(plan);}catch(Exception e){caught=true;}enforce(caught);
    ResizeWorkspace work;
    auto initPlan=ResizePlan.init;
    enforce(image.view.tryResizeOwned(roi,initPlan,ResizeOptions.init,limits(),work).error()==RasterImageError.invalidParameter);
    auto good=image.view.tryResizeOwned(roi,plan,ResizeOptions.init,limits(),work);enforce(good.hasValue);
    const scratch=work.payloadBytes;enforce(scratch>0);
    auto low=limits();low.maxWorkBytes=scratch-1;
    enforce(image.view.tryResizeOwned(roi,plan,ResizeOptions.init,low,work).error()==RasterImageError.budgetExceeded);
    auto nearest=ResizePlanRequest(3,1,2,1,ResizeFilter.nearest,true,4096,8192);ResizePlan nearPlan;
    enforce(nearest.tryPrepareResize(nearPlan).hasValue);
    enforce(image.view.tryResizeOwned(roi,nearPlan,ResizeOptions.init,low,work).error()==RasterImageError.budgetExceeded);
    low=limits();low.maxResultBytes=15;
    enforce(image.view.tryResizeOwned(roi,plan,ResizeOptions.init,low,work).error()==RasterImageError.budgetExceeded);
    low=limits();low.cancelled=() @safe{return true;};
    enforce(image.view.tryResizeOwned(roi,plan,ResizeOptions.init,low,work).error()==RasterImageError.cancelled);
    set(image,0,0,0,double.nan);set(image,0,2,0,-0.0);
    auto raw=image.view.tryResizeOwned(roi,3,1,ResizeFilter.nearest,ResizeOptions.init,limits());enforce(raw.hasValue);
    auto rawOwner=raw.value();import std.math : isNaN,signbit;
    enforce(isNaN(get(rawOwner.view,0,0,0))&&signbit(get(rawOwner.view,0,2,0)));
    enforce(image.view.tryResizeOwned(roi,2,1,ResizeFilter.area,ResizeOptions.init,limits()).error()==RasterImageError.invalidSample);
    auto mask=fixture!ubyte(3,1);foreach(x;0..3)set(mask,0,x,0,cast(ubyte)1);
    set(mask,0,0,0,cast(ubyte)0);
    auto exclude=ResizeOptions(ResizePixels.numeric,ResizeValidity.exclude);
    auto missing=image.view.tryResizeOwned(roi,2,1,ResizeFilter.area,exclude,limits(),true,mask.view);enforce(missing.hasValue);
    foreach(x;0..3)set(mask,0,x,0,cast(ubyte)0);
    enforce(image.view.tryResizeOwned(roi,2,1,ResizeFilter.area,exclude,limits(),true,mask.view).error()==RasterImageError.invalidSample);
    enforce(image.view.tryResizeOwned(roi,2,1,ResizeFilter.bicubic,exclude,limits()).error()==RasterImageError.invalidParameter);
    // Zero-weight unavailable and NaN neighbors must not create dependencies.
    foreach(x;0..3)set(mask,0,x,0,cast(ubyte)(x==1));
    auto one=image.view.tryResizeOwned(roi,1,1,ResizeFilter.bilinear,ResizeOptions.init,limits(),false,mask.view);enforce(one.hasValue);
    foreach(x;0..3)set(image,0,x,0,double.max);
    auto huge=image.view.tryResizeOwned(roi,2,1,ResizeFilter.lanczos3,ResizeOptions.init,limits());enforce(huge.hasValue);
    auto hugeOwner=huge.value();enforce(get(hugeOwner.view,0,0,0)==double.max);
    set(image,0,0,0,-double.max);set(image,0,1,0,0);set(image,0,2,0,double.max);
    auto balanced=image.view.tryResizeOwned(roi,1,1,ResizeFilter.area,ResizeOptions.init,limits());enforce(balanced.hasValue);
    auto balancedOwner=balanced.value();enforce(get(balancedOwner.view,0,0,0)==0);
    // Extracted owner survives source and result release and copying/moving.
    auto retained=good.value();auto copy=retained;import std.algorithm.mutation : move;
    auto transferred=move(copy);good=typeof(good).init;retained=RasterLease!double.init;image=RasterLease!double.init;
    enforce(transferred.view.width==2&&get(transferred.view,0,0,0)>=0);
}
private void thumbnailContracts() @safe
{
    auto source=fixture!ubyte(7,3,4);const roi=Region2D(0,0,7,3);
    auto options=ResizeOptions(ResizePixels.srgbRgba);ThumbnailRequest request=ThumbnailRequest(5,5);
    request.fit=ThumbnailFit.pad;double[4] bg=[255,17,99,0];request.background=bg[];
    foreach(anchor;[ResizeAnchor.start,ResizeAnchor.center,ResizeAnchor.end])
    {
        request.vertical=anchor;ThumbnailGeometry g;
        auto status=source.view.tryThumbnailOwned(roi,request,options,limits(),g);enforce(status.hasValue);auto output=status.value();
        enforce(g.content.height==2&&g.width==5&&g.height==5);
        foreach(y;0..5)if(y<g.content.y||y>=g.content.y+g.content.height)
            foreach(c;0..4)foreach(x;0..5)enforce(get(output.view,c,x,y)==0);
    }
    ThumbnailGeometry g;enforce(roi.tryThumbnailGeometry(request,g).hasValue);const before=g;
    request.width=0;enforce(roi.tryThumbnailGeometry(request,g).hasError&&g==before);
    enforce(source.view.tryThumbnailOwned(roi,request,options,limits(),g).hasError&&g==before);
    request.width=5;request.fit=ThumbnailFit.cover;
    enforce(roi.tryThumbnailGeometry(request,g).hasError&&g==before);
    request.allowUpscale=true;
    foreach(anchor;[ResizeAnchor.start,ResizeAnchor.center,ResizeAnchor.end])
    {
        request.horizontal=anchor;auto status=source.view.tryThumbnailOwned(roi,request,options,limits(),g);
        enforce(status.hasValue&&g.resizedWidth==12&&g.resizedHeight==5&&g.width==5);
        ResizePlan plan;enforce(ResizePlanRequest(7,3,12,5,request.filter,true,10000,20000).tryPrepareResize(plan).hasValue);
        ResizeWorkspace workspace;auto full=source.view.tryResizeOwned(roi,plan,options,limits(),workspace);enforce(full.hasValue);
        auto crop=status.value();auto frame=full.value();
        foreach(c;0..4)foreach(y;0..5)foreach(x;0..5)enforce(get(crop.view,c,x,y)==get(frame.view,c,g.targetWindow.x+x,y));
    }
}
private void overviewContracts() @safe
{
    auto source=fixture!ubyte(9,7);const roi=Region2D(0,0,9,7);
    OverviewSize[2] grids=[OverviewSize(5,3),OverviewSize(3,1)];size_t delivered=999;RasterLease!ubyte first;
    auto cap=limits();cap.maxResultBytes=17;
    bool delegate(size_t,RasterLease!ubyte) @safe count=(size_t i,RasterLease!ubyte level) @safe{enforce(false);return true;};
    enforce(source.view.tryGenerateOverviews(roi,grids[],ResizeFilter.area,ResizeOptions.init,cap,count,delivered).error()==RasterImageError.budgetExceeded&&delivered==0);
    // A cancellation query is also a user callback: freeze before it can
    // change the grids between aggregate admission and level rendering.
    grids=[OverviewSize(1,1),OverviewSize(1,1)];cap=limits();cap.maxResultBytes=3;bool changed=false;
    cap.cancelled=() @safe {
        if(!changed){grids=[OverviewSize(2,1),OverviewSize(2,1)];changed=true;}return false;
    };
    auto frozen=source.view.tryGenerateOverviews(roi,grids[],ResizeFilter.area,ResizeOptions.init,cap,
        (size_t i,RasterLease!ubyte level) @safe {enforce(level.view.width==1&&level.view.height==1,"Cancellation changed frozen overview grid");return true;},delivered);
    enforce(frozen.hasValue&&changed&&delivered==2);
    grids=[OverviewSize(5,3),OverviewSize(3,1)];
    // Freeze grid admission before the sink may mutate the caller's request list.
    auto status=source.view.tryGenerateOverviews(roi,grids[],ResizeFilter.area,ResizeOptions.init,limits(),
        (size_t i,RasterLease!ubyte level) @safe {
            if(i==0){first=level;grids[1]=OverviewSize(size_t.max,0);}
            else {enforce(level.view.width==3&&level.view.height==1);return false;}return true;
        },delivered);
    enforce(status.error()==RasterImageError.cancelled&&delivered==2&&first.view.width==5);
    grids=[OverviewSize(5,3),OverviewSize(3,1)];bool caught=false;
    try{cast(void)source.view.tryGenerateOverviews(roi,grids[],ResizeFilter.area,ResizeOptions.init,limits(),
        (size_t i,RasterLease!ubyte level) @safe {first=level;throw new Exception("sink");return false;},delivered);}
    catch(Exception e){caught=true;}
    enforce(caught&&delivered==1&&get(first.view,0,0,0)>0);
    bool stop=false;cap=limits();cap.cancelled=() @safe{return stop;};
    status=source.view.tryGenerateOverviews(roi,grids[],ResizeFilter.area,ResizeOptions.init,cap,
        (size_t i,RasterLease!ubyte level) @safe {first=level;stop=true;return true;},delivered);
    enforce(status.error()==RasterImageError.cancelled&&delivered==1);
    source=RasterLease!ubyte.init;enforce(first.view.height==3&&get(first.view,0,0,0)>0);
}

private void rowWorkspaceContracts() @safe
{
    foreach(channels;[1,2,3,4,5])
    {
        auto source=fixture!float(3,2,channels);ResizePlan plan;ResizeWorkspace workspace;
        enforce(ResizePlanRequest(3,2,31,9,ResizeFilter.lanczos3,true,65536,131072).tryPrepareResize(plan).hasValue);
        foreach(value;[.25f,.75f])
        {
            foreach(c;0..channels)foreach(y;0..2)foreach(x;0..3)set(source,c,x,y,value);
            auto status=source.view.tryResizeOwned(Region2D(0,0,3,2),plan,ResizeOptions.init,limits(),workspace);
            enforce(status.hasValue);auto output=status.value();
            foreach(c;0..channels)foreach(y;0..9)foreach(x;0..31)enforce(abs(get(output.view,c,x,y)-value)<1e-6);
            foreach(x;0..31)
            {
                auto partStatus=source.view.tryResizeOwned(Region2D(0,0,3,2),plan,ResizeOptions.init,limits(),workspace,Region2D(x,4,1,1));
                enforce(partStatus.hasValue);auto part=partStatus.value();
                foreach(c;0..channels)enforce(get(part.view,c,0,0)==get(output.view,c,x,4));
            }
        }
        auto cap=limits();cap.maxWorkBytes=workspace.payloadBytes-1;
        enforce(source.view.tryResizeOwned(Region2D(0,0,3,2),plan,ResizeOptions.init,cap,workspace).error()==RasterImageError.budgetExceeded);
    }
    auto sparse=fixture!float(3,1);
    set(sparse,0,0,0,float.nan);set(sparse,0,1,0,.5f);set(sparse,0,2,0,float.nan);
    ResizePlan identity;ResizeWorkspace workspace;
    enforce(ResizePlanRequest(3,1,3,1,ResizeFilter.lanczos3,true,4096,8192).tryPrepareResize(identity).hasValue);
    auto selected=sparse.view.tryResizeOwned(Region2D(0,0,3,1),identity,ResizeOptions.init,limits(),workspace,Region2D(1,0,1,1));
    enforce(selected.hasValue);auto owner=selected.value();enforce(get(owner.view,0,0,0)==.5f);
    enforce(sparse.view.tryResizeOwned(Region2D(0,0,3,1),identity,ResizeOptions.init,limits(),workspace).error()==RasterImageError.invalidSample);
    writeln("RESIZE_ROW_WORKSPACE=PASS");
}

private JSONValue benchmark(T)(string name,size_t w,size_t h,size_t tw,size_t th,size_t channels,ResizePixels mode) @safe
{
    import core.time : MonoTime;import core.memory : GC;import std.algorithm : sort;
    auto image=fixture!T(w,h,channels);auto cap=ImageOperationLimits(256_000_000,256_000_000);
    if(mode==ResizePixels.linearPremultipliedRgba)
        foreach(y;0..h)foreach(x;0..w)foreach(c;0..3)
            set(image,c,x,y,cast(T)(cast(double)get(image.view,c,x,y)*get(image.view,3,x,y)));
    const roi=Region2D(0,0,w,h);auto options=ResizeOptions(mode);ResizePlan plan;ResizeWorkspace workspace;
    auto req=ResizePlanRequest(w,h,tw,th,ResizeFilter.lanczos3,true,128_000_000,256_000_000);
    auto start=MonoTime.currTime;enforce(req.tryPrepareResize(plan).hasValue);
    const prep=(MonoTime.currTime-start).total!"nsecs"/1e6;
    double[] prepared,once;size_t allocated;double checksum=0;
    foreach(round;0..10)
    {
        const before=GC.stats.allocatedInCurrentThread;start=MonoTime.currTime;
        auto status=image.view.tryResizeOwned(roi,plan,options,cap,workspace);enforce(status.hasValue);auto output=status.value();
        const elapsed=(MonoTime.currTime-start).total!"nsecs"/1e6;
        if(round>=3){prepared~=elapsed;allocated+=GC.stats.allocatedInCurrentThread-before;}
        checksum+=get(output.view,0,tw/2,th/2);
    }
    foreach(round;0..7)
    {
        start=MonoTime.currTime;
        auto status=image.view.tryResizeOwned(roi,tw,th,ResizeFilter.lanczos3,options,cap);enforce(status.hasValue);auto output=status.value();
        const elapsed=(MonoTime.currTime-start).total!"nsecs"/1e6;if(round>=2)once~=elapsed;
        checksum+=get(output.view,0,tw/2,th/2);
    }
    JSONValue r;
    r["prepared_rounds_ms"]=JSONValue(prepared);r["one_shot_rounds_ms"]=JSONValue(once);
    prepared.sort;once.sort;
    r["name"]=JSONValue(name);r["source"]=JSONValue([w,h,channels]);r["target"]=JSONValue([tw,th]);
    r["prepare_ms"]=JSONValue(prep);r["prepared_median_ms"]=JSONValue(prepared[prepared.length/2]);
    r["one_shot_median_ms"]=JSONValue(once[once.length/2]);r["plan_bytes"]=JSONValue(plan.payloadBytes);
    r["workspace_bytes"]=JSONValue(workspace.payloadBytes);r["result_bytes"]=JSONValue(tw*th*channels*T.sizeof);
    r["gc_bytes_per_prepared"]=JSONValue(allocated/7);r["checksum"]=JSONValue(checksum);return r;
}
private void benchmarks() @safe
{
    JSONValue[] r;
    r~=benchmark!float("scalar-f32-down",1024,768,256,192,1,ResizePixels.numeric);
    r~=benchmark!float("scalar-f32-up",256,192,768,576,1,ResizePixels.numeric);
    r~=benchmark!ubyte("numeric-rgba8-down",1024,768,256,192,4,ResizePixels.numeric);
    r~=benchmark!ubyte("srgb-rgba8-down",1024,768,256,192,4,ResizePixels.srgbRgba);
    r~=benchmark!float("linear-premultiplied-rgba32-down",1024,768,256,192,4,ResizePixels.linearPremultipliedRgba);
    writeln(JSONValue(r).toString);
}

private double number(JSONValue v) @safe
{return v.type==JSONType.integer?cast(double)v.integer:v.type==JSONType.uinteger?cast(double)v.uinteger:v.floating;}
private JSONValue runJson(T)(JSONValue q) @system
{
    const w=cast(size_t)q["w"].integer,h=cast(size_t)q["h"].integer,c=cast(size_t)q["c"].integer;
    auto source=fixture!T(w,h,c,q["layout"].integer==0,q["layout"].integer==2,q["layout"].integer==3);
    foreach(p;0..c)foreach(y;0..h)foreach(x;0..w)
        set(source,p,x,y,cast(T)number(q["values"].array[(p*h+y)*w+x]));
    RasterLease!ubyte mask;
    if("mask" in q)
    {
        mask=fixture!ubyte(w,h);
        foreach(y;0..h)foreach(x;0..w)set(mask,0,x,y,cast(ubyte)q["mask"].array[y*w+x].integer);
    }
    auto rr=q["roi"].array;
    const roi=Region2D(cast(size_t)rr[0].integer,cast(size_t)rr[1].integer,cast(size_t)rr[2].integer,cast(size_t)rr[3].integer);
    auto options=ResizeOptions(cast(ResizePixels)q["pixels"].integer,cast(ResizeValidity)q["validity"].integer);
    if("clip" in q){options.clipping=ResizeClip.explicitRange;options.minimum=number(q["clip"].array[0]);options.maximum=number(q["clip"].array[1]);}
    auto result=source.view.tryResizeOwned(roi,cast(size_t)q["tw"].integer,cast(size_t)q["th"].integer,
        cast(ResizeFilter)q["filter"].integer,options,limits(),q["aa"].boolean,mask.view);
    JSONValue outp;
    if(result.hasError){outp["error"]=JSONValue(to!string(result.error()));return outp;}
    auto owner=result.value();double[] values;
    foreach(p;0..c)foreach(y;0..owner.view.height)foreach(x;0..owner.view.width)values~=get(owner.view,p,x,y);
    outp["values"]=JSONValue(values);return outp;
}
private void jsonFile(string file) @system
{
    JSONValue[] output;
    foreach(q;parseJSON(readText(file)).array)
    {
        switch(q["type"].str)
        {
            case "u8":output~=runJson!ubyte(q);break;
            case "u16":output~=runJson!ushort(q);break;
            case "f32":output~=runJson!float(q);break;
            case "f64":output~=runJson!double(q);break;
            default:enforce(false);
        }
    }
    writeln(JSONValue(output).toString);
}

void main(string[] args) @system
{
    if(args.length==2&&args[1]=="--benchmark"){benchmarks();return;}
    if(args.length==2){jsonFile(args[1]);return;}
    static foreach(T;AliasSeq!(ubyte,ushort,float,double))basic!T();
    failureContracts();thumbnailContracts();overviewContracts();rowWorkspaceContracts();
    alpha();writeln("RESIZE_CONSUMER=PASS");
}
