/++
Extract ordered pixel boundaries or scalar level curves from a complete image domain.
Start with `tryMaskContoursOwned` or `tryLabelContoursOwned` for polygonal cell
boundaries. `tryIsolinesOwned` follows measurements on pixel centers. Results own
immutable geometry; they do not borrow source pixels or introduce a raster owner.

Coordinates:
All coordinates are source-view pixel coordinates with downward y. Cell edges
lie half a pixel from integer centers. Every cell ring repeats its first vertex;
positive signed area is a clockwise exterior, negative area a hole of that label.
Four-connected interiors split diagonal contacts; rings may touch at vertices.
A fixed ROI is the complete domain, not a halo-independent viewport crop.
+/
module imagery.contours;
import imagery.raster_ops : RasterImageError,preflight;
import imagery.mask_topology : MaskInput,physicalHypot;
import imagery.threshold : ThresholdInput,ThresholdMissing,inputValid,measurement;
import imagery.result : Result;
import raster : RasterView,Region2D;
import std.math : isFinite,abs;
import std.algorithm : min,max,sort,reverse;
@safe:
private alias Status=Result!(void,RasterImageError);
private enum absent=uint.max;
private enum coordinateLimit=1UL<<24;

/// One source-view pixel coordinate; `.init` is invalid (NaN components).
struct ContourVertex
{
    /// Horizontal center-grid coordinate, in pixels.
    double x;
    /// Vertical center-grid coordinate, in pixels; increases downward.
    double y;
}
/// Coordinate/edge interpretation; `.init` describes exact cell boundaries.
enum ContourGeometry : ubyte
{
    /// Axis-aligned pixel-cell edges, half a pixel from sample centers.
    pixelCells,
    /// Straight marching-square segments between interpolated center-grid samples.
    scalarLevel,
    /// A subset of extraction vertices joined by approximate straight segments.
    simplified
}
/// Individual closed-ring validation; `.init` makes no geometric validity claim.
enum ContourValidity : ubyte
{
    /// Not tested by a general geometric validator.
    notChecked,
    /// Individual ring passes the selected geometric validator; not full polygon topology.
    valid,
    /// Individual ring fails validation; source contour/provenance remains visible.
    invalid
}
/// One ordered path descriptor; `.init` is an empty nonclosed descriptor.
struct ContourPath
{
    /// First index in ContourSet.vertices.
    size_t first;
    /// Stored vertices, including one repeated closure vertex when closed.
    size_t count;
    /// Smallest containing ring of the same label, or size_t.max; source hierarchy for simplified output.
    size_t parent=size_t.max;
    /// Source label; binary masks and scalar curves use synthetic label one.
    uint label;
    /// Last stored point repeats the first; open scalar paths are false.
    bool closed;
    /// Negative signed area: interior exclusion of this label, possibly another label.
    bool hole;
    /// Path meets the explicitly bounded analysis domain edge.
    bool touchesDomainEdge;
    /// Path meets unavailable support; exclusion is not observed background.
    bool touchesUnavailable;
    /// General individual-ring result, independent of successful extraction.
    ContourValidity validity=ContourValidity.notChecked;
    /// Current signed polygon area in square pixels; zero for open paths.
    double signedArea=0;
    /// Current Euclidean path length in pixels.
    double length=0;
    /// Original extraction signed area, retained when simplifying.
    double sourceSignedArea=0;
    /// Original extraction length, retained when simplifying.
    double sourceLength=0;
    /// Minimum geometric x; NaN for the empty descriptor.
    double left;
    /// Minimum geometric y.
    double top;
    /// Maximum geometric x.
    double right;
    /// Maximum geometric y.
    double bottom;
}
/// Immutable geometry with source metadata; `.init` is invalid, copies share immutable data.
struct ContourSet
{
    private immutable(ContourVertex)[] points;
    private immutable(ContourPath)[] records;
    private Region2D roi;
    private ContourGeometry model;
    private double level=0;
    private this(immutable(ContourVertex)[] p,immutable(ContourPath)[] r,Region2D region,ContourGeometry geometry,double iso)
    {points=p;records=r;roi=region;model=geometry;level=iso;}
    /// Inspect domain admission. Returns: True for a successful extraction, even with no paths.
    bool isValid() const pure nothrow @nogc{return !roi.empty;}
    /// Retain immutable coordinates without a source borrow. Returns: All stored vertices.
    immutable(ContourVertex)[] vertices() const pure nothrow @nogc{return points;}
    /// Retain immutable descriptors. Returns: Path ranges/provenance into vertices.
    immutable(ContourPath)[] paths() const pure nothrow @nogc{return records;}
    /// Inspect extraction extent. Returns: Complete ROI in source-view coordinates.
    Region2D sourceRegion() const pure nothrow @nogc{return roi;}
    /// Inspect geometric model. Returns: Cell, scalar or simplified interpretation.
    ContourGeometry geometry() const pure nothrow @nogc{return model;}
    /// Inspect scalar threshold. Returns: Supplied scalar level; zero for cell extraction.
    double scalarLevel() const pure nothrow @nogc{return level;}
    /// Measure retained arrays. Returns: Vertex/descriptor bytes, excluding metadata/allocator overhead.
    size_t payloadBytes() const pure nothrow @nogc{return points.length*ContourVertex.sizeof+records.length*ContourPath.sizeof;}
    package(imagery) static ContourSet own(scope const(ContourVertex)[] p,scope const(ContourPath)[] r,Region2D region,ContourGeometry geometry,double iso=0)
    {return ContourSet(p.idup,r.idup,region,geometry,iso);}
}
/// Compose mask rings, label provenance and scalar curves with UFCS.
@system unittest
{
import imagery.contours;
import imagery.contour_geometry : trySimplifyContoursOwned;
import imagery.mask_topology : MaskInput;
import imagery.threshold : ThresholdInput;
import imagery.raster_ops : RasterImageError;
import raster : RasterLease,OwnedByteResource,PlaneByteLayout,Region2D,
    tryAdoptMallocResource,tryImportOwnedRaster;
import core.stdc.stdlib : malloc,free;
import std.exception : enforce;

RasterLease!T fixture(T)(T foreground) @trusted
{
    // Example setup only: 25 initialized elements; validated layout adopts the block.
    auto memory=cast(T*)malloc(25*T.sizeof);enforce(memory !is null);memory[0..25]=0;
    foreach(y;1..4)foreach(x;1..4)if(x!=2||y!=2)memory[y*5+x]=foreground;
    OwnedByteResource backing;
    if(!tryAdoptMallocResource(memory,25*T.sizeof,backing)){free(memory);enforce(false);}
    RasterLease!T owner;
    enforce(tryImportOwnedRaster!T(backing,[PlaneByteLayout(0,5*T.sizeof,T.sizeof)],
        Region2D(0,0,5,5),owner).ok);
    return owner;
}

    auto source=fixture!ubyte(255);auto labels=fixture!uint(7);
    const roi=Region2D(1,1,3,3);auto limits=ContourLimits(65536,262144,4096,256);
    auto status=source.view.tryMaskContoursOwned(roi,MaskInput.init,limits);
    enforce(status.hasValue);auto rings=status.value();
    enforce(rings.paths.length==2&&rings.paths[0].signedArea==9&&rings.paths[1].signedArea==-1);
    enforce(rings.paths[1].hole&&rings.paths[1].parent==0&&rings.vertices[0].x==.5);
    auto labeled=labels.view.tryLabelContoursOwned(roi,0,limits);
    enforce(labeled.hasValue&&labeled.value().paths[0].label==7);
    IsolineOptions options;options.level=128;
    auto level=source.view.tryIsolinesOwned(roi,ThresholdInput.init,options,limits);
    enforce(level.hasValue&&level.value().paths.length==1&&level.value().paths[0].closed);
    auto adapted=rings.trySimplifyContoursOwned(.2,limits);
    if(adapted.hasValue)enforce(adapted.value().paths[0].validity==ContourValidity.valid);
    else enforce(adapted.error()==RasterImageError.invalidParameter); // disabled no-io configuration
    source=RasterLease!ubyte.init;labels=RasterLease!uint.init;
    enforce(rings.paths[0].sourceSignedArea+rings.paths[1].sourceSignedArea==8);
}

