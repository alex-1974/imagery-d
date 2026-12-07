module contracts;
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
void labels() @safe
{
 foreach(code;0..19683)
 {
  uint[9] a;auto k=code;foreach(ref v;a){v=k%3;k/=3;}
  auto src=fixture!uint(3,3,a[]);auto r=src.view.tryLabelContoursOwned(Region2D(0,0,3,3),0,generous());enforce(r.hasValue);auto s=r.value();
  foreach(label;1..3)
  {
   size_t area=0,perimeter=0;foreach(y;0..3)foreach(x;0..3)if(a[y*3+x]==label){++area;perimeter+=4;if(x&&a[y*3+x-1]==label)perimeter-=2;if(y&&a[(y-1)*3+x]==label)perimeter-=2;}
   double actualArea=0,actualLength=0;foreach(p;s.paths)if(p.label==label){actualArea+=p.signedArea;actualLength+=p.length;if(p.parent!=size_t.max)enforce(s.paths[p.parent].label==label&&abs(s.paths[p.parent].signedArea)>abs(p.signedArea));}
   enforce(actualArea==area&&actualLength==perimeter);
  }
 }
 writeln("PASS labels 19683: per-label exact area/perimeter and parent label/area");
}
void budgets() @safe
{
 writeln("ContourVertex.sizeof=",ContourVertex.sizeof," ContourPath.sizeof=",ContourPath.sizeof);
 auto src=fixture!ubyte(1,1,[ubyte(1)]);const result=5*ContourVertex.sizeof+ContourPath.sizeof;const work=21+4*(12+4+1)+result;
 auto lim=ContourLimits(result,work,5,1);
 auto ok=src.view.tryMaskContoursOwned(Region2D(0,0,1,1),MaskInput.init,lim);enforce(ok.hasValue);auto s=ok.value();enforce(s.payloadBytes==result);
 foreach(kind;0..4){auto small=lim;final switch(kind){case 0:--small.maxResultBytes;break;case 1:--small.maxWorkBytes;break;case 2:--small.maxVertices;break;case 3:--small.maxPaths;break;}auto r=src.view.tryMaskContoursOwned(Region2D(0,0,1,1),MaskInput.init,small);enforce(r.hasError&&r.error()==RasterImageError.budgetExceeded);}
 auto ramp=fixture!double(2,2,[0.,1.,0.,1.]);IsolineOptions opt;opt.level=.5;
 const sr=2*ContourVertex.sizeof+ContourPath.sizeof,sw=4*17+2*(ContourVertex.sizeof+2*uint.sizeof+2)+sr;
 auto sl=ContourLimits(sr,sw,2,1);auto so=ramp.view.tryIsolinesOwned(Region2D(0,0,2,2),ThresholdInput.init,opt,sl);enforce(so.hasValue);auto ss=so.value();enforce(ss.payloadBytes==sr);
 foreach(kind;0..4){auto small=sl;final switch(kind){case 0:--small.maxResultBytes;break;case 1:--small.maxWorkBytes;break;case 2:--small.maxVertices;break;case 3:--small.maxPaths;break;}auto r=ramp.view.tryIsolinesOwned(Region2D(0,0,2,2),ThresholdInput.init,opt,small);enforce(r.hasError&&r.error()==RasterImageError.budgetExceeded);}
 writeln("PASS exact budget boundaries: mask result=",result," work=",work," scalar result=",sr," work=",sw);
}
void cancelOwnership() @safe
{
 auto src=fixture!ubyte(3,3,[ubyte(1),1,1,1,0,1,1,1,1]);auto ramp=fixture!double(2,2,[0.,1.,0.,1.]);IsolineOptions opt;opt.level=.5;
 size_t calls=0;auto lim=generous();lim.cancelled=(){++calls;return false;};
 auto b=src.view.tryMaskContoursOwned(Region2D(0,0,3,3),MaskInput.init,lim);enforce(b.hasValue);auto saved=b.value();const maskQueries=calls;
 foreach(stop;1..maskQueries+1){size_t at=0;lim.cancelled=(){return ++at==stop;};auto r=src.view.tryMaskContoursOwned(Region2D(0,0,3,3),MaskInput.init,lim);enforce(r.hasError&&r.error()==RasterImageError.cancelled);}
 calls=0;lim.cancelled=(){++calls;return false;};auto r=ramp.view.tryIsolinesOwned(Region2D(0,0,2,2),ThresholdInput.init,opt,lim);enforce(r.hasValue);auto scalarSaved=r.value();const scalarQueries=calls;
 foreach(stop;1..scalarQueries+1){size_t at=0;lim.cancelled=(){return ++at==stop;};auto c=ramp.view.tryIsolinesOwned(Region2D(0,0,2,2),ThresholdInput.init,opt,lim);enforce(c.hasError&&c.error()==RasterImageError.cancelled);}
 lim.cancelled=(){throw new Exception("sentinel");return false;};bool threw=false;try{auto c=src.view.tryMaskContoursOwned(Region2D(0,0,3,3),MaskInput.init,lim);}catch(Exception ex){threw=ex.msg=="sentinel";}enforce(threw);
 threw=false;try{auto c=ramp.view.tryIsolinesOwned(Region2D(0,0,2,2),ThresholdInput.init,opt,lim);}catch(Exception ex){threw=ex.msg=="sentinel";}enforce(threw);
 auto retained=saved;auto vertices=scalarSaved.vertices;auto paths=scalarSaved.paths;
 b=typeof(b).init;r=typeof(r).init;src=RasterLease!ubyte.init;ramp=RasterLease!double.init;saved=ContourSet.init;scalarSaved=ContourSet.init;GC.collect();
 enforce(retained.paths.length==2&&retained.paths[0].signedArea==9&&retained.paths[1].signedArea== -1);enforce(vertices.length==2&&paths.length==1&&paths[0].length==1);
 writeln("PASS cancellation at each queried point: mask=",maskQueries," scalar=",scalarQueries,"; propagated exceptions; retained immutable arrays after source/result reset and GC");
}
void main() @safe {labels();budgets();cancelOwnership();}
