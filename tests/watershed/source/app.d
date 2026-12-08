module app;
import imagery.watershed;
import imagery.mask_topology : MaskConnectivity;
import imagery.threshold : ThresholdInput,ThresholdMissing;
import imagery.raster_ops : ImageOperationLimits,RasterImageError;
import imagery.result : Result;
import raster : RasterView,RasterLease,OwnedByteResource,PlaneByteLayout,Region2D,tryAdoptMallocResource,tryImportOwnedRaster;
import std.exception : enforce;
import core.memory : GC;
import std.stdio : writeln;
import std.json : JSONValue,JSONType,parseJSON;
import std.file : readText;
import std.conv : to;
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


private ImageOperationLimits limits() @safe{return ImageOperationLimits(64_000_000,256_000_000);}
private void contracts() @safe
{
 auto field=fixture!double(5,1);auto markers=fixture!uint(5,1);
 foreach(x;0..5){set(field,0,x,0,0.);set(markers,0,x,0,cast(uint)(x==0?7:x==4?11:0));}
 auto status=field.view.tryMarkerWatershedOwned(markers.view,Region2D(0,0,5,1),ThresholdInput.init,WatershedOptions.init,limits());enforce(status.hasValue);auto output=status.value();
 uint[5] expected=[7,7,7,11,11];foreach(x;0..5)enforce(get(output.view,0,x,0)==expected[x]);
 WatershedOptions options;options.lines=WatershedLinePolicy.blockConflicts;
 auto line=field.view.tryMarkerWatershedOwned(markers.view,Region2D(0,0,5,1),ThresholdInput.init,options,limits());enforce(line.hasValue);auto ridge=line.value();enforce(get(ridge.view,0,2,0)==0&&get(ridge.view,2,2,0)==1);
 auto roi=Region2D(0,0,5,1);
 auto exact=ImageOperationLimits(5*12,5*37);auto boundary=field.view.tryMarkerWatershedOwned(markers.view,roi,ThresholdInput.init,options,exact);enforce(boundary.hasValue);
 foreach(kind;0..2){auto cap=exact;if(kind==0)--cap.maxResultBytes;else --cap.maxWorkBytes;auto bad=field.view.tryMarkerWatershedOwned(markers.view,roi,ThresholdInput.init,options,cap);enforce(bad.hasError&&bad.error()==RasterImageError.budgetExceeded);}
 size_t calls=0;auto counted=limits();counted.cancelled=() @safe{++calls;return false;};auto countedResult=field.view.tryMarkerWatershedOwned(markers.view,roi,ThresholdInput.init,options,counted);enforce(countedResult.hasValue);
 foreach(target;1..calls+1){size_t at=0;auto cap=limits();cap.cancelled=() @safe{return ++at==target;};auto bad=field.view.tryMarkerWatershedOwned(markers.view,roi,ThresholdInput.init,options,cap);enforce(bad.hasError&&bad.error()==RasterImageError.cancelled);}
 auto throwing=limits();throwing.cancelled=() @safe{throw new Exception("query");};bool caught=false;try{auto bad=field.view.tryMarkerWatershedOwned(markers.view,roi,ThresholdInput.init,options,throwing);}catch(Exception e){caught=e.msg=="query";}enforce(caught);
 set(field,0,2,0,double.nan);options.missing=ThresholdMissing.reject;auto rejected=field.view.tryMarkerWatershedOwned(markers.view,roi,ThresholdInput.init,options,limits());enforce(rejected.hasError&&rejected.error()==RasterImageError.invalidSample);
 options.missing=ThresholdMissing.exclude;auto excluded=field.view.tryMarkerWatershedOwned(markers.view,roi,ThresholdInput.init,options,limits());enforce(excluded.hasValue);auto excludedOwner=excluded.value();enforce(get(excludedOwner.view,1,2,0)==0);
 set(markers,0,2,0,uint.max);auto invalidSeed=field.view.tryMarkerWatershedOwned(markers.view,roi,ThresholdInput.init,options,limits());enforce(invalidSeed.hasError&&invalidSeed.error()==RasterImageError.invalidSample);
 set(field,0,2,0,0.);auto maxLabel=field.view.tryMarkerWatershedOwned(markers.view,roi,ThresholdInput.init,options,limits());enforce(maxLabel.hasValue);auto retained=maxLabel.value();maxLabel=typeof(maxLabel).init;field=RasterLease!double.init;markers=RasterLease!uint.init;GC.collect();enforce(get(retained.view,0,2,0)==uint.max);
 writeln("WATERSHED_CONTRACTS=PASS; cancellation_points=",calls);
}
private JSONValue serialized(ref Result!(RasterLease!uint,RasterImageError) status)
{
 if(status.hasError)return JSONValue(["error":JSONValue(to!string(status.error()))]);auto owner=status.value();JSONValue[] values;
 foreach(c;0..3)foreach(y;0..owner.view.height)foreach(x;0..owner.view.width)values~=JSONValue(get(owner.view,c,x,y));
 return JSONValue(["values":JSONValue(values)]);
}
private JSONValue run(T)(JSONValue q)
{
 const w=q["w"].integer,h=q["h"].integer,layout=q["layout"].integer;auto field=fixture!T(w,h,1,(layout&1)==0,(layout&2)!=0,(layout&4)!=0);auto markers=fixture!uint(w,h,1,(layout&1)==0,(layout&2)!=0,(layout&4)!=0);auto valid=fixture!ubyte(w,h);
 foreach(y;0..h)foreach(x;0..w){const i=y*w+x;set(field,0,x,y,cast(T)q["values"][i].get!double);set(markers,0,x,y,cast(uint)q["markers"][i].integer);set(valid,0,x,y,cast(ubyte)q["validity"][i].integer);}
 auto a=q["roi"].array;const roi=Region2D(a[0].integer,a[1].integer,a[2].integer,a[3].integer);
 WatershedOptions options;if(q["lines"].boolean)options.lines=WatershedLinePolicy.blockConflicts;if(q["eight"].boolean)options.connectivity=MaskConnectivity.eight;
 auto result=field.view.tryMarkerWatershedOwned(markers.view,roi,ThresholdInput.init,options,limits(),valid.view);return serialized(result);
}
private void benchmark()
{
 import core.time : MonoTime;import std.algorithm : sort;
 enum w=128,h=96;auto field=fixture!double(w,h);auto markers=fixture!uint(w,h);auto valid=fixture!ubyte(w,h);
 foreach(y;0..h)foreach(x;0..w)
 {
  const block=x/32+4*(y/24);set(field,0,x,y,((x*13+y*7)%97)*.01+block*.00001);
  set(markers,0,x,y,cast(uint)(x%32==16&&y%24==12?block+1:0));set(valid,0,x,y,cast(ubyte)1);
 }
 JSONValue[] records;
 foreach(lines;[false,true])
 {
  WatershedOptions options;if(lines)options.lines=WatershedLinePolicy.blockConflicts;
  double[] times;size_t allocated;JSONValue output;
  foreach(round;0..8)
  {
   GC.collect();const before=GC.stats.allocatedInCurrentThread;const start=MonoTime.currTime;
   auto status=field.view.tryMarkerWatershedOwned(markers.view,Region2D(0,0,w,h),ThresholdInput.init,options,limits(),valid.view);enforce(status.hasValue);
   const elapsed=(MonoTime.currTime-start).total!"nsecs"/1e6;const used=GC.stats.allocatedInCurrentThread-before;
   if(round>=3){times~=elapsed;allocated+=used;}if(round==7)output=serialized(status);
  }
  JSONValue[] heights,seeds;foreach(y;0..h)foreach(x;0..w){heights~=JSONValue(get(field.view,0,x,y));seeds~=JSONValue(get(markers.view,0,x,y));}
  JSONValue q;q["w"]=w;q["h"]=h;q["type"]="double";q["roi"]=JSONValue([0,0,w,h]);q["layout"]=0;q["eight"]=false;q["lines"]=lines;q["values"]=JSONValue(heights);q["markers"]=JSONValue(seeds);q["validity"]=JSONValue(new int[w*h]);foreach(i;0..w*h)q["validity"][i]=1;
  JSONValue record;record["lines"]=lines;record["rounds_ms"]=JSONValue(times);times.sort;record["median_ms"]=times[2];record["gc_bytes_per_round"]=allocated/5;record["result_pixel_bytes"]=12*w*h;record["work_payload_cap"]=37*w*h;record["request"]=q;record["output"]=output;records~=record;
 }
 writeln(JSONValue(records));
}
void main(string[] args)
{
 if(args.length==2&&args[1]=="--benchmark"){benchmark();return;}
 if(args.length==2){JSONValue[] result;foreach(q;parseJSON(readText(args[1])).array){const type=q["type"].str;if(type=="ubyte")result~=run!ubyte(q);else if(type=="ushort")result~=run!ushort(q);else if(type=="float")result~=run!float(q);else result~=run!double(q);}writeln(JSONValue(result));return;}
 contracts();writeln("WATERSHED_CONSUMER=PASS");
}