/// Bound explicit geometry construction; `.init` admits no allocation/output.
struct ContourLimits
{
    /// Newly retained immutable vertex/descriptor bytes.
    size_t maxResultBytes;
    /// Explicit live dynamic snapshots/maps/staging/workspace bytes; excludes result arrays.
    size_t maxWorkBytes;
    /// Maximum emitted vertices, including repeated closing vertices.
    size_t maxVertices;
    /// Maximum emitted paths, including holes and disconnected same-label components.
    size_t maxPaths;
    /// Borrowed synchronous cooperative cancellation query.
    bool delegate() @safe cancelled;
}
package(imagery) bool contourStopped(scope ContourLimits limits)
{return limits.cancelled !is null&&limits.cancelled();}
package(imagery) bool contourBytes(ref size_t total,size_t count,size_t item) pure nothrow @nogc
{if(!item)return true;if(count>size_t.max/item||count*item>size_t.max-total)return false;total+=count*item;return true;}
private struct Domain
{
    Region2D roi;
    uint[] label;
    ubyte[] valid;
}
private Status snapshot(T)(scope RasterView!T source,Region2D roi,size_t plane,size_t internal,
    bool binary,scope RasterView!ubyte validity,scope ContourLimits limits,out Domain domain)
{
    const check=preflight(source,roi,validity);if(check.hasError)return check;
    if(plane>=source.planeCount||(internal!=size_t.max&&internal>=source.planeCount))return Status.failure(RasterImageError.invalidChannels);
    if(roi.width>coordinateLimit||roi.height>coordinateLimit||roi.x>coordinateLimit-roi.width||roi.y>coordinateLimit-roi.height)
        return Status.failure(RasterImageError.invalidRegion);
    const n=roi.width*roi.height;if(n>(uint.max-1)/4)return Status.failure(RasterImageError.budgetExceeded);
    if(n>limits.maxWorkBytes/5)return Status.failure(RasterImageError.budgetExceeded);
    if(contourStopped(limits))return Status.failure(RasterImageError.cancelled);
    domain.roi=roi;domain.label=new uint[n];domain.valid=new ubyte[n];
    foreach(y;0..roi.height)
    {
        if(contourStopped(limits))return Status.failure(RasterImageError.cancelled);
        foreach(x;0..roi.width)
        {
            T value,available=1;
            if(!source.trySample(plane,roi.x+x,roi.y+y,value)||(internal!=size_t.max&&!source.trySample(internal,roi.x+x,roi.y+y,available)))return Status.failure(RasterImageError.sampleFailure);
            ubyte external=1;if(validity.planeCount&&!validity.trySample(0,roi.x+x,roi.y+y,external))return Status.failure(RasterImageError.sampleFailure);
            const i=y*roi.width+x;domain.valid[i]=cast(ubyte)(available!=0&&external!=0);domain.label[i]=domain.valid[i]?(binary?cast(uint)(value!=0):cast(uint)value):0;
        }
    }
    return Status.success();
}
private struct Edge
{
    uint cell;
    ubyte side;
    ubyte flags;
    uint label;
}
private bool boundary(scope Domain d,size_t x,size_t y,uint side,out ubyte flags) pure nothrow @nogc
{
    const w=d.roi.width,h=d.roi.height;flags=0;long nx=cast(long)x,ny=cast(long)y;
    final switch(side){case 0:--ny;break;case 1:++nx;break;case 2:++ny;break;case 3:--nx;break;}
    if(nx<0||ny<0||nx>=w||ny>=h){flags=1;return true;}
    const neighbor=cast(size_t)ny*w+cast(size_t)nx;
    if(!d.valid[neighbor]){flags=2;return true;}
    return d.label[neighbor]!=d.label[y*w+x];
}
private void start(Edge edge,size_t w,out size_t x,out size_t y) pure nothrow @nogc
{x=edge.cell%w;y=edge.cell/w;if(edge.side==1||edge.side==2)++x;if(edge.side==2||edge.side==3)++y;}
private uint outgoing(scope const(uint)[] slots,size_t w,size_t h,size_t x,size_t y,uint direction) pure nothrow @nogc
{
    final switch(direction)
    {
        case 0:return x<w&&y<h?slots[4*(y*w+x)]:absent;
        case 1:return x>0&&y<h?slots[4*(y*w+x-1)+1]:absent;
        case 2:return x>0&&y>0?slots[4*((y-1)*w+x-1)+2]:absent;
        case 3:return x<w&&y>0?slots[4*((y-1)*w+x)+3]:absent;
    }
}
private bool contains(scope const(ContourVertex)[] p,double x,double y) pure nothrow @nogc
{
    // Cell contours have half-integer axis-aligned edges. The query lies on
    // a quarter grid strictly away from them, so no rounded predicate is used.
    bool inside=false;
    foreach(i;0..p.length-1)if(p[i].x==p[i+1].x&&p[i].x>x&&((p[i].y>y)!=(p[i+1].y>y)))inside=!inside;
    return inside;
}
private Result!(ContourSet,RasterImageError) cellContours(scope Domain d,scope ContourLimits limits)
{
    alias R=Result!(ContourSet,RasterImageError);const w=d.roi.width,h=d.roi.height,n=w*h;size_t e=0;
    foreach(y;0..h){if(contourStopped(limits))return R.failure(RasterImageError.cancelled);foreach(x;0..w)if(d.label[y*w+x])foreach(uint side;0..4){ubyte flags;if(boundary(d,x,y,side,flags))++e;}}
    if(!e){if(contourStopped(limits))return R.failure(RasterImageError.cancelled);return R.success(ContourSet.own(null,null,d.roi,ContourGeometry.pixelCells));}
    if(e>uint.max-1||e>limits.maxVertices)return R.failure(RasterImageError.budgetExceeded);
    size_t work=0;if(!contourBytes(work,n,21)||!contourBytes(work,e,Edge.sizeof+uint.sizeof+1)||work>limits.maxWorkBytes)return R.failure(RasterImageError.budgetExceeded);
    auto slots=new uint[n*4];slots[]=absent;auto edges=new Edge[e];auto next=new uint[e];auto seen=new ubyte[e];size_t used=0;
    foreach(y;0..h){if(contourStopped(limits))return R.failure(RasterImageError.cancelled);foreach(x;0..w)if(d.label[y*w+x])foreach(uint side;0..4){ubyte flags;if(boundary(d,x,y,side,flags)){slots[4*(y*w+x)+side]=cast(uint)used;edges[used++]=Edge(cast(uint)(y*w+x),cast(ubyte)side,flags,d.label[y*w+x]);}}}
    foreach(i,edge;edges)
    {
        if(i%256==0&&contourStopped(limits))return R.failure(RasterImageError.cancelled);
        size_t x,y;start(edge,w,x,y);final switch(edge.side){case 0:++x;break;case 1:++y;break;case 2:--x;break;case 3:--y;break;}
        next[i]=absent;
        foreach(turn;[1U,0U,3U,2U]){const candidate=outgoing(slots,w,h,x,y,(edge.side+turn)%4);if(candidate!=absent&&edges[candidate].label==edge.label){next[i]=candidate;break;}}
        if(next[i]==absent)return R.failure(RasterImageError.sampleFailure);
    }
    size_t paths=0;
    foreach(i;0..e)if(!seen[i])
    {
        if(contourStopped(limits))return R.failure(RasterImageError.cancelled);
        ++paths;uint cursor=cast(uint)i;
        size_t steps=0;
        do {if(steps++%256==0&&contourStopped(limits))return R.failure(RasterImageError.cancelled);if(seen[cursor])return R.failure(RasterImageError.sampleFailure);seen[cursor]=1;cursor=next[cursor];}while(cursor!=i);
    }
    if(paths>limits.maxPaths||e>limits.maxVertices-paths)return R.failure(RasterImageError.budgetExceeded);
    size_t bytes=0;if(!contourBytes(bytes,e+paths,ContourVertex.sizeof)||!contourBytes(bytes,paths,ContourPath.sizeof))return R.failure(RasterImageError.budgetExceeded);
    if(bytes>limits.maxResultBytes||!contourBytes(work,1,bytes)||work>limits.maxWorkBytes)return R.failure(RasterImageError.budgetExceeded);
    auto points=new ContourVertex[e+paths];auto records=new ContourPath[paths];seen[]=0;size_t pointCount=0,pathCount=0;
    foreach(i;0..e)if(!seen[i])
    {
        if(contourStopped(limits))return R.failure(RasterImageError.cancelled);
        ContourPath path;path.first=pointCount;path.label=edges[i].label;path.closed=true;long area=0;uint cursor=cast(uint)i;
        do
        {
            if((pointCount-path.first)%256==0&&contourStopped(limits))return R.failure(RasterImageError.cancelled);
            const edge=edges[cursor];size_t x,y;start(edge,w,x,y);
            points[pointCount++]=ContourVertex(d.roi.x+x-.5,d.roi.y+y-.5);
            if(edge.side==1)area+=cast(long)x;else if(edge.side==3)area-=cast(long)x;
            path.touchesDomainEdge|=(edge.flags&1)!=0;path.touchesUnavailable|=(edge.flags&2)!=0;seen[cursor]=1;cursor=next[cursor];
        }while(cursor!=i);
        const end=pointCount;size_t first=path.first;foreach(k;path.first+1..end)if(points[k].y<points[first].y||(points[k].y==points[first].y&&points[k].x<points[first].x))first=k;
        if(first!=path.first){points[path.first..first].reverse;points[first..end].reverse;points[path.first..end].reverse;}
        points[pointCount++]=points[path.first];path.count=pointCount-path.first;path.length=path.sourceLength=path.count-1;path.signedArea=path.sourceSignedArea=cast(double)area;path.hole=area<0;
        path.left=path.right=points[path.first].x;path.top=path.bottom=points[path.first].y;
        foreach(v;points[path.first..pointCount]){path.left=min(path.left,v.x);path.right=max(path.right,v.x);path.top=min(path.top,v.y);path.bottom=max(path.bottom,v.y);}records[pathCount++]=path;
    }
    records.sort!((a,b)=>a.label!=b.label?a.label<b.label:a.top!=b.top?a.top<b.top:a.left!=b.left?a.left<b.left:a.hole!=b.hole?!a.hole:a.signedArea>b.signedArea);
    foreach(i,ref path;records)
    {
        if(contourStopped(limits))return R.failure(RasterImageError.cancelled);
        const a=points[path.first],b=points[path.first+1];const side=path.hole?-1.:1.;
        const qx=(a.x+b.x)/2-side*(b.y-a.y)*.25,qy=(a.y+b.y)/2+side*(b.x-a.x)*.25;
        double best=double.infinity;
        foreach(j,other;records)
        {
            if(j%256==0&&contourStopped(limits))return R.failure(RasterImageError.cancelled);
            if(i!=j&&other.label==path.label&&abs(other.signedArea)>abs(path.signedArea)&&abs(other.signedArea)<best&&qx>other.left&&qx<other.right&&qy>other.top&&qy<other.bottom)
            if(contains(points[other.first..other.first+other.count],qx,qy)){path.parent=j;best=abs(other.signedArea);}
        }
    }
    if(contourStopped(limits))return R.failure(RasterImageError.cancelled);
    return R.success(ContourSet.own(points,records,d.roi,ContourGeometry.pixelCells));
}

