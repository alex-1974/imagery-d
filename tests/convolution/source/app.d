module app;
import imagery.convolution;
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

// Test-only conversion between local equal-sized POD values; no borrow escapes.
private ulong rawBits(double value) @trusted
{import core.stdc.string : memcpy;ulong bits;memcpy(&bits,&value,8);return bits;}
private double fromBits(ulong bits) @trusted
{import core.stdc.string : memcpy;double value;memcpy(&value,&bits,8);return value;}
private bool same(T)(T a,T b) @safe
{static if(is(T==float)||is(T==double)){import std.math : isNaN;return a==b||(isNaN(a)&&isNaN(b));}else return a==b;}
private void basic(T)() @safe
{
    auto source=fixture!T(9,7,4);bool[4] affected=[true,true,true,false];
    const roi=Region2D(1,1,5,4);double[6] values=[1,-2,3,0,4,-1];
    foreach(border;[FilterBorder.replicate,FilterBorder.reflect,FilterBorder.mirror,FilterBorder.wrap,FilterBorder.constant])
    foreach(op;[KernelOperation.correlation,KernelOperation.convolution])
    {
        auto kernel=ConvolutionKernel(2,3,values[]);kernel.operation=op;kernel.anchorX=0;kernel.anchorY=2;
        SpatialFilterOptions options;options.border=border;double[4] outside=[7,11,13,17];options.borderValues=outside[];
        auto status=source.view.tryConvolveOwned(Region2D(0,0,9,7),affected[],kernel,options,limits());enforce(status.hasValue);auto full=status.value();
        ConvolutionPlan plan;enforce(kernel.tryPrepareConvolution(FilterPlanLimits(4096,8192),plan).hasValue);ConvolutionWorkspace workspace;
        auto partStatus=source.view.tryConvolveOwned(roi,affected[],plan,options,limits(),workspace);enforce(partStatus.hasValue);auto part=partStatus.value();
        foreach(c;0..4)foreach(y;0..roi.height)foreach(x;0..roi.width)enforce(same(get(part.view,c,x,y),get(full.view,c,roi.x+x,roi.y+y)));
        foreach(interleaved;[false,true])foreach(rx;[false,true])foreach(ry;[false,true])
        {
            auto variant=fixture!T(9,7,4,interleaved,rx,ry);
            auto mapped=variant.view.tryConvolveOwned(roi,affected[],plan,options,limits(),workspace);enforce(mapped.hasValue);auto owner=mapped.value();
            foreach(c;0..4)foreach(y;0..roi.height)foreach(x;0..roi.width)enforce(same(get(owner.view,c,x,y),get(part.view,c,x,y)));
        }
        double[3] horizontal=[1,3,2];double[2] vertical=[1,2];double[6] matrix=[1,3,2,2,6,4];
        auto direct=ConvolutionKernel(3,2,matrix[]);direct.normalization=KernelNormalization.sum;direct.operation=op;
        auto separable=SeparableKernel(horizontal[],vertical[]);separable.normalization=KernelNormalization.sum;separable.operation=op;
        auto a=source.view.tryConvolveOwned(roi,affected[],direct,options,limits());auto b=source.view.tryConvolveOwned(roi,affected[],separable,options,limits());
        enforce(a.hasValue&&b.hasValue);auto av=a.value();auto bv=b.value();
        foreach(c;0..4)foreach(y;0..roi.height)foreach(x;0..roi.width)
        {
            const delta=abs(cast(double)get(av.view,c,x,y)-get(bv.view,c,x,y));
            static if(is(T==ubyte)||is(T==ushort))enforce(delta<=1);else static if(is(T==double))enforce(delta<1e-12);else enforce(delta<2e-6);
        }
        UnsharpOptions sharp;sharp.amount=1.5;sharp.threshold=maximumValue!T*.01;
        auto sharpened=source.view.tryUnsharpMaskOwned(Region2D(0,0,9,7),affected[],UnsharpKernel(1,2),sharp,options,limits());enforce(sharpened.hasValue);auto image=sharpened.value();
        auto cropStatus=source.view.tryUnsharpMaskOwned(roi,affected[],UnsharpKernel(1,2),sharp,options,limits());enforce(cropStatus.hasValue);auto crop=cropStatus.value();
        foreach(c;0..4)foreach(y;0..roi.height)foreach(x;0..roi.width)enforce(same(get(crop.view,c,x,y),get(image.view,c,roi.x+x,roi.y+y)));
        foreach(x;0..9)foreach(y;0..7)enforce(same(get(image.view,3,x,y),get(source.view,3,x,y)));
    }
    // Nonconstant luminance: full-view halo, channel mapping, strides, auxiliary bits.
    foreach(transfer;[UnsharpTransfer.linear,UnsharpTransfer.srgb])
    {
        UnsharpOptions sharp;sharp.mode=UnsharpMode.luminance;sharp.units=UnsharpThresholdUnits.normalized;
        sharp.transfer=transfer;sharp.red=2;sharp.green=0;sharp.blue=1;sharp.amount=1.7;
        auto wholeStatus=source.view.tryUnsharpMaskOwned(Region2D(0,0,9,7),affected[],UnsharpKernel(.8,2),sharp,SpatialFilterOptions.init,limits());
        enforce(wholeStatus.hasValue);auto whole=wholeStatus.value();
        foreach(interleaved;[false,true])foreach(rx;[false,true])foreach(ry;[false,true])
        {
            auto variant=fixture!T(9,7,4,interleaved,rx,ry);
            auto partStatus=variant.view.tryUnsharpMaskOwned(roi,affected[],UnsharpKernel(.8,2),sharp,SpatialFilterOptions.init,limits());
            enforce(partStatus.hasValue);auto part=partStatus.value();
            foreach(c;0..4)foreach(y;0..roi.height)foreach(x;0..roi.width)
                enforce(same(get(part.view,c,x,y),get(whole.view,c,roi.x+x,roi.y+y)));
        }
        foreach(y;0..7)foreach(x;0..9)enforce(same(get(whole.view,3,x,y),get(source.view,3,x,y)));
    }
    UnsharpOptions zero;zero.amount=0;auto cap=ImageOperationLimits(10000,0);
    auto identity=source.view.tryUnsharpMaskOwned(roi,affected[],UnsharpKernel(1,3),zero,SpatialFilterOptions.init,cap);enforce(identity.hasValue);auto copy=identity.value();
    foreach(c;0..4)foreach(y;0..roi.height)foreach(x;0..roi.width)enforce(same(get(copy.view,c,x,y),get(source.view,c,roi.x+x,roi.y+y)));
    // Constant neighborhoods survive normalized Gaussian arithmetic and transfer round trips.
    foreach(c;0..4)foreach(y;0..7)foreach(x;0..9)set(source,c,x,y,cast(T)(maximumValue!T*(c+1)/8));
    foreach(mode;[UnsharpMode.channels,UnsharpMode.luminance])
    {
        UnsharpOptions sharp;sharp.mode=mode;sharp.units=UnsharpThresholdUnits.normalized;sharp.transfer=UnsharpTransfer.srgb;
        auto status=source.view.tryUnsharpMaskOwned(roi,affected[],UnsharpKernel(1,3),sharp,SpatialFilterOptions.init,limits());enforce(status.hasValue);auto image=status.value();
        foreach(c;0..4)foreach(y;0..roi.height)foreach(x;0..roi.width)enforce(same(get(image.view,c,x,y),get(source.view,c,roi.x+x,roi.y+y)));
    }
}
private double maximumValue(T)() @safe pure nothrow @nogc
{static if(is(T==ubyte)||is(T==ushort))return T.max;else return 1;}
private void sparseAndFailure() @safe
{
    auto source=fixture!float(3,1);set(source,0,0,0,2.0f);set(source,0,1,0,float.nan);set(source,0,2,0,4.0f);
    auto selection=fixture!ubyte(3,1),validity=fixture!ubyte(3,1);
    foreach(x;0..3){set(selection,0,x,0,cast(ubyte)(x==1?255:0));set(validity,0,x,0,cast(ubyte)(x==1?0:1));}
    double[3] coefficients=[1,0,1];bool[1] affected=[true];auto kernel=ConvolutionKernel(3,1,coefficients[]);
    auto status=source.view.tryConvolveOwned(Region2D(0,0,3,1),affected[],kernel,SpatialFilterOptions.init,limits(),selection.view,validity.view);
    enforce(status.hasValue);auto owner=status.value();enforce(get(owner.view,0,1,0)==6);
    set(selection,0,1,0,cast(ubyte)128);
    enforce(source.view.tryConvolveOwned(Region2D(0,0,3,1),affected[],kernel,SpatialFilterOptions.init,limits(),selection.view,validity.view).error()==RasterImageError.invalidSample);
    foreach(x;0..3)set(selection,0,x,0,cast(ubyte)0);
    auto noEdit=source.view.tryConvolveOwned(Region2D(0,0,3,1),affected[],kernel,SpatialFilterOptions.init,limits(),selection.view,validity.view);enforce(noEdit.hasValue);
    // All-zero supports impose no sample/validity dependencies, including a zero vertical axis.
    double[1] noWeight=[0],oneWeight=[1];bool[1] zeroFlags=[true];
    SpatialFilterOptions bias;bias.bias=3;
    auto zeros=source.view.tryConvolveOwned(Region2D(0,0,3,1),zeroFlags[],ConvolutionKernel(1,1,noWeight[]),bias,limits(),RasterView!ubyte.init,validity.view);
    auto zeroAxis=source.view.tryConvolveOwned(Region2D(0,0,3,1),zeroFlags[],SeparableKernel(oneWeight[],noWeight[]),bias,limits(),RasterView!ubyte.init,validity.view);
    enforce(zeros.hasValue&&zeroAxis.hasValue);auto zeroImage=zeros.value();auto zeroAxisImage=zeroAxis.value();
    foreach(x;0..3)enforce(get(zeroImage.view,0,x,0)==3&&get(zeroAxisImage.view,0,x,0)==3);
    auto sparse=fixture!float(4,3);auto mask=fixture!ubyte(4,3);
    foreach(y;0..3)foreach(x;0..4)set(mask,0,x,y,cast(ubyte)(x!=0||y!=0?255:0));
    set(sparse,0,0,0,float.nan);double[1] hx=[1];double[2] hy=[1,1];auto split=SeparableKernel(hx[],hy[]);split.anchorY=0;
    auto selected=sparse.view.tryConvolveOwned(Region2D(0,0,4,3),affected[],split,SpatialFilterOptions.init,limits(),mask.view);
    enforce(selected.hasValue);auto filtered=selected.value();enforce(get(filtered.view,0,0,1)==get(sparse.view,0,0,1)+get(sparse.view,0,0,2));
    ConvolutionPlan plan;auto pl=FilterPlanLimits(24,48);enforce(kernel.tryPrepareConvolution(pl,plan).hasValue);auto old=plan;
    pl.maxWorkBytes=47;enforce(kernel.tryPrepareConvolution(pl,plan).error()==RasterImageError.budgetExceeded&&plan.payloadBytes==old.payloadBytes);
    pl.maxWorkBytes=48;pl.cancelled=() @safe {coefficients[]=0;return false;};
    enforce(kernel.tryPrepareConvolution(pl,plan).hasValue);
    set(selection,0,1,0,cast(ubyte)255);ConvolutionWorkspace stableWorkspace;
    auto stable=source.view.tryConvolveOwned(Region2D(1,0,1,1),affected[],plan,SpatialFilterOptions.init,limits(),stableWorkspace,selection.view,validity.view);
    enforce(stable.hasValue);auto snapshot=stable.value();enforce(get(snapshot.view,0,0,0)==6);
    UnsharpPlan gaussian;enforce(UnsharpKernel(1,2).tryPrepareUnsharp(FilterPlanLimits(80,199),gaussian).error()==RasterImageError.budgetExceeded);
    enforce(UnsharpKernel(1,2).tryPrepareUnsharp(FilterPlanLimits(80,200),gaussian).hasValue);
    auto cap=limits();cap.cancelled=() @safe{return true;};ConvolutionWorkspace workspace;
    enforce(source.view.tryConvolveOwned(Region2D(0,0,3,1),affected[],plan,SpatialFilterOptions.init,cap,workspace).error()==RasterImageError.cancelled);
    cap.cancelled=() @safe{throw new Exception("cancel");return false;};bool caught=false;
    try{auto r=source.view.tryConvolveOwned(Region2D(0,0,3,1),affected[],plan,SpatialFilterOptions.init,cap,workspace);}
    catch(Exception e){caught=true;}enforce(caught);
}
private void budgetsAndIdentity() @safe
{
    auto source=fixture!double(4,3,4);bool[4] flags=[true,true,true,false];
    const roi=Region2D(0,0,4,3);double[1] weights=[1];auto kernel=ConvolutionKernel(1,1,weights[]);
    ConvolutionPlan plan;enforce(kernel.tryPrepareConvolution(FilterPlanLimits(8,16),plan).hasValue);ConvolutionWorkspace workspace;
    auto first=source.view.tryConvolveOwned(roi,flags[],plan,SpatialFilterOptions.init,limits(),workspace);enforce(first.hasValue);auto retained=first.value();
    auto cap=limits();cap.maxWorkBytes=workspace.payloadBytes-1;
    enforce(source.view.tryConvolveOwned(roi,flags[],plan,SpatialFilterOptions.init,cap,workspace).error()==RasterImageError.budgetExceeded);
    cap=limits();cap.maxResultBytes=4*3*4*8-1;
    enforce(source.view.tryConvolveOwned(roi,flags[],plan,SpatialFilterOptions.init,cap,workspace).error()==RasterImageError.budgetExceeded);
    auto old=plan;kernel.anchorX=1;
    enforce(kernel.tryPrepareConvolution(FilterPlanLimits(4096,8192),plan).error()==RasterImageError.invalidParameter&&plan.payloadBytes==old.payloadBytes);
    kernel.anchorX=0;weights[0]=double.nan;
    enforce(kernel.tryPrepareConvolution(FilterPlanLimits(4096,8192),plan).error()==RasterImageError.invalidParameter);
    double[2] zeroSum=[1,-1];kernel=ConvolutionKernel(2,1,zeroSum[]);kernel.normalization=KernelNormalization.sum;
    enforce(kernel.tryPrepareConvolution(FilterPlanLimits(4096,8192),plan).error()==RasterImageError.invalidParameter);
    UnsharpOptions u;u.amount=0;set(source,0,0,0,fromBits(0xfff8_1234_5678_9abcUL));set(source,1,0,0,-0.0);set(source,3,0,0,double.infinity);
    SpatialFilterOptions f;f.clipping=FilterClip.explicitRange;f.minimum=.2;f.maximum=.8;
    auto identity=source.view.tryUnsharpMaskOwned(roi,flags[],UnsharpKernel(1,3),u,f,ImageOperationLimits(10000,0));enforce(identity.hasValue);auto exact=identity.value();
    import std.math : isNaN,signbit;
    enforce(rawBits(get(exact.view,0,0,0))==0xfff8_1234_5678_9abcUL&&isNaN(get(exact.view,0,0,0))&&signbit(get(exact.view,1,0,0))&&get(exact.view,3,0,0)==double.infinity);
    u.amount=1;u.threshold=double.nan;
    enforce(source.view.tryUnsharpMaskOwned(roi,flags[],UnsharpKernel(1,3),u,SpatialFilterOptions.init,limits()).error()==RasterImageError.invalidParameter);
    auto extreme=fixture!double(3,1);foreach(x;0..3)set(extreme,0,x,0,double.max);bool[1] one=[true];double[2] signedWeights=[2,-1];
    auto signedKernel=ConvolutionKernel(2,1,signedWeights[]);signedKernel.normalization=KernelNormalization.sum;
    auto stable=extreme.view.tryConvolveOwned(Region2D(0,0,3,1),one[],signedKernel,SpatialFilterOptions.init,limits());enforce(stable.hasValue);auto constant=stable.value();enforce(get(constant.view,0,1,0)==double.max);
    signedKernel.normalization=KernelNormalization.none;
    enforce(extreme.view.tryConvolveOwned(Region2D(0,0,3,1),one[],signedKernel,SpatialFilterOptions.init,limits()).error()==RasterImageError.invalidSample);
    // A final cancellation must discard the complete candidate and leave inputs alone.
    size_t queries=0;cap=limits();cap.cancelled=() @safe{++queries;return false;};
    ConvolutionWorkspace cancelWorkspace;
    auto counted=extreme.view.tryConvolveOwned(Region2D(0,0,3,1),one[],old,SpatialFilterOptions.init,cap,cancelWorkspace);
    enforce(counted.hasValue&&queries>1);const finalQuery=queries;queries=0;
    cap.cancelled=() @safe{return ++queries==finalQuery;};
    auto cancelled=extreme.view.tryConvolveOwned(Region2D(0,0,3,1),one[],old,SpatialFilterOptions.init,cap,cancelWorkspace);
    enforce(cancelled.error()==RasterImageError.cancelled&&queries==finalQuery&&get(extreme.view,0,1,0)==double.max);
    source=RasterLease!double.init;first=typeof(first).init;enforce(retained.view.width==4&&get(retained.view,0,0,0)==0);
}

