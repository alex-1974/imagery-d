module app;
import imagery.threshold;
import imagery.convolution : FilterBorder;
import imagery.raster_ops : ImageOperationLimits, ImageSampleDomain, RasterImageError, tryResizeNearestOwned;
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

private void smoke() @safe
{
    static foreach(T;AliasSeq!(ubyte,ushort,float,double))
    {{
        auto source=fixture!T(13,9,4);const roi=Region2D(0,0,13,9);ThresholdInput input;
        auto fixed=source.view.tryThresholdOwned(roi,input,ThresholdPredicate.init,limits());enforce(fixed.hasValue);
        auto estimate=source.view.tryEstimateOtsu(roi,input,OtsuOptions.init,limits());enforce(estimate.hasValue);
        AdaptiveThresholdOptions options;options.radius=2;options.dynamicRange=100;
        foreach(method;[AdaptiveThresholdMethod.mean,AdaptiveThresholdMethod.gaussian,AdaptiveThresholdMethod.sauvola])
        {
            options.method=method;
            auto mask=source.view.tryAdaptiveThresholdOwned(roi,input,options,limits());enforce(mask.hasValue);
            auto field=source.view.tryAdaptiveThresholdFieldOwned(roi,input,options,limits());enforce(field.hasValue);
        }
    }}
    writeln("THRESHOLD_CONSUMER=PASS");
}

