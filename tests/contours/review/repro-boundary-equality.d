module repro_boundary_equality;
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
 auto src=fixture!double(3,3,[1.,1.,1.,1.,-1.,1.,1.,0.,1.]);
 IsolineOptions opt;opt.level=0;
 auto r=src.view.tryIsolinesOwned(Region2D(0,0,3,3),ThresholdInput.init,opt,generous());
 writeln("returned hasValue=",r.hasValue);
 if(r.hasValue)
 {
  auto s=r.value();dump(s);
  foreach(p;s.paths)
  {
   auto v=s.vertices[p.first..p.first+p.count];double shoe=0;
   foreach(i;0..v.length-1)shoe+=v[i].x*v[i+1].y-v[i+1].x*v[i].y;
   writeln("equalEndpoints=",v[0].x==v[$-1].x&&v[0].y==v[$-1].y," direct shoelace area=",shoe/2);
  }
 }
}
