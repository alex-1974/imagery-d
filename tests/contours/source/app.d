module app;
import imagery.contours;
import imagery.contour_geometry : trySimplifyContoursOwned;
import imagery.threshold : ThresholdInput,ThresholdMissing;
import imagery.result : Result;
import imagery.raster_ops : RasterImageError;
import imagery.mask_topology : MaskInput;
import raster : RasterView,RasterLease,OwnedByteResource,PlaneByteLayout,Region2D,tryAdoptMallocResource,tryImportOwnedRaster;
import std.exception : enforce;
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

private ContourLimits limits() @safe{return ContourLimits(64_000_000,256_000_000,1_000_000,100_000);}
private void contracts() @safe
{
 auto source=fixture!ubyte(3,3);foreach(y;0..3)foreach(x;0..3)set(source,0,x,y,cast(ubyte)255);set(source,0,1,1,cast(ubyte)0);
 auto status=source.view.tryMaskContoursOwned(Region2D(0,0,3,3),MaskInput.init,limits());enforce(status.hasValue);auto contours=status.value();
 enforce(contours.paths.length==2);double area=0,length=0;foreach(p;contours.paths){area+=p.signedArea;length+=p.length;enforce(p.closed);enforce(contours.vertices[p.first].x==contours.vertices[p.first+p.count-1].x);}
 enforce(area==8&&length==16);enforce(contours.paths[1].hole&&contours.paths[1].parent==0);
 auto simplified=contours.trySimplifyContoursOwned(.2,limits());
 version(ContourGeometryTest){enforce(simplified.hasValue);enforce(simplified.value().paths.length==2&&simplified.value().paths[0].validity==ContourValidity.valid);}
 else enforce(simplified.hasError&&simplified.error()==RasterImageError.invalidParameter);
 auto copied=contours;source=RasterLease!ubyte.init;status=typeof(status).init;enforce(copied.paths.length==2);
 auto diagonal=fixture!ubyte(2,2);set(diagonal,0,0,0,cast(ubyte)255);set(diagonal,0,1,1,cast(ubyte)255);set(diagonal,0,1,0,cast(ubyte)0);set(diagonal,0,0,1,cast(ubyte)0);
 auto split=diagonal.view.tryMaskContoursOwned(Region2D(0,0,2,2),MaskInput.init,limits());enforce(split.hasValue);auto rings=split.value();enforce(rings.paths.length==2&&rings.paths[0].signedArea==1&&rings.paths[1].signedArea==1);
 auto cap=limits();cap.maxVertices=1;enforce(diagonal.view.tryMaskContoursOwned(Region2D(0,0,2,2),MaskInput.init,cap).error()==RasterImageError.budgetExceeded);
 cap=limits();cap.cancelled=() @safe{return true;};enforce(diagonal.view.tryMaskContoursOwned(Region2D(0,0,2,2),MaskInput.init,cap).error()==RasterImageError.cancelled);
 auto ramp=fixture!double(2,2);set(ramp,0,0,0,0.);set(ramp,0,1,0,1.);set(ramp,0,0,1,0.);set(ramp,0,1,1,1.);
 IsolineOptions iso;iso.level=.5;auto line=ramp.view.tryIsolinesOwned(Region2D(0,0,2,2),ThresholdInput.init,iso,limits());enforce(line.hasValue);auto curve=line.value();enforce(curve.paths.length==1&&!curve.paths[0].closed&&curve.paths[0].length==1);
 iso.level=1.;iso.comparison=IsolineComparison.greaterEqual;auto equal=ramp.view.tryIsolinesOwned(Region2D(0,0,2,2),ThresholdInput.init,iso,limits());enforce(equal.hasValue);
 auto point=fixture!double(2,2);set(point,0,0,0,0.);set(point,0,1,0,0.);set(point,0,0,1,0.);set(point,0,1,1,1.);
 auto degenerate=point.view.tryIsolinesOwned(Region2D(0,0,2,2),ThresholdInput.init,iso,limits());enforce(degenerate.hasValue&&degenerate.value().paths.length==0);
 auto tight=limits();tight.maxResultBytes=copied.payloadBytes-1;// Exact result cap of the retained 3x3 donut, before fixture allocation below.
 auto original=fixture!ubyte(3,3);foreach(y;0..3)foreach(x;0..3)set(original,0,x,y,cast(ubyte)(x==1&&y==1?0:255));
 enforce(original.view.tryMaskContoursOwned(Region2D(0,0,3,3),MaskInput.init,tight).error()==RasterImageError.budgetExceeded);
 tight=limits();tight.maxPaths=1;enforce(original.view.tryMaskContoursOwned(Region2D(0,0,3,3),MaskInput.init,tight).error()==RasterImageError.budgetExceeded);
 tight=limits();tight.maxWorkBytes=0;enforce(original.view.tryMaskContoursOwned(Region2D(0,0,3,3),MaskInput.init,tight).error()==RasterImageError.budgetExceeded);
 iso=IsolineOptions.init;iso.level=0;
 foreach(y;0..2){set(ramp,0,0,y,-1.7e308);set(ramp,0,1,y,1.7e308);}
 auto extreme=ramp.view.tryIsolinesOwned(Region2D(0,0,2,2),ThresholdInput.init,iso,limits());enforce(extreme.hasValue&&extreme.value().vertices[0].x==.5&&extreme.value().vertices[1].x==.5);
 set(ramp,0,0,0,double.nan);iso.missing=ThresholdMissing.reject;
 enforce(ramp.view.tryIsolinesOwned(Region2D(0,0,2,2),ThresholdInput.init,iso,limits()).error()==RasterImageError.invalidSample);
 iso.missing=ThresholdMissing.exclude;auto unknown=ramp.view.tryIsolinesOwned(Region2D(0,0,2,2),ThresholdInput.init,iso,limits());enforce(unknown.hasValue&&unknown.value().paths.length==0);
 version(ContourGeometryTest)
 {
  auto geometry=simplified.value();enforce(geometry.trySimplifyContoursOwned(.1,limits()).error()==RasterImageError.invalidParameter);
  tight=limits();tight.maxWorkBytes=0;enforce(copied.trySimplifyContoursOwned(.1,tight).error()==RasterImageError.budgetExceeded);
  tight=limits();tight.cancelled=() @safe{return true;};enforce(copied.trySimplifyContoursOwned(.1,tight).error()==RasterImageError.cancelled);
 }
 writeln("CONTOUR_CONTRACTS=PASS");
}
private JSONValue serialized(ref Result!(ContourSet,RasterImageError) status)
{
 if(status.hasError)return JSONValue(["error":JSONValue(to!string(status.error()))]);auto contours=status.value();JSONValue[] paths;
 foreach(p;contours.paths)
 {
  JSONValue r;r["validity"]=JSONValue(to!string(p.validity));r["sourceArea"]=JSONValue(p.sourceSignedArea);r["sourceLength"]=JSONValue(p.sourceLength);r["label"]=JSONValue(p.label);r["area"]=JSONValue(p.signedArea);r["length"]=JSONValue(p.length);r["hole"]=JSONValue(p.hole);r["closed"]=JSONValue(p.closed);r["parent"]=JSONValue(p.parent==size_t.max?-1:cast(long)p.parent);r["border"]=JSONValue(p.touchesDomainEdge);r["unknown"]=JSONValue(p.touchesUnavailable);
  JSONValue[] vertices;foreach(v;contours.vertices[p.first..p.first+p.count])vertices~=JSONValue([v.x,v.y]);r["vertices"]=JSONValue(vertices);paths~=r;
 }
 return JSONValue(["paths":JSONValue(paths)]);
}
private JSONValue finish(ref Result!(ContourSet,RasterImageError) status,JSONValue q)
{
 if("tolerance" in q.object&&status.hasValue)
 {
  auto simplified=status.value().trySimplifyContoursOwned(q["tolerance"].get!double,limits());auto result=serialized(simplified);result["original"]=serialized(status);return result;
 }
 return serialized(status);
}
private JSONValue run(T)(JSONValue q)
{
 const w=q["w"].integer,h=q["h"].integer,layout=q["layout"].integer;auto source=fixture!T(w,h,1,(layout&1)==0,(layout&2)!=0,(layout&4)!=0);auto valid=fixture!ubyte(w,h);
 foreach(y;0..h)foreach(x;0..w){const i=y*w+x;set(source,0,x,y,cast(T)q["values"][i].get!double);set(valid,0,x,y,cast(ubyte)q["validity"][i].integer);}
 auto a=q["roi"].array;const roi=Region2D(a[0].integer,a[1].integer,a[2].integer,a[3].integer);
 if("scalar" in q.object&&q["scalar"].boolean)
 {
  ThresholdInput input;IsolineOptions options;options.level=q["level"].get!double;
  if("inclusive" in q.object&&q["inclusive"].boolean)options.comparison=IsolineComparison.greaterEqual;
  if("eight" in q.object&&q["eight"].boolean)options.high=IsolineConnectivity.eight;
  if("reject" in q.object&&q["reject"].boolean)options.missing=ThresholdMissing.reject;
  static if(!is(T==uint)){auto r=source.view.tryIsolinesOwned(roi,input,options,limits(),valid.view);return finish(r,q);}
 }
 static if(is(T==ubyte)){auto r=source.view.tryMaskContoursOwned(roi,MaskInput.init,limits(),valid.view);return finish(r,q);}
 else static if(is(T==uint)){auto r=source.view.tryLabelContoursOwned(roi,0,limits(),valid.view);return finish(r,q);}
 else assert(0,"scalar request required");
}
private void benchmark()
{
 import core.time : MonoTime;import core.memory : GC;import std.algorithm : sort;
 enum w=128,h=96;auto mask=fixture!ubyte(w,h);auto labels=fixture!uint(w,h);auto field=fixture!double(w,h);
 foreach(y;0..h)foreach(x;0..w)
 {
  const xx=x%32,yy=y%24;const member=xx>=5&&xx<=25&&yy>=4&&yy<=20&&!(xx>=14&&xx<=16&&yy>=11&&yy<=13);
  set(mask,0,x,y,cast(ubyte)(member?255:0));set(labels,0,x,y,cast(uint)(member?1+x/32+4*(y/24):0));
  set(field,0,x,y,(cast(double)x-64)*(cast(double)x-64)+(cast(double)y-48)*(cast(double)y-48));
 }
 const roi=Region2D(0,0,w,h);IsolineOptions options;options.level=400.5;
 auto originalStatus=mask.view.tryMaskContoursOwned(roi,MaskInput.init,limits());enforce(originalStatus.hasValue);auto original=originalStatus.value();
 auto apply(string kind)
 {
  if(kind=="mask")return mask.view.tryMaskContoursOwned(roi,MaskInput.init,limits());
  if(kind=="labels")return labels.view.tryLabelContoursOwned(roi,0,limits());
  if(kind=="isoline")return field.view.tryIsolinesOwned(roi,ThresholdInput.init,options,limits());
  return original.trySimplifyContoursOwned(.8,limits());
 }
 JSONValue[] records;
 foreach(kind;["mask","labels","isoline","geometry"])
 {
  version(ContourGeometryTest){}else if(kind=="geometry")continue;
  double[] times;size_t allocated;JSONValue output;ContourSet kept;
  foreach(round;0..8)
  {
   GC.collect();const before=GC.stats.allocatedInCurrentThread,start=MonoTime.currTime;
   auto status=apply(kind);enforce(status.hasValue);const elapsed=(MonoTime.currTime-start).total!"nsecs"/1e6;
   const used=GC.stats.allocatedInCurrentThread-before;if(round>=3){times~=elapsed;allocated+=used;}if(round==7){output=serialized(status);kept=status.value();}
  }
  JSONValue[] values;foreach(y;0..h)foreach(x;0..w)values~=JSONValue(kind=="isoline"?get(field.view,0,x,y):kind=="labels"?cast(double)get(labels.view,0,x,y):cast(double)get(mask.view,0,x,y));
  JSONValue q;q["w"]=w;q["h"]=h;q["roi"]=JSONValue([0,0,w,h]);q["layout"]=0;q["values"]=JSONValue(values);q["validity"]=JSONValue(new int[w*h]);foreach(i;0..w*h)q["validity"][i]=1;
  q["scalar"]=kind=="isoline";q["labels"]=kind=="labels";q["level"]=400.5;if(kind=="geometry")q["tolerance"]=.8;
  JSONValue record;record["kind"]=kind;record["rounds_ms"]=JSONValue(times);times.sort;record["median_ms"]=times[2];record["gc_bytes_per_round"]=allocated/5;
  record["result_payload_bytes"]=kept.payloadBytes;record["paths"]=kept.paths.length;record["vertices"]=kept.vertices.length;record["source_pixel_bytes"]=(w+3)*h*(kind=="isoline"?double.sizeof:kind=="labels"?uint.sizeof:ubyte.sizeof);
  record["retained_geometry_input_bytes"]=kind=="geometry"?original.payloadBytes:0;record["output"]=output;record["request"]=q;records~=record;
 }
 writeln(JSONValue(records));
}
void main(string[] args)
{
 if(args.length==2&&args[1]=="--benchmark"){benchmark();return;}
 if(args.length==2){JSONValue[] result;foreach(q;parseJSON(readText(args[1])).array)
 {
  if("scalar" in q.object&&q["scalar"].boolean)
  {
   const type=("type" in q.object)?q["type"].str:"double";
   if(type=="ubyte")result~=run!ubyte(q);else if(type=="ushort")result~=run!ushort(q);else if(type=="float")result~=run!float(q);else result~=run!double(q);
  }
  else result~=q["labels"].boolean?run!uint(q):run!ubyte(q);
 }writeln(JSONValue(result));return;}
 contracts();writeln("CONTOUR_CONSUMER=PASS");
}
