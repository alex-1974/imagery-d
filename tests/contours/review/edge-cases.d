module edge_cases;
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
 import std.math : ldexp,isFinite;
 uint[49] labels=1;
 foreach(y;1..6)foreach(x;1..6)labels[y*7+x]=0;
 foreach(y;2..5)foreach(x;2..5)labels[y*7+x]=1;labels[3*7+3]=0;
 auto image=fixture!uint(7,7,labels[]);auto rings=image.view.tryLabelContoursOwned(Region2D(0,0,7,7),0,generous());enforce(rings.hasValue);auto rs=rings.value();
 enforce(rs.paths.length==4);double[4] areas=[49.,-25,9,-1];foreach(i,p;rs.paths){enforce(p.signedArea==areas[i]);enforce(p.parent==(i?i-1:size_t.max));}
 auto src=fixture!ubyte(3,3,[ubyte(1),1,1,1,1,1,1,1,1]);auto valid=fixture!ubyte(3,3,[ubyte(1),1,1,1,0,1,1,1,1]);
 auto mr=src.view.tryMaskContoursOwned(Region2D(0,0,3,3),MaskInput.init,generous(),valid.view);enforce(mr.hasValue);auto mask=mr.value();enforce(mask.paths.length==2);
 enforce(mask.paths[0].touchesDomainEdge&&!mask.paths[0].touchesUnavailable&&mask.paths[1].touchesUnavailable&&!mask.paths[1].touchesDomainEdge&&mask.paths[1].parent==0);
 const tiny=ldexp(1.,-1074);
 double[3][] inputs=[[-double.max,double.max,0.],[-double.max,double.max,double.max/2],[-double.max,double.max,-double.max/2],[-double.min_normal,double.min_normal,0.],[0.,double.min_normal,double.min_normal/2],[-tiny,tiny,0.],[0.,2*tiny,tiny]];
 double[] expected=[.5,.75,.25,.5,.5,.5,.5];
 foreach(i,test;inputs)
 {
  auto ramp=fixture!double(2,2,[test[0],test[1],test[0],test[1]]);IsolineOptions opt;opt.level=test[2];auto r=ramp.view.tryIsolinesOwned(Region2D(0,0,2,2),ThresholdInput.init,opt,generous());enforce(r.hasValue);auto path=r.value();enforce(path.paths.length==1&&path.paths[0].count==2&&path.paths[0].length==1);
  foreach(v;path.vertices)enforce(isFinite(v.x)&&v.x==expected[i]);
 }
 double[16] offsets;foreach(y;0..4)foreach(x;0..4)offsets[y*4+x]=x;
 auto offsetSrc=fixture!double(4,4,offsets[]);IsolineOptions opt;opt.level=1.5;auto off=offsetSrc.view.tryIsolinesOwned(Region2D(1,1,2,2),ThresholdInput.init,opt,generous());enforce(off.hasValue);auto os=off.value();enforce(os.sourceRegion.x==1&&os.sourceRegion.y==1&&os.paths.length==1);foreach(v;os.vertices)enforce(v.x==1.5&&v.y>=1&&v.y<=2);
 auto missing=fixture!double(2,2,[0.,1.,0.,double.nan]);opt.level=.5;auto exc=missing.view.tryIsolinesOwned(Region2D(0,0,2,2),ThresholdInput.init,opt,generous());enforce(exc.hasValue);auto es=exc.value();enforce(es.paths.length==0);opt.missing=ThresholdMissing.reject;auto rej=missing.view.tryIsolinesOwned(Region2D(0,0,2,2),ThresholdInput.init,opt,generous());enforce(rej.hasError&&rej.error()==RasterImageError.invalidSample);
 writeln("PASS four nested rings/parents; availability flags; seven overflow/subnormal interpolation controls; offset ROI; NaN exclusion/rejection");
}
