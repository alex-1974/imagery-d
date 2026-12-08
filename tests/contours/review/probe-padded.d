module probe_padded;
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
void binaryChecks() @safe
{
 foreach(bits;0..512)
 {
  ubyte[9] a;size_t cells=0,perimeter=0;
  foreach(i;0..9){a[i]=cast(ubyte)((bits>>i)&1);cells+=a[i];}
  foreach(y;0..3)foreach(x;0..3)if(a[y*3+x]){perimeter+=4;if(x&&a[y*3+x-1])perimeter-=2;if(y&&a[(y-1)*3+x])perimeter-=2;}
  auto src=fixture!ubyte(3,3,a[]);auto r=src.view.tryMaskContoursOwned(Region2D(0,0,3,3),MaskInput.init,generous());
  enforce(r.hasValue,"binary unexpected error");auto s=r.value();double area=0,length=0;
  foreach(p;s.paths)
  {
   enforce(p.closed&&p.count>=5);area+=p.signedArea;length+=p.length;
   const v=s.vertices[p.first..p.first+p.count];enforce(v[0].x==v[$-1].x&&v[0].y==v[$-1].y);
   double shoe=0;foreach(i;0..v.length-1){enforce(abs(v[i+1].x-v[i].x)+abs(v[i+1].y-v[i].y)==1);shoe+=v[i].x*v[i+1].y-v[i+1].x*v[i].y;}
   enforce(shoe/2==p.signedArea&&p.hole==(p.signedArea<0));
  }
  if(area!=cells||length!=perimeter){writeln("BINARY FAIL bits=",bits," area=",area," expected=",cells," len=",length," expected=",perimeter);dump(s);enforce(false);}
 }
 writeln("PASS binary 512: exact area, perimeter, closure, directed unit edges");
}
void scalarChecks() @safe
{
 size_t accepted=0,repeated=0,invalid=0;
 foreach(comparison;[IsolineComparison.greater,IsolineComparison.greaterEqual])foreach(connectivity;[IsolineConnectivity.four,IsolineConnectivity.eight])
 foreach(code;0..19683)
 {
  double[25] a=-2;auto k=code;bool positive=false;
  foreach(y;1..4)foreach(x;1..4){auto v=cast(int)(k%3)-1;k/=3;a[y*5+x]=v;positive|=v>0;}
  if(!positive)continue;
  auto src=fixture!double(5,5,a[]);IsolineOptions opt;opt.comparison=comparison;opt.high=connectivity;
  auto r=src.view.tryIsolinesOwned(Region2D(0,0,5,5),ThresholdInput.init,opt,generous());
  if(r.hasError){writeln("SCALAR ERROR code=",code," cmp=",comparison," high=",connectivity," error=",r.error());enforce(false);}
  auto s=r.value();++accepted;
  foreach(p;s.paths)
  {
   auto v=s.vertices[p.first..p.first+p.count];enforce(p.count>=(p.closed?4:2));size_t distinct=0;
   foreach(i,point;v){enforce(isFinite(point.x)&&isFinite(point.y)&&point.x>=0&&point.x<=4&&point.y>=0&&point.y<=4);bool seen=false;foreach(j;0..i)if(point.x==v[j].x&&point.y==v[j].y)seen=true;if(!seen)++distinct;}
   if(p.closed&&distinct<3){if(invalid++<4){writeln("FEWER THAN THREE DISTINCT code=",code," cmp=",comparison," high=",connectivity," distinct=",distinct);dump(s);}}
   if(distinct < p.count-(p.closed?1:0)){if(repeated++<4){writeln("NONCONSECUTIVE REPEAT code=",code," cmp=",comparison," high=",connectivity);dump(s);}}
   foreach(i;0..v.length-1)enforce(v[i].x!=v[i+1].x||v[i].y!=v[i+1].y);
  }
 }
 writeln("scalar exhaustive accepted=",accepted," paths with repeats=",repeated," degenerate closed=",invalid);
}
void main() @safe {binaryChecks();scalarChecks();}