private void benchmark()
{
    import core.time : MonoTime;import std.algorithm : sort;import core.memory : GC;
    auto source=fixture!float(256,192,3);bool[3] affected=[true,false,false];JSONValue[] cases;
    const roi=Region2D(0,0,256,192);
    foreach(kind;["direct","separable","unsharp-channels","unsharp-luminance","direct-explicit","separable-explicit","copy"])
    foreach(n;[3,7,15])
    {
        if(kind=="copy"&&n!=3)continue;
        const separatedMode=kind=="separable"||kind=="separable-explicit";
        const sharpMode=kind=="unsharp-channels"||kind=="unsharp-luminance"||kind=="copy";
        affected=sharpMode?[true,true,true]:[true,false,false];
        double[] axis=new double[n];axis[]=1;double[] matrix=new double[n*n];matrix[]=1;
        auto direct=ConvolutionKernel(n,n,matrix);direct.normalization=KernelNormalization.sum;
        auto separated=SeparableKernel(axis,axis);separated.normalization=KernelNormalization.sum;
        if(kind=="direct-explicit"){matrix[]=1.0/(n*n);direct.normalization=KernelNormalization.none;}
        if(kind=="separable-explicit"){axis[]=1.0/n;separated.normalization=KernelNormalization.none;}
        auto gaussian=UnsharpKernel(1,cast(size_t)(n/2));
        UnsharpOptions u;u.amount=1.5;u.units=UnsharpThresholdUnits.normalized;
        if(kind=="copy")u.amount=0;
        if(kind=="unsharp-luminance"){u.mode=UnsharpMode.luminance;u.transfer=UnsharpTransfer.srgb;}
        ConvolutionPlan plan;UnsharpPlan sharpPlan;auto start=MonoTime.currTime;
        auto prepared=sharpMode?gaussian.tryPrepareUnsharp(FilterPlanLimits(1_000_000,2_000_000),sharpPlan):
            separatedMode?separated.tryPrepareConvolution(FilterPlanLimits(1_000_000,2_000_000),plan):direct.tryPrepareConvolution(FilterPlanLimits(1_000_000,2_000_000),plan);
        enforce(prepared.hasValue);const prep=(MonoTime.currTime-start).total!"nsecs"/1e6;
        ConvolutionWorkspace workspace;
        foreach(oneShot;[false,true])
        {
            double[] times;double checksum=0;size_t allocated;
            foreach(i;0..8)
            {
                const before=GC.stats.allocatedInCurrentThread;start=MonoTime.currTime;
                auto call()
                {
                    if(sharpMode)
                    {
                        if(oneShot)return source.view.tryUnsharpMaskOwned(roi,affected[],gaussian,u,SpatialFilterOptions.init,limits());
                        return source.view.tryUnsharpMaskOwned(roi,affected[],sharpPlan,u,SpatialFilterOptions.init,limits(),workspace);
                    }
                    if(!oneShot)return source.view.tryConvolveOwned(roi,affected[],plan,SpatialFilterOptions.init,limits(),workspace);
                    if(separatedMode)return source.view.tryConvolveOwned(roi,affected[],separated,SpatialFilterOptions.init,limits());
                    return source.view.tryConvolveOwned(roi,affected[],direct,SpatialFilterOptions.init,limits());
                }
                auto status=call();enforce(status.hasValue);auto output=status.value();const ms=(MonoTime.currTime-start).total!"nsecs"/1e6;
                const callAllocated=GC.stats.allocatedInCurrentThread-before;
                if(i>=3){times~=ms;allocated+=callAllocated;}checksum+=get(output.view,0,128,96);
            }
            JSONValue r;r["width"]=JSONValue(256);r["height"]=JSONValue(192);r["channels"]=JSONValue(3);r["kind"]=JSONValue(kind);r["kernel"]=JSONValue(n);r["one_shot"]=JSONValue(oneShot);
            r["rounds_ms"]=JSONValue(times);times.sort;r["median_ms"]=JSONValue(times[2]);r["prepare_ms"]=JSONValue(prep);
            r["workspace_bytes"]=JSONValue(workspace.payloadBytes);r["plan_bytes"]=JSONValue(sharpMode?sharpPlan.payloadBytes:plan.payloadBytes);r["result_bytes"]=JSONValue(256*192*3*4);
            r["gc_bytes_per_round"]=JSONValue(allocated/5);r["checksum"]=JSONValue(checksum);cases~=r;
        }
    }
    writeln(JSONValue(cases).toString);
}