/++
Trace exact closed boundaries of available nonzero mask cells.
Params:
    source = Stable byte raster; alpha is not inferred.
    roi = Complete source-view domain; x+width and y+height must each be at most 2^24. Changing it can change holes/closure.
    input = Value and optional nonzero availability planes.
    limits = Immutable result, dynamic construction, vertex/path caps and cancellation.
    validity = Optional one-plane full-source availability, combined with input validity.
Returns: Owned immutable geometry or an error without a partial value. Binary
membership maps to label one. Coordinates stay source-view-relative, with half-cell
edges and repeated closure. Foreground is right of each directed edge; diagonal
interiors split. Hole/parent records are per label, with nested islands separate.
An empty/unusable source yields invalidSource, an empty/outside/unrepresentable
ROI (including the 2^24 endpoint bound) invalidRegion, wrong value/availability
plane indices invalidChannels, and an incompatible external validity view
invalidMask. Caps yield budgetExceeded, a positive query cancelled, and failed
checked reads sampleFailure. No priority among simultaneous invalid conditions
is promised. Source pixels remain unchanged; keep all backing stable throughout the call.
See the <a href="ContourSet.html">successful shared UFCS example</a>.
Work is linear in pixels/edges plus O(paths*edges) worst-case parent lookup.
Caps exclude metadata, fixed stack, allocator overhead, old results and RSS.
Throws: Allocation and cancellation-query exceptions propagate. Cancellation is
cooperative between source rows, edge blocks, paths and hierarchy candidates.
+/
Result!(ContourSet,RasterImageError) tryMaskContoursOwned(scope RasterView!ubyte source,Region2D roi,
    MaskInput input,scope ContourLimits limits,scope RasterView!ubyte validity=RasterView!ubyte.init)
{
    Domain d;const status=snapshot(source,roi,input.valuePlane,input.validityPlane,true,validity,limits,d);
    if(status.hasError)return typeof(return).failure(status.error());return cellContours(d,limits);
}
/++
Trace each positive uint label with its original label-to-boundary provenance.
Params:
    source = Stable uint raster; label zero is available background, not missing data.
    roi = Complete source-view label domain, with x+width and y+height each at most 2^24.
    plane = Explicit uint label plane.
    limits = Geometry/work/vertex/path caps and cancellation.
    validity = Optional full-source one-plane byte availability.
