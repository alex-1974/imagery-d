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
import imagery.mask_topology : MaskInput;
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
    /// Source label; binary masks normalize nonzero foreground to label one.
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
{if(count>size_t.max/item||count*item>size_t.max-total)return false;total+=count*item;return true;}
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
        do {if(seen[cursor])return R.failure(RasterImageError.sampleFailure);seen[cursor]=1;cursor=next[cursor];}while(cursor!=i);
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
        foreach(j,other;records)if(i!=j&&other.label==path.label&&abs(other.signedArea)>abs(path.signedArea)&&abs(other.signedArea)<best&&qx>other.left&&qx<other.right&&qy>other.top&&qy<other.bottom)
            if(contains(points[other.first..other.first+other.count],qx,qy)){path.parent=j;best=abs(other.signedArea);}
    }
    if(contourStopped(limits))return R.failure(RasterImageError.cancelled);
    return R.success(ContourSet.own(points,records,d.roi,ContourGeometry.pixelCells));
}

/++
Trace exact closed boundaries of available nonzero mask cells.
Params:
    source = Stable byte raster; alpha is not inferred.
    roi = Complete source-view analysis domain; changing it can change holes/closure.
    input = Value and optional nonzero availability planes.
    limits = Immutable result, dynamic construction, vertex/path caps and cancellation.
    validity = Optional one-plane full-source availability, combined with input validity.
Returns: Owned immutable geometry or an error without a partial value. Binary
membership maps to label one. Coordinates stay source-view-relative, with half-cell
edges and repeated closure. Foreground is right of each directed edge; diagonal
interiors split. Hole/parent records are per label, with nested islands separate.
Source pixels remain unchanged; keep all backing stable throughout the call.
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
    roi = Complete source-view label domain.
    plane = Explicit uint label plane.
    limits = Geometry/work/vertex/path caps and cancellation.
    validity = Optional full-source one-plane byte availability.
Returns: Owned cell-edge rings, or error without a partial value. Shared label
boundaries appear twice in opposite directions. A hole of one label may contain
another label. Parent indices refer only to containing rings of the same label.
Other coordinates, closure, four-connected-interior, lifetime and failure rules
are those of tryMaskContoursOwned; no source is changed.
Throws: Allocation and query exceptions propagate.
+/
Result!(ContourSet,RasterImageError) tryLabelContoursOwned(scope RasterView!uint source,Region2D roi,
    size_t plane,scope ContourLimits limits,scope RasterView!ubyte validity=RasterView!ubyte.init)
{
    Domain d;const status=snapshot(source,roi,plane,size_t.max,false,validity,limits,d);
    if(status.hasError)return typeof(return).failure(status.error());return cellContours(d,limits);
}
