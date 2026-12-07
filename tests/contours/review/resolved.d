module resolved_controls;
import imagery.contours;
import imagery.mask_topology : MaskInput;
import imagery.threshold : ThresholdInput,ThresholdMissing;
import imagery.raster_ops : RasterImageError;
import raster : RasterView,RasterLease,OwnedByteResource,PlaneByteLayout,Region2D,tryAdoptMallocResource,tryImportOwnedRaster;
import core.stdc.stdlib : malloc,free;
import std.exception : enforce;
import std.stdio : writeln;
import std.math : abs,isFinite;

RasterLease!T fixture(T)(size_t w,size_t h,T[] values) @trusted
{
 const bytes=w*h*T.sizeof;auto memory=cast(T*)malloc(bytes);enforce(memory !is null);memory[0..w*h]=values[];
 OwnedByteResource resource;if(!tryAdoptMallocResource(memory,bytes,resource)){free(memory);enforce(false);}
 RasterLease!T owner;enforce(tryImportOwnedRaster!T(resource,[PlaneByteLayout(0,w*T.sizeof,T.sizeof)],Region2D(0,0,w,h),owner).ok);return owner;
}
ContourLimits generous() @safe {return ContourLimits(1_000_000,4_000_000,100_000,10_000);}
void dump(ContourSet s) @safe
{
 foreach(i,p;s.paths){writeln(" path ",i," closed=",p.closed," count=",p.count," area=",p.signedArea," len=",p.length," parent=",p.parent," hole=",p.hole," border=",p.touchesDomainEdge," unknown=",p.touchesUnavailable);foreach(v;s.vertices[p.first..p.first+p.count])writeln("  ",v.x,",",v.y);}
}
void main() @safe
{
 foreach(inclusive;[false,true])
 {
  auto src=fixture!double(2,2,inclusive?[0.,-1.,-1.,-1.]:[0.,1.,1.,1.]);
  IsolineOptions opt;if(inclusive)opt.comparison=IsolineComparison.greaterEqual;
  auto r=src.view.tryIsolinesOwned(Region2D(0,0,2,2),ThresholdInput.init,opt,generous());
  enforce(r.hasValue);auto s=r.value();enforce(s.isValid&&s.paths.length==0&&s.vertices.length==0);
 }
 auto src=fixture!double(3,3,[1.,1.,1.,1.,-1.,1.,1.,0.,1.]);
 auto r=src.view.tryIsolinesOwned(Region2D(0,0,3,3),ThresholdInput.init,IsolineOptions.init,generous());
 enforce(r.hasValue);auto s=r.value();enforce(s.paths.length==1&&s.paths[0].closed&&s.paths[0].hole&&s.paths[0].signedArea== -.75&&s.paths[0].sourceSignedArea== -.75&&s.paths[0].count==5);
 writeln("PASS resolved controls: strict/inclusive collapsed point returns empty; unique equality boundary ring closed with area -0.75");
}