Returns: Owned cell-edge rings, or error without a partial value. Shared label
boundaries appear twice in opposite directions. A hole of one label may contain
another label. Parent indices refer only to containing rings of the same label.
Other coordinates, closure, four-connected-interior, lifetime and concrete error
rules (including invalidChannels for plane) are those of tryMaskContoursOwned; no source is changed.
Throws: Allocation and query exceptions propagate.
+/
Result!(ContourSet,RasterImageError) tryLabelContoursOwned(scope RasterView!uint source,Region2D roi,
    size_t plane,scope ContourLimits limits,scope RasterView!ubyte validity=RasterView!ubyte.init)
{
    Domain d;const status=snapshot(source,roi,plane,size_t.max,false,validity,limits,d);
    if(status.hasError)return typeof(return).failure(status.error());return cellContours(d,limits);
}

/// High-side classification at an exact level; `.init` is strict greater-than.
enum IsolineComparison : ubyte
{
    /// A finite observation is high only when value > level.
    greater,
    /// A finite observation is high when value >= level.
    greaterEqual
}
/// Saddle connectivity for high samples; `.init` gives high four-connected interiors.
enum IsolineConnectivity : ubyte
{
    /// Ambiguous diagonally high corners remain separate; low corners connect.
    four,
    /// Ambiguous diagonally high corners connect; low corners remain separate.
    eight
}
/// Scalar level policy; `.init` traces level zero with high four-connectivity and missing exclusion.
struct IsolineOptions
{
    /// Finite level in the ThresholdInput measurement units.
    double level=0;
    /// Exact-equality classification at the supplied level.
    IsolineComparison comparison=IsolineComparison.greater;
    /// Explicit ambiguous-cell choice, independent of geometry tolerance.
    IsolineConnectivity high=IsolineConnectivity.four;
    /// Exclude unavailable/nonfinite/domain-invalid observations or reject the request.
    ThresholdMissing missing=ThresholdMissing.exclude;
}
private double fraction(double a,double b,double level) pure nothrow @nogc
{
    if(level==a)return 0;if(level==b)return 1;
    const numerator=level-a,denominator=b-a;
    if(isFinite(numerator)&&isFinite(denominator))return min(1.,max(0.,numerator/denominator));
    const scale=max(abs(level),max(abs(a),abs(b)));
    return min(1.,max(0.,(level/scale-a/scale)/(b/scale-a/scale)));
}
private struct ScalarGraph
{
    ContourVertex[] coordinates;
    uint[] next,previous;
    ubyte[] flags,seen;
}
package(imagery) void contourAdd(ref double sum,ref double error,double value) pure nothrow @nogc
{const adjusted=value-error,next=sum+adjusted;error=(next-sum)-adjusted;sum=next;}
private bool same(ContourVertex a,ContourVertex b) pure nothrow @nogc{return a.x==b.x&&a.y==b.y;}
private Status scalarWalk(ref ScalarGraph graph,uint start,bool closed,bool mark,
    scope ContourVertex[] output,scope ContourLimits limits,out ContourPath path)
{
    path.closed=closed;path.label=1;const first=graph.coordinates[start];ContourVertex previous=first;
    path.left=path.right=first.x;path.top=path.bottom=first.y;double area=0,areaError=0,length=0,lengthError=0;uint node=start;size_t steps=0;ContourVertex second;bool haveSecond=false,haveThird=false;
    void append(ContourVertex point)
    {
        if(path.count&&same(previous,point))return;
        if(output.length){assert(path.count<output.length);output[path.count]=point;}
        if(path.count)
        {
            contourAdd(length,lengthError,physicalHypot(point.x-previous.x,point.y-previous.y));
            contourAdd(area,areaError,(previous.x-first.x)*(point.y-first.y)-(point.x-first.x)*(previous.y-first.y));
        }
        if(!same(first,point)){if(!haveSecond){second=point;haveSecond=true;}else if(!same(second,point))haveThird=true;}
        previous=point;++path.count;path.left=min(path.left,point.x);path.right=max(path.right,point.x);path.top=min(path.top,point.y);path.bottom=max(path.bottom,point.y);
    }
    do
    {
        if(steps%256==0&&contourStopped(limits))return Status.failure(RasterImageError.cancelled);
        if(++steps>graph.next.length)return Status.failure(RasterImageError.sampleFailure);
        if(mark)graph.seen[node]=1;append(graph.coordinates[node]);path.touchesDomainEdge|=(graph.flags[node]&1)!=0;path.touchesUnavailable|=(graph.flags[node]&2)!=0;node=graph.next[node];
    }while(node!=absent&&node!=start);
    if(closed){if(node!=start)return Status.failure(RasterImageError.sampleFailure);append(first);}
    if(closed&&!haveThird)path.count=0;
    path.length=path.sourceLength=length;path.signedArea=path.sourceSignedArea=closed?area/2:0;path.hole=closed&&area<0;
    return Status.success();
}

