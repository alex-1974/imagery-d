module ranges_positive;
import imagery.ranges;
import raster : RasterView, RasterLease, Region2D;
import std.algorithm : map, filter, fold;
import std.range : iota, repeat;
import std.array : array;
import std.range.primitives : isRandomAccessRange, isInputRange;
import std.meta : AliasSeq;

static foreach (T; AliasSeq!(ubyte,ushort,float,double)) {
 static foreach (lifetime; [ImageRangeLifetime.borrowed,ImageRangeLifetime.retained]) {
  static assert(isRandomAccessRange!(ImageSamples!(T,lifetime)));
  static assert(isRandomAccessRange!(ImageRows!(T,lifetime)));
  static assert(isRandomAccessRange!(ImageTiles!(T,lifetime)));
 }
}
@safe nothrow @nogc double borrowed(scope RasterView!float input) {
 double total=0;
 const result=input.withImageSamples(0,Region2D(0,0,1,1),
  (scope ImageSamples!float values) @safe nothrow @nogc {
   total=values.save.map!(v=>cast(double)v).filter!(v=>v>=0).fold!"a+b"(0.0);
  });
 return total;
}
@safe void nested(scope RasterView!float input) {
 const rows=input.withImageRows(0,Region2D(0,0,1,1),(scope ImageRows!float rows) @safe {
  auto row=rows.front; auto tail=row[0..$];
  auto scopedRows=rows.array;
 });
 const tiles=input.withImageTiles(0,Region2D(0,0,1,1),2,2,(scope ImageTiles!float tiles) @safe {
  auto tile=tiles.front; auto saved=tiles.save;
 });
}
@safe nothrow @nogc ImageSamples!(float,ImageRangeLifetime.retained) retain(RasterLease!float owner) {
 ImageRows!(float,ImageRangeLifetime.retained) rows;
 const status=owner.tryRetainImageRows(0,Region2D(0,0,1,1),rows);
 if(status.hasError)return typeof(return).init;
 return rows.front.save;
}
@safe void rangeInputs() {
 float[4] destination;
 auto input=iota(0,4).map!(v=>cast(float)v);
 const copied=input.tryCopyImageSamples(destination[]);
 static assert(!__traits(compiles, 1.0f.repeat().tryCopyImageSamples(destination[])));
 static assert(!__traits(compiles, destination.withImageSamples(0,Region2D.init,(int x){})));
 ImageSamples!float readOnly;
 static assert(!__traits(compiles, readOnly.front=1.0f));
 static assert(!__traits(compiles, ImageSamples!(float,cast(ImageRangeLifetime)2)));
 static assert(!__traits(compiles, RasterView!float.init.withImageSamples(0,Region2D.init,
   (scope ImageSamples!float values) @safe { return false; })));
 static assert(!__traits(compiles, readOnly[0]=1.0f));
 static assert(!__traits(compiles, (RasterView!float).init.tryRetainImageSamples(0,Region2D.init,readOnly)));
}
