module app;
import imagery.color_ops;
import imagery.threshold : ThresholdInput,ThresholdMissing,ThresholdSignal;
import imagery.raster_ops : ImageOperationLimits,RasterImageError,ImageSampleDomain;
import raster : RasterView,RasterLease,OwnedByteResource,PlaneByteLayout,Region2D,tryAdoptMallocResource,tryImportOwnedRaster;
import std.exception : enforce;
import std.stdio : writeln;
import std.json : JSONValue,JSONType,parseJSON;
import std.file : readText;
import std.conv : to;
import std.meta : AliasSeq;
import std.math : abs,PI;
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

// Test-only initialized same-size unions: every floating bit pattern is a valid
// representation, no pointer/borrow escapes. They verify raw storage preservation.
private ulong bits(T)(T value) @trusted
{static if(is(T==float)){union B{float value;uint raw;}B b;b.value=value;return b.raw;}else{union B{double value;ulong raw;}B b;b.value=value;return b.raw;}}
private T fromBits(T)(ulong raw) @trusted
{static if(is(T==float)){union B{float value;uint raw;}B b;b.raw=cast(uint)raw;return b.value;}else{union B{double value;ulong raw;}B b;b.raw=raw;return b.value;}}
private ImageOperationLimits limits() @safe {return ImageOperationLimits(64_000_000,0);}
private ColorPlanLimits planLimits() @safe {return ColorPlanLimits(64_000_000,128_000_000);}
private void contracts(T)() @safe
{
    const scale=cast(double)(is(T==ubyte)?255:is(T==ushort)?65535:1);
    auto source=fixture!T(3,2,4);const roi=Region2D(0,0,3,2);
    foreach(y;0..2)foreach(x;0..3){set(source,0,x,y,cast(T)(.2*scale));set(source,1,x,y,cast(T)(.4*scale));set(source,2,x,y,cast(T)(.6*scale));}
    auto neutral=source.view.tryCorrectColorOwned(roi,ColorInput.init,ColorCorrection.init,limits());enforce(neutral.hasValue);auto copied=neutral.value();
    foreach(c;0..4)foreach(y;0..2)foreach(x;0..3)enforce(get(source.view,c,x,y)==get(copied.view,c,x,y));
    ColorCorrection periodic;periodic.hueRadians=2*cast(double)PI;
    auto cycle=source.view.tryCorrectColorOwned(roi,ColorInput.init,periodic,limits());enforce(cycle.hasValue);auto cycled=cycle.value();
    foreach(c;0..4)foreach(y;0..2)foreach(x;0..3)enforce(get(source.view,c,x,y)==get(cycled.view,c,x,y));
    ColorCorrection correction;correction.gains=[1.2,1,.8];
    auto changed=source.view.tryCorrectColorOwned(roi,ColorInput.init,correction,limits());enforce(changed.hasValue);auto corrected=changed.value();
    foreach(y;0..2)foreach(x;0..3)enforce(get(corrected.view,3,x,y)==get(source.view,3,x,y));
    double[][] table=[[0.,1.]];LutOptions options;options.inputDomain=ImageSampleDomain.normalized;options.outputDomain=ImageSampleDomain.normalized;LutPlan lut;
    enforce(table.tryPrepareLut(options,planLimits(),lut).hasValue);table[0][1]=0;
    bool[4] affected=[true,true,true,false];auto mapped=source.view.tryApplyLutOwned(roi,affected[],lut,limits());enforce(mapped.hasValue);auto owner=mapped.value();
    foreach(c;0..4)foreach(y;0..2)foreach(x;0..3)enforce(get(source.view,c,x,y)==get(owner.view,c,x,y));
    double[24] cube=0;foreach(b;0..2)foreach(g;0..2)foreach(r;0..2){const i=3*(4*b+2*g+r);cube[i]=r;cube[i+1]=g;cube[i+2]=b;}
    ColorLutPlan colorLut;enforce(cube[].tryPrepareColorLut(2,ColorTransfer.linear,planLimits(),colorLut).hasValue);
    auto cubeResult=source.view.tryApplyColorLutOwned(roi,ColorInput.init,colorLut,ColorGamut.clip,limits());enforce(cubeResult.hasValue);
    double[8] palette=[1.,0,0,0,0,0,1,1];PalettePlan colors;enforce(palette[].tryPreparePalette(planLimits(),colors).hasValue);
    auto scalar=fixture!T(3,1);set(scalar,0,0,0,cast(T)0);set(scalar,0,1,0,cast(T)(scale*.5));set(scalar,0,2,0,cast(T)scale);
    ThresholdInput input;input.domain=ImageSampleDomain.normalized;
    auto p=scalar.view.tryPseudocolorOwned(Region2D(0,0,3,1),input,colors,PseudocolorOptions.init,limits());enforce(p.hasValue);auto display=p.value();
    enforce(get(display.view,0,0,0)==0&&get(display.view,3,0,0)==0&&get(display.view,4,0,0)==1);
    enforce(get(display.view,0,1,0)==0&&get(display.view,2,1,0)>0.999&&get(display.view,3,1,0)>0);
    auto tiny=limits();tiny.maxResultBytes=1;enforce(source.view.tryCorrectColorOwned(roi,ColorInput.init,correction,tiny).error()==RasterImageError.budgetExceeded);
    tiny=limits();tiny.cancelled=() @safe {return true;};enforce(source.view.tryCorrectColorOwned(roi,ColorInput.init,correction,tiny).error()==RasterImageError.cancelled);
    auto previous=lut;auto denied=planLimits();denied.maxPlanBytes=0;enforce(table.tryPrepareLut(options,denied,lut).hasError&&lut.payloadBytes==previous.payloadBytes);
    source=RasterLease!T.init;neutral=typeof(neutral).init;enforce(get(copied.view,0,0,0)==cast(T)(.2*scale));
    static if(is(T==float)||is(T==double))
    {
        auto special=fixture!T(1,1,4);foreach(c;0..3)set(special,c,0,0,cast(T).5);
        enum nanBits=is(T==float)?0x7fc1_2345UL:0x7ff8_1234_5678_9abcUL;
        set(special,3,0,0,fromBits!T(nanBits));
        auto preserved=special.view.tryCorrectColorOwned(Region2D(0,0,1,1),ColorInput.init,correction,limits());enforce(preserved.hasValue);auto originalBits=preserved.value();enforce(bits(get(originalBits.view,3,0,0))==nanBits);
        auto selection=fixture!ubyte(1,1);set(selection,0,0,0,cast(ubyte)0);set(special,0,0,0,fromBits!T(nanBits));
        auto skipped=special.view.tryCorrectColorOwned(Region2D(0,0,1,1),ColorInput.init,correction,limits(),ColorMissing.reject,selection.view);enforce(skipped.hasValue);auto unselected=skipped.value();enforce(bits(get(unselected.view,0,0,0))==nanBits);
        set(selection,0,0,0,cast(ubyte)255);auto invalid=special.view.tryCorrectColorOwned(Region2D(0,0,1,1),ColorInput.init,correction,limits(),ColorMissing.preserve,selection.view);enforce(invalid.hasError&&!invalid.hasValue&&invalid.error()==RasterImageError.invalidSample);
        auto availability=fixture!ubyte(1,1);set(availability,0,0,0,cast(ubyte)0);
        auto missing=special.view.tryCorrectColorOwned(Region2D(0,0,1,1),ColorInput.init,correction,limits(),ColorMissing.preserve,selection.view,availability.view);enforce(missing.hasValue);auto unchanged=missing.value();enforce(bits(get(unchanged.view,0,0,0))==nanBits);
    }
    writeln("COLOR_CONTRACTS=PASS ",T.stringof);
}
private double number(JSONValue v)
{return v.type==JSONType.integer?cast(double)v.integer:v.type==JSONType.uinteger?cast(double)v.uinteger:v.floating;}
private double[] doubles(JSONValue v)
{double[] values;foreach(x;v.array)values~=number(x);return values;}
private JSONValue serialized(R)(ref R result)
{
    if(result.hasError)return JSONValue(["error":JSONValue(to!string(result.error()))]);
    auto owner=result.value();JSONValue[] values;foreach(c;0..owner.view.planeCount)foreach(y;0..owner.view.height)foreach(x;0..owner.view.width)values~=JSONValue(cast(double)get(owner.view,c,x,y));
    return JSONValue(["values":JSONValue(values)]);
}
private JSONValue run(T)(JSONValue q)
{
    const w=q["w"].integer,h=q["h"].integer,c=q["c"].integer,layout=q["layout"].integer;
    auto source=fixture!T(w,h,c,(layout&1)==0,(layout&2)!=0,(layout&4)!=0);
    foreach(plane;0..c)foreach(y;0..h)foreach(x;0..w)set(source,plane,x,y,cast(T)number(q["values"][plane*w*h+y*w+x]));
    auto coverage=fixture!ubyte(w,h),validity=fixture!ubyte(w,h);
    foreach(y;0..h)foreach(x;0..w){const i=y*w+x;set(coverage,0,x,y,cast(ubyte)q["coverage"][i].integer);set(validity,0,x,y,cast(ubyte)q["validity"][i].integer);}
    auto a=q["roi"].array;const roi=Region2D(a[0].integer,a[1].integer,a[2].integer,a[3].integer);
    ColorInput input;input.transfer=cast(ColorTransfer)q["transfer"].integer;const missing=cast(ColorMissing)q["missing"].integer;
    switch(q["kind"].str)
    {
        case "correct":
            ColorCorrection options;options.gains=doubles(q["gains"]);options.matrix=doubles(q["matrix"]);options.offsets=doubles(q["offsets"]);options.hueRadians=number(q["hue"]);options.saturation=number(q["saturation"]);options.gamut=cast(ColorGamut)q["gamut"].integer;
            auto r=source.view.tryCorrectColorOwned(roi,input,options,limits(),missing,coverage.view,validity.view);return serialized(r);
        case "cube":
            ColorLutPlan plan;auto values=doubles(q["table"]);auto prepared=values.tryPrepareColorLut(q["edge"].integer,cast(ColorTransfer)q["working"].integer,planLimits(),plan);
            if(prepared.hasError)return JSONValue(["error":JSONValue(to!string(prepared.error()))]);
            auto r=source.view.tryApplyColorLutOwned(roi,input,plan,cast(ColorGamut)q["gamut"].integer,limits(),missing,coverage.view,validity.view);return serialized(r);
        case "lut":
            LutPlan plan;double[][] tables;foreach(v;q["tables"].array)tables~=doubles(v);
            LutOptions o;o.lower=number(q["lower"]);o.upper=number(q["upper"]);o.inputDomain=cast(ImageSampleDomain)q["input_domain"].integer;o.outputDomain=cast(ImageSampleDomain)q["output_domain"].integer;o.interpolation=cast(LutInterpolation)q["interpolation"].integer;o.outside=cast(LutOutside)q["outside"].integer;
            auto prepared=tables.tryPrepareLut(o,planLimits(),plan);if(prepared.hasError)return JSONValue(["error":JSONValue(to!string(prepared.error()))]);
            bool[] affected;foreach(v;q["affected"].array)affected~=v.boolean;
            auto r=source.view.tryApplyLutOwned(roi,affected,plan,limits(),missing,coverage.view,validity.view);return serialized(r);
        case "pseudo":
            PalettePlan plan;auto rgba=doubles(q["palette"]);auto prepared=rgba.tryPreparePalette(planLimits(),plan);if(prepared.hasError)return JSONValue(["error":JSONValue(to!string(prepared.error()))]);
            PseudocolorOptions o;o.lower=number(q["lower"]);o.upper=number(q["upper"]);o.outside=cast(LutOutside)q["outside"].integer;o.missing=cast(ThresholdMissing)q["threshold_missing"].integer;
            ThresholdInput signal;signal.signal=cast(ThresholdSignal)q["signal"].integer;signal.domain=cast(ImageSampleDomain)q["input_domain"].integer;
            auto r=source.view.tryPseudocolorOwned(roi,signal,plan,o,limits(),coverage.view,validity.view);return serialized(r);
        default:enforce(false);return JSONValue.init;
    }
}
private void benchmark()
{
    import core.time : MonoTime;import core.memory : GC;import std.algorithm : sort;
    enum w=128,h=96;auto source=fixture!float(w,h,4);const roi=Region2D(0,0,w,h);
    ColorCorrection correction;correction.gains=[1.1,.9,.8];correction.matrix=[.9,.1,0,.03,.97,0,0,.1,.9];correction.offsets=[.01,0,-.005];correction.hueRadians=.7;correction.saturation=1.3;
    LutOptions lutOptions;lutOptions.inputDomain=ImageSampleDomain.normalized;lutOptions.outputDomain=ImageSampleDomain.normalized;
    double[][] tables=[new double[256]];foreach(i;0..256){const t=i/255.;tables[0][i]=t*t;}
    enum edge=17;auto cube=new double[edge*edge*edge*3];foreach(b;0..edge)foreach(g;0..edge)foreach(r;0..edge)
    {const i=3*(b*edge*edge+g*edge+r);cube[i]=.8*r/(edge-1.)+.2*g/(edge-1.);cube[i+1]=.9*g/(edge-1.)+.1*b/(edge-1.);cube[i+2]=.7*b/(edge-1.)+.3*r/(edge-1.);}
    auto rgba=new double[256*4];foreach(i;0..256){const t=i/255.;rgba[4*i]=t;rgba[4*i+1]=1-t;rgba[4*i+2]=.25;rgba[4*i+3]=.3+.7*t;}
    LutPlan lut;ColorLutPlan colorLut;PalettePlan palette;bool[4] affected=[true,true,true,false];
    void prepare(string kind,ref LutPlan l,ref ColorLutPlan c,ref PalettePlan p)
    {
        if(kind=="lut")enforce(tables.tryPrepareLut(lutOptions,planLimits(),l).hasValue);
        if(kind=="cube")enforce(cube.tryPrepareColorLut(edge,ColorTransfer.linear,planLimits(),c).hasValue);
        if(kind=="pseudo")enforce(rgba.tryPreparePalette(planLimits(),p).hasValue);
    }
    auto apply(string kind,bool oneShot)
    {
        auto l=lut;auto c=colorLut;auto p=palette;if(oneShot)prepare(kind,l,c,p);
        if(kind=="correct")return source.view.tryCorrectColorOwned(roi,ColorInput.init,correction,limits());
        if(kind=="lut")return source.view.tryApplyLutOwned(roi,affected[],l,limits());
        if(kind=="cube")return source.view.tryApplyColorLutOwned(roi,ColorInput.init,c,ColorGamut.clip,limits());
        return source.view.tryPseudocolorOwned(roi,ThresholdInput.init,p,PseudocolorOptions.init,limits());
    }
    JSONValue[] sourceValues;foreach(c;0..4)foreach(y;0..h)foreach(x;0..w)sourceValues~=JSONValue(cast(double)get(source.view,c,x,y));
    JSONValue[] records;
    foreach(kind;["correct","lut","cube","pseudo"])
    {
        double[] preparation;
        foreach(round;0..8){GC.collect();LutPlan l;ColorLutPlan c;PalettePlan p;const start=MonoTime.currTime;prepare(kind,l,c,p);const elapsed=(MonoTime.currTime-start).total!"nsecs"/1e6;if(round>=3)preparation~=elapsed;}
        preparation.sort;prepare(kind,lut,colorLut,palette);
        foreach(oneShot;[false,true])
        {
            if(kind=="correct"&&oneShot)continue;
            double[] times;size_t allocated;JSONValue output;
            foreach(round;0..8)
            {
                GC.collect();const before=GC.stats.allocatedInCurrentThread;const start=MonoTime.currTime;
                auto result=apply(kind,oneShot);enforce(result.hasValue);
                const elapsed=(MonoTime.currTime-start).total!"nsecs"/1e6;const used=GC.stats.allocatedInCurrentThread-before;
                if(round>=3){times~=elapsed;allocated+=used;}if(round==7)output=serialized(result);
            }
            JSONValue q;q["kind"]=kind;q["type"]="f32";q["w"]=w;q["h"]=h;q["c"]=4;q["roi"]=JSONValue([0,0,w,h]);q["values"]=JSONValue(sourceValues);q["coverage"]=JSONValue(new int[w*h]);q["validity"]=JSONValue(new int[w*h]);
            foreach(i;0..w*h){q["coverage"][i]=255;q["validity"][i]=1;}q["transfer"]=0;q["missing"]=0;q["gamut"]=0;
            if(kind=="correct"){q["gains"]=JSONValue(correction.gains);q["matrix"]=JSONValue(correction.matrix);q["offsets"]=JSONValue(correction.offsets);q["hue"]=correction.hueRadians;q["saturation"]=correction.saturation;}
            if(kind=="lut"){q["tables"]=JSONValue(tables);q["input_domain"]=1;q["output_domain"]=1;q["lower"]=0.;q["upper"]=1.;q["outside"]=0;q["interpolation"]=0;q["affected"]=JSONValue(affected);}
            if(kind=="cube"){q["table"]=JSONValue(cube);q["edge"]=edge;q["working"]=1;}
            if(kind=="pseudo"){q["palette"]=JSONValue(rgba);q["input_domain"]=0;q["signal"]=0;q["lower"]=0.;q["upper"]=1.;q["outside"]=0;q["threshold_missing"]=0;}
            JSONValue record;record["kind"]=kind;record["one_shot"]=oneShot;record["rounds_ms"]=JSONValue(times);times.sort;record["median_ms"]=times[2];record["preparation_ms"]=kind=="correct"?0.:preparation[2];record["gc_bytes_per_round"]=allocated/5;
            record["plan_payload_bytes"]=kind=="lut"?lut.payloadBytes:kind=="cube"?colorLut.payloadBytes:kind=="pseudo"?palette.payloadBytes:0;record["result_bytes"]=w*h*(kind=="pseudo"?5:4)*float.sizeof;record["output"]=output;record["request"]=q;records~=record;
        }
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
    static foreach(T;AliasSeq!(ubyte,ushort,float,double))contracts!T();writeln("COLOR_OPS_CONSUMER=PASS");
}