private void invariants(T)() @safe
{
    auto source=fixture!T(9,7,4);const whole=Region2D(0,0,9,7),roi=Region2D(1,1,5,4);
    ThresholdInput input;input.domain=ImageSampleDomain.normalized;input.red=2;input.green=0;input.blue=1;
    auto estimation=fixture!ubyte(9,7),application=fixture!ubyte(9,7),validity=fixture!ubyte(9,7);
    foreach(y;0..7)foreach(x;0..9)
    {set(estimation,0,x,y,cast(ubyte)((x+2*y)%5!=0?1:0));set(application,0,x,y,cast(ubyte)((2*x+y)%4!=0?255:0));set(validity,0,x,y,cast(ubyte)((x+y)%7!=0?255:0));}
    ThresholdWorkspace workspace;
    foreach(signal;[ThresholdSignal.plane,ThresholdSignal.linearLuminance,ThresholdSignal.srgbLuminance])
    foreach(method;[AdaptiveThresholdMethod.mean,AdaptiveThresholdMethod.gaussian,AdaptiveThresholdMethod.sauvola])
    foreach(border;[FilterBorder.replicate,FilterBorder.reflect,FilterBorder.mirror,FilterBorder.wrap,FilterBorder.constant])
    {
        input.signal=signal;AdaptiveThresholdOptions o;o.radius=2;o.sigma=.9;o.method=method;o.dynamicRange=.5;o.border=border;o.borderValue=.3;o.offset=.013;
        auto wholeStatus=source.view.tryAdaptiveThresholdFieldOwned(whole,input,o,limits(),workspace,estimation.view,application.view,validity.view);
        enforce(wholeStatus.hasValue);auto full=wholeStatus.value();
        auto partStatus=source.view.tryAdaptiveThresholdFieldOwned(roi,input,o,limits(),workspace,estimation.view,application.view,validity.view);
        enforce(partStatus.hasValue);auto part=partStatus.value();
        foreach(c;0..2)foreach(y;0..roi.height)foreach(x;0..roi.width)enforce(get(part.view,c,x,y)==get(full.view,c,roi.x+x,roi.y+y));
        auto wholeMaskStatus=source.view.tryAdaptiveThresholdOwned(whole,input,o,limits(),workspace,estimation.view,application.view,validity.view);
        enforce(wholeMaskStatus.hasValue);auto wholeMask=wholeMaskStatus.value();
        foreach(interleaved;[false,true])foreach(rx;[false,true])foreach(ry;[false,true])
        {
            auto variant=fixture!T(9,7,4,interleaved,rx,ry);
            auto fieldStatus=variant.view.tryAdaptiveThresholdFieldOwned(roi,input,o,limits(),workspace,estimation.view,application.view,validity.view);
            enforce(fieldStatus.hasValue);auto field=fieldStatus.value();
            auto maskStatus=variant.view.tryAdaptiveThresholdOwned(roi,input,o,limits(),workspace,estimation.view,application.view,validity.view);
            enforce(maskStatus.hasValue);auto mask=maskStatus.value();
            foreach(c;0..2)foreach(y;0..roi.height)foreach(x;0..roi.width)
            {enforce(get(field.view,c,x,y)==get(part.view,c,x,y));enforce(get(mask.view,c,x,y)==get(wholeMask.view,c,roi.x+x,roi.y+y));}
        }
    }
}
private void anchoredTiles(T)() @safe
{
    auto source=fixture!T(273,39,4);const whole=Region2D(0,0,273,39),roi=Region2D(251,13,19,17);
    ThresholdInput input;input.domain=ImageSampleDomain.normalized;ThresholdWorkspace workspace;
    foreach(signal;[ThresholdSignal.plane,ThresholdSignal.srgbLuminance])
    foreach(method;[AdaptiveThresholdMethod.mean,AdaptiveThresholdMethod.gaussian,AdaptiveThresholdMethod.sauvola])
    {
        input.signal=signal;AdaptiveThresholdOptions o;o.radius=3;o.method=method;o.dynamicRange=.5;o.offset=.013;
        auto fullStatus=source.view.tryAdaptiveThresholdFieldOwned(whole,input,o,limits(),workspace);enforce(fullStatus.hasValue);auto full=fullStatus.value();
        auto fullMaskStatus=source.view.tryAdaptiveThresholdOwned(whole,input,o,limits(),workspace);enforce(fullMaskStatus.hasValue);auto fullMask=fullMaskStatus.value();
        foreach(interleaved;[false,true])foreach(rx;[false,true])foreach(ry;[false,true])
        {
            auto variant=fixture!T(273,39,4,interleaved,rx,ry);
            auto partStatus=variant.view.tryAdaptiveThresholdFieldOwned(roi,input,o,limits(),workspace);enforce(partStatus.hasValue);auto part=partStatus.value();
            auto maskStatus=variant.view.tryAdaptiveThresholdOwned(roi,input,o,limits(),workspace);enforce(maskStatus.hasValue);auto mask=maskStatus.value();
            foreach(c;0..2)foreach(y;0..roi.height)foreach(x;0..roi.width)
            {enforce(get(part.view,c,x,y)==get(full.view,c,roi.x+x,roi.y+y));enforce(get(mask.view,c,x,y)==get(fullMask.view,c,roi.x+x,roi.y+y));}
        }
        auto validity=fixture!ubyte(273,39);foreach(y;0..39)foreach(x;0..273)set(validity,0,x,y,cast(ubyte)(x!=2||y!=1));
        auto unavailable=source.view.tryAdaptiveThresholdFieldOwned(whole,input,o,limits(),workspace,RasterView!ubyte.init,RasterView!ubyte.init,validity.view);enforce(unavailable.hasValue);auto complete=unavailable.value();
        auto subset=source.view.tryAdaptiveThresholdFieldOwned(roi,input,o,limits(),workspace,RasterView!ubyte.init,RasterView!ubyte.init,validity.view);enforce(subset.hasValue);auto piece=subset.value();
        foreach(c;0..2)foreach(y;0..roi.height)foreach(x;0..roi.width)enforce(get(piece.view,c,x,y)==get(complete.view,c,roi.x+x,roi.y+y));
    }
}
private void identitySupport(T)() @safe
{
    auto source=fixture!T(3,1);auto validity=fixture!ubyte(3,1);
    foreach(x;0..3)set(validity,0,x,0,cast(ubyte)(x==1?255:0));
    const roi=Region2D(1,0,1,1);ThresholdInput input;ThresholdWorkspace workspace;
    AdaptiveThresholdOptions o;o.method=AdaptiveThresholdMethod.gaussian;o.radius=3;o.sigma=1e-100;o.missing=ThresholdMissing.reject;
    auto sparse=source.view.tryAdaptiveThresholdFieldOwned(roi,input,o,limits(),workspace,RasterView!ubyte.init,RasterView!ubyte.init,validity.view);
    enforce(sparse.hasValue);auto field=sparse.value();enforce(get(field.view,0,0,0)==cast(double)get(source.view,0,1,0)&&get(field.view,1,0,0)==1);
    o.radius=0;o.k=0;o.dynamicRange=1;
    foreach(method;[AdaptiveThresholdMethod.mean,AdaptiveThresholdMethod.gaussian,AdaptiveThresholdMethod.sauvola])
    {
        o.method=method;
        auto status=source.view.tryAdaptiveThresholdOwned(roi,input,o,limits(),workspace,RasterView!ubyte.init,RasterView!ubyte.init,validity.view);
        enforce(status.hasValue);auto mask=status.value();enforce(get(mask.view,0,0,0)==0&&get(mask.view,1,0,0)==255);
    }
}
private void failuresAndHDR() @safe
{
    auto source=fixture!double(5,1);double[5] values=[0,2,double.nan,4,6];foreach(x;0..5)set(source,0,x,0,values[x]);
    auto validity=fixture!ubyte(5,1),estimation=fixture!ubyte(5,1),application=fixture!ubyte(5,1);
    foreach(x;0..5){set(validity,0,x,0,cast(ubyte)(x!=2));set(estimation,0,x,0,cast(ubyte)(x!=1));set(application,0,x,0,cast(ubyte)(x==2?255:0));}
    const roi=Region2D(0,0,5,1);ThresholdInput input;ThresholdWorkspace workspace;AdaptiveThresholdOptions o;o.radius=1;
    auto maskStatus=source.view.tryAdaptiveThresholdOwned(roi,input,o,limits(),workspace,estimation.view,application.view,validity.view);
    auto fieldStatus=source.view.tryAdaptiveThresholdFieldOwned(roi,input,o,limits(),workspace,estimation.view,application.view,validity.view);
    enforce(maskStatus.hasValue&&fieldStatus.hasValue);auto mask=maskStatus.value();auto field=fieldStatus.value();
    enforce(get(mask.view,0,2,0)==0&&get(mask.view,1,2,0)==0&&get(field.view,1,2,0)==1&&get(field.view,0,2,0)==4);
    o.missing=ThresholdMissing.reject;
    enforce(source.view.tryAdaptiveThresholdFieldOwned(roi,input,o,limits(),workspace,estimation.view,application.view,validity.view).error()==RasterImageError.invalidSample);
    // Excluded estimation observations are not missing dependencies even in rejecting mode.
    set(estimation,0,2,0,cast(ubyte)0);
    auto excluded=source.view.tryAdaptiveThresholdFieldOwned(roi,input,o,limits(),workspace,estimation.view,application.view,validity.view);enforce(excluded.hasValue);
    auto cap=limits();cap.maxWorkBytes=workspace.payloadBytes-1;
    enforce(source.view.tryAdaptiveThresholdFieldOwned(roi,input,o,cap,workspace).error()==RasterImageError.budgetExceeded);
    cap=limits();cap.maxResultBytes=5*2*8-1;
    enforce(source.view.tryAdaptiveThresholdFieldOwned(roi,input,o,cap,workspace).error()==RasterImageError.budgetExceeded);
    set(application,0,2,0,cast(ubyte)128);
    enforce(source.view.tryThresholdOwned(roi,input,ThresholdPredicate.init,limits(),ThresholdMissing.exclude,application.view).error()==RasterImageError.invalidMask);
    // True foreground/background do not erase unavailable observations, even under inversion.
    ThresholdPredicate p;p.comparison=ThresholdComparison.outside;p.lower=1;p.upper=5;
    auto fixedStatus=source.view.tryThresholdOwned(roi,input,p,ImageOperationLimits(10,0));enforce(fixedStatus.hasValue);auto fixed=fixedStatus.value();
    enforce(get(fixed.view,0,0,0)==255&&get(fixed.view,1,0,0)==255&&get(fixed.view,0,2,0)==0&&get(fixed.view,1,2,0)==0);
    // Empty and constant estimates have explicit distinct results.
    OtsuOptions histogram;
    foreach(x;0..5)set(estimation,0,x,0,cast(ubyte)0);
    enforce(source.view.tryEstimateOtsu(roi,input,histogram,limits(),workspace,estimation.view).error()==RasterImageError.invalidSample);
    foreach(x;0..5)set(source,0,x,0,double.max);
    auto constant=source.view.tryEstimateOtsu(roi,input,histogram,ImageOperationLimits(0,0));enforce(constant.hasValue&&constant.value().threshold==double.max&&constant.value().degenerate);
    o.missing=ThresholdMissing.exclude;o.dynamicRange=double.max;
    foreach(method;[AdaptiveThresholdMethod.mean,AdaptiveThresholdMethod.gaussian,AdaptiveThresholdMethod.sauvola])
    {
        o.method=method;
        auto constantStatus=source.view.tryAdaptiveThresholdFieldOwned(roi,input,o,limits(),workspace);enforce(constantStatus.hasValue);auto image=constantStatus.value();
        const expected=method==AdaptiveThresholdMethod.sauvola?double.max*(1-o.k):double.max;
        foreach(x;0..5)enforce(get(image.view,0,x,0)==expected&&get(image.view,1,x,0)==1);
    }
    double[5] extremes=[-double.max,double.max,0,-double.max,double.max];foreach(x;0..5)set(source,0,x,0,extremes[x]);
    o.method=AdaptiveThresholdMethod.mean;o.radius=1;
    auto wideStatus=source.view.tryAdaptiveThresholdFieldOwned(roi,input,o,limits(),workspace);enforce(wideStatus.hasValue);
    auto wide=wideStatus.value();enforce(get(wide.view,0,2,0)==0);
    o.offset=-double.max;enforce(source.view.tryAdaptiveThresholdFieldOwned(roi,input,o,limits(),workspace).error()==RasterImageError.invalidSample);o.offset=0;
    cap=limits();size_t queries=0;cap.cancelled=() @safe{++queries;return false;};
    auto counted=source.view.tryAdaptiveThresholdFieldOwned(roi,input,o,cap,workspace);enforce(counted.hasValue&&queries>1);const finalQuery=queries;queries=0;
    cap.cancelled=() @safe{return ++queries==finalQuery;};
    enforce(source.view.tryAdaptiveThresholdFieldOwned(roi,input,o,cap,workspace).error()==RasterImageError.cancelled&&queries==finalQuery);
    cap.cancelled=() @safe{throw new Exception("cancel");return false;};bool caught=false;
    try{auto r=source.view.tryThresholdOwned(roi,input,ThresholdPredicate.init,cap);}catch(Exception e){caught=true;}enforce(caught);
    source=RasterLease!double.init;wideStatus=typeof(wideStatus).init;enforce(get(wide.view,0,2,0)==0);
    // A partition crossing the internal 256-column stripe retains exactly the same field.
    auto broad=fixture!double(521,3);o.offset=0;o.radius=3;o.method=AdaptiveThresholdMethod.sauvola;o.dynamicRange=.5;
    auto fullStatus=broad.view.tryAdaptiveThresholdFieldOwned(Region2D(0,0,521,3),input,o,limits());enforce(fullStatus.hasValue);auto full=fullStatus.value();
    auto cropStatus=broad.view.tryAdaptiveThresholdFieldOwned(Region2D(253,0,13,3),input,o,limits());enforce(cropStatus.hasValue);auto crop=cropStatus.value();
    foreach(c;0..2)foreach(y;0..3)foreach(x;0..13)enforce(get(crop.view,c,x,y)==get(full.view,c,253+x,y));
}
private void tinyPopulationVariance() @safe
{
    import std.math : ldexp,sqrt;
    auto source=fixture!double(33,35);const base=ldexp(1.0,-458),step=base*double.epsilon;
    foreach(y;0..35)foreach(x;0..33)set(source,0,x,y,base);
    set(source,0,16,17,base+step);
    AdaptiveThresholdOptions o;o.method=AdaptiveThresholdMethod.sauvola;o.radius=128;o.border=FilterBorder.reflect;o.dynamicRange=1e-156;
    auto result=source.view.tryAdaptiveThresholdFieldOwned(Region2D(16,17,1,1),ThresholdInput.init,o,limits());enforce(result.hasValue);auto field=result.value();
    // Half-sample reflection repeats the outlier 7*7 times in 257*257 cells.
    const probability=49.0/(257*257),deviation=step*sqrt(probability*(1-probability));
    const expected=base*(1+o.k*(deviation/o.dynamicRange-1));
    enforce(abs(get(field.view,0,0,0)/expected-1)<3e-15&&get(field.view,1,0,0)==1);
    writeln("THRESHOLD_TINY_VARIANCE=PASS");
}
private double number(JSONValue v)
{if(v.type==JSONType.string)return v.str=="nan"?double.nan:v.str=="inf"?double.infinity:v.str=="-inf"?-double.infinity:to!double(v.str);return v.type==JSONType.integer?cast(double)v.integer:v.type==JSONType.uinteger?cast(double)v.uinteger:v.floating;}
private ulong unsigned(JSONValue v){return v.type==JSONType.uinteger?v.uinteger:v.type==JSONType.string?to!ulong(v.str):cast(ulong)v.integer;}
private JSONValue estimateJson(R)(ref R result)
{
    JSONValue outValue;if(result.hasError){outValue["error"]=JSONValue(to!string(result.error()));return outValue;}
    const e=result.value();outValue["threshold"]=JSONValue(e.threshold);outValue["samples"]=JSONValue(e.samples);outValue["bin"]=JSONValue(e.splitBin);outValue["bins"]=JSONValue(e.bins);outValue["degenerate"]=JSONValue(e.degenerate);return outValue;
}
private JSONValue ownedJson(T,R)(ref R result)
{
    JSONValue outValue;if(result.hasError){outValue["error"]=JSONValue(to!string(result.error()));return outValue;}
    auto owner=result.value();double[] data;foreach(c;0..2)foreach(y;0..owner.view.height)foreach(x;0..owner.view.width)data~=cast(double)get(owner.view,c,x,y);
    outValue["values"]=JSONValue(data);return outValue;
}
private JSONValue runQuery(T)(JSONValue q)
{
    const w=cast(size_t)q["w"].integer,h=cast(size_t)q["h"].integer,c=cast(size_t)q["c"].integer,layout=cast(uint)q["layout"].integer;
    auto source=fixture!T(w,h,c,(layout&1)!=0,(layout&2)!=0,(layout&4)!=0);
    size_t i=0;foreach(channel;0..c)foreach(y;0..h)foreach(x;0..w)set(source,channel,x,y,cast(T)number(q["values"].array[i++]));
    auto estimation=fixture!ubyte(w,h),application=fixture!ubyte(w,h),validity=fixture!ubyte(w,h);
    foreach(y;0..h)foreach(x;0..w)
    {const index=y*w+x;set(estimation,0,x,y,cast(ubyte)("estimation" in q?unsigned(q["estimation"].array[index]):1));set(application,0,x,y,cast(ubyte)("application" in q?unsigned(q["application"].array[index]):255));set(validity,0,x,y,cast(ubyte)("validity" in q?unsigned(q["validity"].array[index]):1));}
    ThresholdInput input;input.signal=cast(ThresholdSignal)q["signal"].integer;input.domain=cast(ImageSampleDomain)q["domain"].integer;
    input.plane=cast(size_t)q["plane"].integer;input.red=cast(size_t)q["red"].integer;input.green=cast(size_t)q["green"].integer;input.blue=cast(size_t)q["blue"].integer;
    auto r=q["roi"].array;const roi=Region2D(cast(size_t)unsigned(r[0]),cast(size_t)unsigned(r[1]),cast(size_t)unsigned(r[2]),cast(size_t)unsigned(r[3]));
    const missing=cast(ThresholdMissing)q["missing"].integer;
    if(q["kind"].str=="fixed")
    {
        auto p=ThresholdPredicate(cast(ThresholdComparison)q["comparison"].integer,number(q["lower"]),number(q["upper"]),q["include_lower"].boolean,q["include_upper"].boolean);
        auto result=source.view.tryThresholdOwned(roi,input,p,limits(),missing,application.view,validity.view);return ownedJson!ubyte(result);
    }
    if(q["kind"].str=="otsu")
    {
        auto o=OtsuOptions(cast(size_t)q["bins"].integer,cast(OtsuRange)q["range"].integer,number(q["lower"]),number(q["upper"]),cast(OtsuOutside)q["outside"].integer,missing);
        auto result=source.view.tryEstimateOtsu(roi,input,o,limits(),estimation.view,validity.view);return estimateJson(result);
    }
    AdaptiveThresholdOptions o;o.method=cast(AdaptiveThresholdMethod)q["method"].integer;o.radius=cast(size_t)q["radius"].integer;o.sigma=number(q["sigma"]);o.offset=number(q["offset"]);o.k=number(q["k"]);o.dynamicRange=number(q["dynamic_range"]);o.border=cast(FilterBorder)q["border"].integer;o.borderValue=number(q["constant"]);o.missing=missing;o.comparison=cast(ThresholdComparison)q["comparison"].integer;
    if(q["kind"].str=="field")
    {auto result=source.view.tryAdaptiveThresholdFieldOwned(roi,input,o,limits(),estimation.view,application.view,validity.view);return ownedJson!double(result);}
    auto result=source.view.tryAdaptiveThresholdOwned(roi,input,o,limits(),estimation.view,application.view,validity.view);return ownedJson!ubyte(result);
}
private void jsonRequests(string path)
{
    auto queries=parseJSON(readText(path));JSONValue[] results;
    foreach(q;queries.array)
    {
        if(q["kind"].str=="hist")
        {ulong[] counts;foreach(v;q["counts"].array)counts~=unsigned(v);auto result=counts.tryEstimateOtsu(number(q["lower"]),number(q["upper"]));results~=estimateJson(result);continue;}
        switch(q["type"].str)
        {
            case "u8":results~=runQuery!ubyte(q);break;case "u16":results~=runQuery!ushort(q);break;
            case "f32":results~=runQuery!float(q);break;case "f64":results~=runQuery!double(q);break;
            default:enforce(false);
        }
    }
    writeln(JSONValue(results).toString);
}
private void measure(Call)(string kind,size_t radius,bool oneShot,ref ThresholdWorkspace workspace,ref JSONValue[] cases,scope Call call)
{
    import core.time : MonoTime;import core.memory : GC;import std.algorithm : sort;
    double[] times;double checksum=0;size_t allocations;
    foreach(round;0..8)
    {
        const before=GC.stats.allocatedInCurrentThread;const start=MonoTime.currTime;
        auto status=call();enforce(status.hasValue);auto output=status.value();
        const elapsed=(MonoTime.currTime-start).total!"nsecs"/1e6;
        const allocated=GC.stats.allocatedInCurrentThread-before;
        if(round>=3){times~=elapsed;allocations+=allocated;}
        static if(is(typeof(output)==OtsuEstimate))checksum+=output.threshold;
        else foreach(y;0..192)foreach(x;0..256)checksum+=cast(double)get(output.view,0,x,y);
    }
    JSONValue r;r["kind"]=JSONValue(kind);r["radius"]=JSONValue(radius);r["one_shot"]=JSONValue(oneShot);r["rounds_ms"]=JSONValue(times);
    times.sort;r["median_ms"]=JSONValue(times[2]);r["workspace_bytes"]=JSONValue(workspace.payloadBytes);r["gc_bytes_per_round"]=JSONValue(allocations/5);r["checksum"]=JSONValue(checksum);
    r["result_bytes"]=JSONValue((kind=="otsu"||kind=="luma-otsu")?0:256*192*2*(kind=="field"?8:1));cases~=r;
}
private void benchmark()
{
    auto source=fixture!float(256,192,3);const roi=Region2D(0,0,256,192);ThresholdInput input;JSONValue[] cases;
    auto wide=fixture!double(256,192);auto validity=fixture!ubyte(256,192);
    foreach(y;0..192)foreach(x;0..256){set(wide,0,x,y,1e210+get(wide.view,0,x,y)*1e200);set(validity,0,x,y,cast(ubyte)((13*x+7*y)%29?255:0));}
    foreach(kind;["fixed","otsu","mean","gaussian","sauvola","field","masked-mean","masked-gaussian","masked-sauvola","hdr-mean","hdr-gaussian","hdr-sauvola","luma-fixed","luma-otsu","luma-gaussian","luma-sauvola"])
    foreach(radius;[1,7,15])
    {
        if((kind=="fixed"||kind=="otsu"||kind=="luma-fixed"||kind=="luma-otsu")&&radius!=1)continue;
        import std.algorithm : startsWith;
        const hdr=kind.startsWith("hdr-"),masked=kind.startsWith("masked-"),luma=kind.startsWith("luma-");
        input.signal=luma?ThresholdSignal.srgbLuminance:ThresholdSignal.plane;
        const family=hdr?kind[4..$]:masked?kind[7..$]:luma?kind[5..$]:kind;
        AdaptiveThresholdOptions o;o.radius=cast(size_t)radius;o.offset=hdr?1e198:.03;o.dynamicRange=hdr?1e210:.5;o.sigma=2;
        o.method=family=="gaussian"?AdaptiveThresholdMethod.gaussian:family=="sauvola"||family=="field"?AdaptiveThresholdMethod.sauvola:AdaptiveThresholdMethod.mean;
        ThresholdWorkspace workspace;
        foreach(oneShot;[false,true])
        {
            if(family=="fixed")measure(kind,radius,oneShot,workspace,cases,(){return source.view.tryThresholdOwned(roi,input,ThresholdPredicate(ThresholdComparison.greater,.5),limits());});
            else if(family=="otsu")measure(kind,radius,oneShot,workspace,cases,(){if(oneShot)return source.view.tryEstimateOtsu(roi,input,OtsuOptions.init,limits());return source.view.tryEstimateOtsu(roi,input,OtsuOptions.init,limits(),workspace);});
            else if(kind=="field")measure(kind,radius,oneShot,workspace,cases,(){if(oneShot)return source.view.tryAdaptiveThresholdFieldOwned(roi,input,o,limits());return source.view.tryAdaptiveThresholdFieldOwned(roi,input,o,limits(),workspace);});
            else measure(kind,radius,oneShot,workspace,cases,(){
                if(hdr){if(oneShot)return wide.view.tryAdaptiveThresholdOwned(roi,input,o,limits());return wide.view.tryAdaptiveThresholdOwned(roi,input,o,limits(),workspace);}
                scope auto available=masked?validity.view:RasterView!ubyte.init;
                if(oneShot)return source.view.tryAdaptiveThresholdOwned(roi,input,o,limits(),RasterView!ubyte.init,RasterView!ubyte.init,available);
                return source.view.tryAdaptiveThresholdOwned(roi,input,o,limits(),workspace,RasterView!ubyte.init,RasterView!ubyte.init,available);
            });
        }
    }
    writeln(JSONValue(cases).toString);
}
void main(string[] args)
{
    if(args.length==2){if(args[1]=="--benchmark")benchmark();else jsonRequests(args[1]);return;}
    smoke();static foreach(T;AliasSeq!(ubyte,ushort,float,double))invariants!T();static foreach(T;AliasSeq!(ubyte,ushort,float,double))anchoredTiles!T();static foreach(T;AliasSeq!(ubyte,ushort,float,double))identitySupport!T();failuresAndHDR();tinyPopulationVariance();
    writeln("THRESHOLD_ALL_CONTRACTS=PASS");
}