private double number(JSONValue v)
{
    if(v.type==JSONType.string)return v.str=="nan"?double.nan:v.str=="inf"?double.infinity:-double.infinity;
    return v.type==JSONType.integer?cast(double)v.integer:v.type==JSONType.uinteger?cast(double)v.uinteger:v.floating;
}
private double[] numbers(JSONValue q)
{double[] values;foreach(v;q.array)values~=number(v);return values;}
private auto executeQuery(T)(JSONValue q,scope RasterView!T source,scope RasterView!ubyte selection,scope RasterView!ubyte validity)
{
    auto region=q["roi"].array;const roi=Region2D(cast(size_t)region[0].integer,cast(size_t)region[1].integer,cast(size_t)region[2].integer,cast(size_t)region[3].integer);
    bool[] affected;foreach(v;q["affected"].array)affected~=v.boolean;
    SpatialFilterOptions f;f.border=cast(FilterBorder)q["border"].integer;
    auto constants=numbers(q["constant"]);f.borderValues=constants;f.bias=number(q["bias"]);
    if("clip" in q){f.clipping=FilterClip.explicitRange;f.minimum=number(q["clip"].array[0]);f.maximum=number(q["clip"].array[1]);}
    if(q["kind"].str=="conv")
    {
        if(q["split"].boolean)
        {
            auto hx=numbers(q["hx"]),hy=numbers(q["hy"]);auto kernel=SeparableKernel(hx,hy);
            kernel.anchorX=cast(size_t)q["ax"].integer;kernel.anchorY=cast(size_t)q["ay"].integer;
            kernel.operation=cast(KernelOperation)q["op"].integer;kernel.normalization=cast(KernelNormalization)q["norm"].integer;kernel.divisor=number(q["divisor"]);
            return source.tryConvolveOwned(roi,affected,kernel,f,limits(),selection,validity);
        }
        auto weights=numbers(q["weights"]);auto kernel=ConvolutionKernel(cast(size_t)q["kw"].integer,cast(size_t)q["kh"].integer,weights);
        kernel.anchorX=cast(size_t)q["ax"].integer;kernel.anchorY=cast(size_t)q["ay"].integer;
        kernel.operation=cast(KernelOperation)q["op"].integer;kernel.normalization=cast(KernelNormalization)q["norm"].integer;kernel.divisor=number(q["divisor"]);
        return source.tryConvolveOwned(roi,affected,kernel,f,limits(),selection,validity);
    }
    UnsharpOptions u;u.amount=number(q["amount"]);u.threshold=number(q["threshold"]);u.units=cast(UnsharpThresholdUnits)q["units"].integer;
    u.mode=cast(UnsharpMode)q["mode"].integer;u.transfer=cast(UnsharpTransfer)q["transfer"].integer;
    return source.tryUnsharpMaskOwned(roi,affected,UnsharpKernel(number(q["sigma"]),cast(size_t)q["radius"].integer),u,f,limits(),selection,validity);
}
private JSONValue runJson(T)(JSONValue q)
{
    const w=cast(size_t)q["w"].integer,h=cast(size_t)q["h"].integer,c=cast(size_t)q["c"].integer;
    const layout=q["layout"].integer;auto source=fixture!T(w,h,c,layout==0,layout==2,layout==3);
    foreach(p;0..c)foreach(y;0..h)foreach(x;0..w)set(source,p,x,y,cast(T)number(q["values"].array[(p*h+y)*w+x]));
    RasterLease!ubyte selection,validity;
    foreach(key;["selection","validity"])
    {
        if(key in q)
        {
            auto m=fixture!ubyte(w,h);foreach(y;0..h)foreach(x;0..w)set(m,0,x,y,cast(ubyte)q[key].array[y*w+x].integer);
            if(key=="selection")selection=m;else validity=m;
        }
    }
    auto result=executeQuery!T(q,source.view,selection.view,validity.view);JSONValue output;
    if(result.hasError){output["error"]=JSONValue(to!string(result.error()));return output;}
    auto image=result.value();JSONValue[] pixels;
    foreach(p;0..c)foreach(y;0..image.view.height)foreach(x;0..image.view.width)
    {
        const v=cast(double)get(image.view,p,x,y);import std.math : isFinite,isNaN;
        pixels~=isFinite(v)?JSONValue(v):JSONValue(isNaN(v)?"nan":v>0?"inf":"-inf");
    }
    output["values"]=JSONValue(pixels);return output;
}
private void jsonFile(string file)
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
    if(args.length==2&&args[1]=="--benchmark"){benchmark();return;}
    if(args.length==2){jsonFile(args[1]);return;}
    static foreach(T;AliasSeq!(ubyte,ushort,float,double))basic!T();
    sparseAndFailure();budgetsAndIdentity();writeln("CONVOLUTION_CONSUMER=PASS");
}