/++
Trace directed scalar level curves with marching squares on pixel centers.
Params:
    T = Source sample type: ubyte, ushort, float or double.
    source = Stable typed observations; color/alpha are not inferred.
    roi = Complete center-grid domain, x+width and y+height each at most 2^24; fewer than two rows/columns produces no curves.
    input = Explicit scalar plane/units or straight-RGB luminance measurement.
    options = Finite level, strict/inclusive high classification, saddle connectivity and missing policy.
    limits = Immutable result, explicit dynamic work, vertices/paths and cancellation caps.
    validity = Optional one-plane full-source availability.
Returns: Owned immutable directed polylines, or error without a partial value.
High observations lie to the right in downward-y coordinates. Closed curves repeat
their first point and have canonical lowest-row/column starts; open curves retain
high-side orientation. Parents remain size_t.max: level curves do not invent a
polygon nesting tree. Entire four-corner cells touching missing data are omitted.
Domain/unknown endpoints are flagged. A unique open arrival/departure at an exact
level-valued grid corner is joined; ambiguous multiple arrivals/departures retain
edge-graph separation. No epsilon joins are used. Adjacent coincident coordinates are removed;
zero-dimensional paths and closed paths with fewer than three distinct vertices
are omitted. Interpolation is linear on edges, not a bilinear curved level set.
Coordinates/length/area are binary64 approximations in source-view pixel units;
geometry validity is not asserted. Bad measurement/options/level yield
invalidParameter; missing reject yields invalidSample. Source/ROI/external
validity, caps and cancellation errors follow tryMaskContoursOwned. Failed
measurement reads follow missing policy; a failed external availability read
yields sampleFailure.
See the <a href="ContourSet.html">successful shared UFCS example</a>.
Inputs stay stable/unchanged; no input borrow
survives. Working/result caps exclude metadata, stack, allocator overhead and RSS.
Throws: Allocation and cancellation-query exceptions propagate. Work/storage are
linear in source pixels and emitted graph nodes; cooperative checks occur per
source/cell row, path block and final publication.
+/
Result!(ContourSet,RasterImageError) tryIsolinesOwned(T)(scope RasterView!T source,Region2D roi,
    ThresholdInput input,IsolineOptions options,scope ContourLimits limits,
    scope RasterView!ubyte validity=RasterView!ubyte.init)
