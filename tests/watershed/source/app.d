module app;
import imagery.watershed;
import imagery.mask_topology : MaskConnectivity;
import imagery.threshold : ThresholdInput,ThresholdMissing;
import imagery.raster_ops : ImageOperationLimits,RasterImageError;
import imagery.result : Result;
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


private ImageOperationLimits limits() @safe{return ImageOperationLimits(64_000_000,256_000_000);}
private void contracts() @safe
{
 auto field=fixture!double(5,1);auto markers=fixture!uint(5,1);
 foreach(x;0..5){set(field,0,x,0,0.);set(markers,0,x,0,cast(uint)(x==0?7:x==4?11:0));}
 auto status=field.view.tryMarkerWatershedOwned(markers.view,Region2D(0,0,5,1),ThresholdInput.init,WatershedOptions.init,limits());enforce(status.hasValue);auto output=status.value();
 uint[5] expected=[7,7,7,11,11];foreach(x;0..5)enforce(get(output.view,0,x,0)==expected[x]);
 WatershedOptions options;options.lines=WatershedLinePolicy.blockConflicts;
 auto line=field.view.tryMarkerWatershedOwned(markers.view,Region2D(0,0,5,1),ThresholdInput.init,options,limits());enforce(line.hasValue);auto ridge=line.value();enforce(get(ridge.view,0,2,0)==0&&get(ridge.view,2,2,0)==1);
 writeln("WATERSHED_CONTRACTS=PASS");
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
void main(string[] args)
{
 if(args.length==2){JSONValue[] result;foreach(q;parseJSON(readText(args[1])).array){const type=q["type"].str;if(type=="ubyte")result~=run!ubyte(q);else if(type=="ushort")result~=run!ushort(q);else if(type=="float")result~=run!float(q);else result~=run!double(q);}writeln(JSONValue(result));return;}
 contracts();writeln("WATERSHED_CONSUMER=PASS");
}
