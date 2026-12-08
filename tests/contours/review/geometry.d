module geometry_checks;
import imagery.contours;
import imagery.mask_topology : MaskInput;
import imagery.threshold : ThresholdInput,ThresholdMissing;
import imagery.raster_ops : RasterImageError;
import raster : RasterView,RasterLease,OwnedByteResource,PlaneByteLayout,Region2D,tryAdoptMallocResource,tryImportOwnedRaster;
import core.stdc.stdlib : malloc,free;
import std.exception : enforce;
import std.stdio : writeln;
import core.memory : GC;
import std.math : abs;
RasterLease!T fixture(T)(size_t w,size_t h,T[] values) @trusted
{
 const bytes=w*h*T.sizeof;auto memory=cast(T*)malloc(bytes);enforce(memory !is null);memory[0..w*h]=values[];
 OwnedByteResource resource;if(!tryAdoptMallocResource(memory,bytes,resource)){free(memory);enforce(false);}
 RasterLease!T owner;enforce(tryImportOwnedRaster!T(resource,[PlaneByteLayout(0,w*T.sizeof,T.sizeof)],Region2D(0,0,w,h),owner).ok);return owner;
}
ContourLimits generous() @safe{return ContourLimits(1_000_000,4_000_000,100_000,10_000);}
void main() @safe
{
 import imagery.contour_geometry : trySimplifyContoursOwned;
 import geo.point : Point2;
 import geo.simplification : douglasPeuckerWorkspaceSize;
 auto image=fixture!ubyte(3,3,[ubyte(1),1,1,1,0,1,1,1,1]);
 auto r=image.view.tryMaskContoursOwned(Region2D(0,0,3,3),MaskInput.init,generous());enforce(r.hasValue);auto src=r.value();
 size_t longest=0;foreach(p;src.paths)if(p.count>longest)longest=p.count;
 const work=src.vertices.length*ContourVertex.sizeof+src.paths.length*ContourPath.sizeof+longest*2*Point2!double.sizeof+douglasPeuckerWorkspaceSize(longest)*size_t.sizeof;
 auto lim=generous();lim.maxWorkBytes=work;
 auto s=src.trySimplifyContoursOwned(0.,lim);enforce(s.hasValue);auto simplified=s.value();
 enforce(simplified.geometry==ContourGeometry.simplified&&simplified.paths.length==2);
 foreach(p;simplified.paths)enforce(p.validity==ContourValidity.valid&&p.signedArea==p.sourceSignedArea&&p.length==p.sourceLength);
 const retained=simplified.payloadBytes;lim.maxResultBytes=retained;
 auto exact=src.trySimplifyContoursOwned(0.,lim);enforce(exact.hasValue);
 foreach(kind;0..4)
 {
  auto cap=lim;
  final switch(kind){case 0:--cap.maxResultBytes;break;case 1:--cap.maxWorkBytes;break;case 2:cap.maxVertices=simplified.vertices.length-1;break;case 3:cap.maxPaths=simplified.paths.length-1;break;}
  auto denied=src.trySimplifyContoursOwned(0.,cap);enforce(denied.hasError&&denied.error()==RasterImageError.budgetExceeded);
 }
 size_t calls=0;lim.cancelled=(){++calls;return false;};auto done=src.trySimplifyContoursOwned(0.,lim);enforce(done.hasValue);const queries=calls;
 foreach(stop;1..queries+1){size_t at=0;lim.cancelled=(){return ++at==stop;};auto denied=src.trySimplifyContoursOwned(0.,lim);enforce(denied.hasError&&denied.error()==RasterImageError.cancelled);}
 lim=generous();auto fallback=src.trySimplifyContoursOwned(1e6,lim);enforce(fallback.hasValue);auto original=fallback.value();enforce(original.vertices.length==src.vertices.length);
 auto blank=fixture!ubyte(1,1,[ubyte(0)]);auto empty=blank.view.tryMaskContoursOwned(Region2D(0,0,1,1),MaskInput.init,generous());enforce(empty.hasValue);auto es=empty.value();auto emptySimple=es.trySimplifyContoursOwned(0,ContourLimits.init);enforce(emptySimple.hasValue);auto er=emptySimple.value();enforce(er.isValid&&er.vertices.length==0&&er.paths.length==0);
 const points=simplified.vertices;const paths=simplified.paths;image=RasterLease!ubyte.init;r=typeof(r).init;src=ContourSet.init;s=typeof(s).init;exact=typeof(exact).init;done=typeof(done).init;simplified=ContourSet.init;GC.collect();enforce(points.length==10&&paths.length==2);
 writeln("PASS geometry budgets: exact work=",work," result=",retained,"; all four one-below caps; cancel queries=",queries,"; huge-tolerance fallback; empty zero-budget result; retained immutable arrays");
}