if(is(T==ubyte)||is(T==ushort)||is(T==float)||is(T==double))
{
    alias R=Result!(ContourSet,RasterImageError);const check=preflight(source,roi,validity);if(check.hasError)return R.failure(check.error());
    if(!inputValid(input,source.planeCount)||!isFinite(options.level)||cast(uint)options.comparison>IsolineComparison.max||cast(uint)options.high>IsolineConnectivity.max||cast(uint)options.missing>ThresholdMissing.max)return R.failure(RasterImageError.invalidParameter);
    if(roi.width>coordinateLimit||roi.height>coordinateLimit||roi.x>coordinateLimit-roi.width||roi.y>coordinateLimit-roi.height)return R.failure(RasterImageError.invalidRegion);
    const w=roi.width,h=roi.height,n=w*h;if(n>(uint.max-1)/2||n>limits.maxWorkBytes/9)return R.failure(RasterImageError.budgetExceeded);
    if(contourStopped(limits))return R.failure(RasterImageError.cancelled);
    auto values=new double[n];auto available=new ubyte[n];
    foreach(y;0..h)
    {
        if(contourStopped(limits))return R.failure(RasterImageError.cancelled);
        foreach(x;0..w)
        {
            ubyte valid=1;if(validity.planeCount&&!validity.trySample(0,roi.x+x,roi.y+y,valid))return R.failure(RasterImageError.sampleFailure);
            const i=y*w+x;available[i]=cast(ubyte)(valid&&measurement(source,roi.x+x,roi.y+y,input,values[i]));
            if(!available[i]&&options.missing==ThresholdMissing.reject)return R.failure(RasterImageError.invalidSample);
        }
    }
    bool cell(size_t x,size_t y){return available[y*w+x]&&available[y*w+x+1]&&available[(y+1)*w+x]&&available[(y+1)*w+x+1];}
    bool high(double value){return options.comparison==IsolineComparison.greater?value>options.level:value>=options.level;}
    bool crosses(size_t x,size_t y,uint axis)
    {
        const i=y*w+x,j=i+(axis?w:1);
        if((axis?y+1>=h:x+1>=w)||!available[i]||!available[j]||high(values[i])==high(values[j]))return false;
        if(axis)return w>=2&&((x>0&&cell(x-1,y))||(x+1<w&&cell(x,y)));
        return h>=2&&((y>0&&cell(x,y-1))||(y+1<h&&cell(x,y)));
    }
    size_t count=0;foreach(y;0..h){if(contourStopped(limits))return R.failure(RasterImageError.cancelled);foreach(x;0..w)foreach(uint axis;0..2)count+=crosses(x,y,axis);}
    if(!count){if(contourStopped(limits))return R.failure(RasterImageError.cancelled);return R.success(ContourSet.own(null,null,roi,ContourGeometry.scalarLevel,options.level));}
    if(count>uint.max-1)return R.failure(RasterImageError.budgetExceeded);
    size_t work=0;if(!contourBytes(work,n,17)||!contourBytes(work,count,ContourVertex.sizeof+2*uint.sizeof+2)||work>limits.maxWorkBytes)return R.failure(RasterImageError.budgetExceeded);
    auto slots=new uint[n*2];slots[]=absent;ScalarGraph graph;graph.coordinates=new ContourVertex[count];graph.next=new uint[count];graph.next[]=absent;graph.previous=new uint[count];graph.previous[]=absent;graph.flags=new ubyte[count];graph.seen=new ubyte[count];size_t used=0;
    foreach(y;0..h)
    {
        if(contourStopped(limits))return R.failure(RasterImageError.cancelled);
        foreach(x;0..w)foreach(uint axis;0..2)if(crosses(x,y,axis))
        {
            const i=y*w+x,t=fraction(values[i],values[i+(axis?w:1)],options.level);ubyte flags=0;
            if(axis){if(x==0||x==w-1)flags|=1;if((x>0&&!cell(x-1,y))||(x+1<w&&!cell(x,y)))flags|=2;}
            else {if(y==0||y==h-1)flags|=1;if((y>0&&!cell(x,y-1))||(y+1<h&&!cell(x,y)))flags|=2;}
            slots[2*i+axis]=cast(uint)used;graph.coordinates[used]=ContourVertex(roi.x+x+(axis?0:t),roi.y+y+(axis?t:0));graph.flags[used++]=flags;
        }
    }
    foreach(y;0..h-1)
    {
        if(contourStopped(limits))return R.failure(RasterImageError.cancelled);
        foreach(x;0..w-1)if(cell(x,y))
        {
            const i=y*w+x;const code=cast(uint)high(values[i])+2*cast(uint)high(values[i+1])+4*cast(uint)high(values[i+w+1])+8*cast(uint)high(values[i+w]);
            uint[4] edge=[slots[2*i],slots[2*(i+1)+1],slots[2*(i+w)],slots[2*i+1]];
            bool link(uint a,uint b){const from=edge[a],to=edge[b];if(from==absent||to==absent||graph.next[from]!=absent||graph.previous[to]!=absent)return false;graph.next[from]=to;graph.previous[to]=from;return true;}
            bool ok=true;
            switch(code)
            {
                case 0,15:break;
                case 1:ok=link(0,3);break;case 2:ok=link(1,0);break;case 3:ok=link(1,3);break;case 4:ok=link(2,1);break;
                case 5:ok=options.high==IsolineConnectivity.four?(link(0,3)&&link(2,1)):(link(0,1)&&link(2,3));break;
                case 6:ok=link(2,0);break;case 7:ok=link(2,3);break;case 8:ok=link(3,2);break;case 9:ok=link(0,2);break;
                case 10:ok=options.high==IsolineConnectivity.four?(link(1,0)&&link(3,2)):(link(3,0)&&link(1,2));break;
                case 11:ok=link(1,2);break;case 12:ok=link(3,1);break;case 13:ok=link(0,1);break;case 14:ok=link(3,0);break;
                default:assert(false);
            }
            if(!ok)return R.failure(RasterImageError.sampleFailure);
        }
    }
    // A level-valued grid corner can be represented by several crossing edges.
    // Join a unique open arrival/departure at exactly that corner. Ambiguous
    // multi-branch contacts retain their edge-graph separation; no epsilon merges.
    slots[]=absent;
    foreach(i,p;graph.coordinates)
    {
        if(i%256==0&&contourStopped(limits))return R.failure(RasterImageError.cancelled);
        const x=p.x-roi.x,y=p.y-roi.y;
        if(x!=cast(size_t)x||y!=cast(size_t)y)continue;
        const vertex=cast(size_t)y*w+cast(size_t)x;
        foreach(uint side;0..2)if((side?graph.next[i]:graph.previous[i])==absent)
        {
            ref at=slots[2*vertex+side];at=at==absent?cast(uint)i:uint.max-1;
        }
    }
    foreach(vertex;0..n)
    {
        if(vertex%256==0&&contourStopped(limits))return R.failure(RasterImageError.cancelled);
        const start=slots[2*vertex],end=slots[2*vertex+1];
        if(start<uint.max-1&&end<uint.max-1){graph.next[end]=start;graph.previous[start]=end;}
    }
    size_t pathCount=0,pointCount=0;
    foreach(pass;0..2)foreach(i;0..count)if(!graph.seen[i]&&(pass==1||graph.previous[i]==absent))
    {
        ContourPath p;const walked=scalarWalk(graph,cast(uint)i,pass==1,true,null,limits,p);if(walked.hasError)return R.failure(walked.error());
        if(p.count>=(p.closed?4:2)){graph.seen[i]=2;++pathCount;if(p.count>size_t.max-pointCount)return R.failure(RasterImageError.budgetExceeded);pointCount+=p.count;}
    }
    if(pointCount>limits.maxVertices||pathCount>limits.maxPaths)return R.failure(RasterImageError.budgetExceeded);
    size_t bytes=0;if(!contourBytes(bytes,pointCount,ContourVertex.sizeof)||!contourBytes(bytes,pathCount,ContourPath.sizeof)||bytes>limits.maxResultBytes||!contourBytes(work,1,bytes)||work>limits.maxWorkBytes)return R.failure(RasterImageError.budgetExceeded);
    auto points=new ContourVertex[pointCount];auto records=new ContourPath[pathCount];size_t at=0,record=0;
    foreach(i;0..count)if(graph.seen[i]==2)
    {
        ContourPath path;const walked=scalarWalk(graph,cast(uint)i,graph.previous[i]!=absent,false,points[at..$],limits,path);if(walked.hasError)return R.failure(walked.error());
        path.first=at;
        if(path.closed)
        {
            const end=at+path.count-1;size_t first=at;foreach(k;at+1..end)if(points[k].y<points[first].y||(points[k].y==points[first].y&&points[k].x<points[first].x))first=k;
            if(first!=at){points[at..first].reverse;points[first..end].reverse;points[at..end].reverse;}points[end]=points[at];
        }
        records[record++]=path;at+=path.count;
    }
    if(contourStopped(limits))return R.failure(RasterImageError.cancelled);
    return R.success(ContourSet.own(points,records,roi,ContourGeometry.scalarLevel,options.level));
}
