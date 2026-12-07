/++
Optional geometry adaptation for ordered image contours.
Use the `geometry` DUB configuration to admit published geo-d 3.x simplification
and individual-ring validation. Default/no-io extraction has no geo dependency;
the same public call returns invalidParameter when the adapter is disabled.
+/
module imagery.contour_geometry;
import imagery.contours;
import imagery.result : Result;
import imagery.raster_ops : RasterImageError;
import std.math : isFinite,abs;
import std.algorithm : min,max;
@safe:

/++
Simplify extracted pixel-coordinate paths with published geo-d Douglas–Peucker.
Params:
 source = Valid immutable extraction; previously simplified sets are rejected.
 tolerance = Finite nonnegative computed point-to-segment threshold, in pixels.
 limits = New immutable geometry, explicit staging/provider buffers and output caps.
Returns: Immutable polygonal/path output, or error with no partial result.
See the <a href="../contours/ContourSet.html">successful extraction and
simplification example</a>: extract with positive limits, then call
`rings.trySimplifyContoursOwned(.2, limits)`. An external DUB consumer selects
`"subConfigurations": {"imagery-d": "geometry"}` on its dependency; selecting
only the consumer's own `--config` does not enable this adapter.
Invalid source/already simplified source/tolerance or disabled configuration
returns invalidParameter; insufficient caps yield budgetExceeded, a positive
query cancelled, and provider rejection invalidSample. No failure contains a
partial set and no priority among simultaneous invalid conditions is promised.
The optional `geometry` configuration is required; otherwise invalidParameter is
returned. Each output uses an ordered subset of source vertices and retains
endpoints/closure. A closed simplification with fewer than three vertices, zero
area or reversed area sign falls back to its original ring. Labels, flags and
parent indices retain extraction provenance; positive tolerance can change
containment, cross-path contacts and full polygon/mesh topology. No such topology
preservation is promised. Source area/length stay available beside current metrics.
Geo-d validates each closed ring after dropping the repeated closure vertex;
ContourValidity.valid says nothing about holes, other rings or whole polygons.
Open curves remain notChecked. No polygon validator with unbounded hidden scratch
is called. Error decisions near tolerance use geo-d's binary64 metric.
Work admission includes mutable full-source-capacity output staging, two converted
maximum-path buffers and provider workspace. Result admission uses actual copied
output. Metadata/stack/allocator overhead/RSS are excluded. Inputs stay unchanged;
no source borrow escapes. Worst-case provider time is quadratic per path.
Throws: Allocation/query exceptions propagate. Cancellation is checked between
paths and before publication; one geo-d simplification/validation call cannot be
interrupted. Choose path/vertex caps accordingly.
+/
Result!(ContourSet,RasterImageError) trySimplifyContoursOwned(ContourSet source,double tolerance,
    scope ContourLimits limits)
{
    alias R=Result!(ContourSet,RasterImageError);
    if(!source.isValid||source.geometry==ContourGeometry.simplified||!isFinite(tolerance)||tolerance<0)
        return R.failure(RasterImageError.invalidParameter);
    version(ImageryGeometry)
    {
        import geo.point : Point2;
        import geo.polyline_view : Polyline2View;
        import geo.linear_ring_view : LinearRing2View;
        import geo.simplification : trySimplifyDouglasPeuckerInto,douglasPeuckerWorkspaceSize;
        import geo.topology_validation : validateRing;
        import imagery.mask_topology : physicalHypot;
        size_t longest=0;foreach(p;source.paths)longest=max(longest,p.count);
        size_t work=0;
        if(!contourBytes(work,source.vertices.length,ContourVertex.sizeof)||
           !contourBytes(work,source.paths.length,ContourPath.sizeof)||
           !contourBytes(work,longest,2*Point2!double.sizeof)||
           !contourBytes(work,douglasPeuckerWorkspaceSize(longest),size_t.sizeof)||work>limits.maxWorkBytes)
            return R.failure(RasterImageError.budgetExceeded);
        if(contourStopped(limits))return R.failure(RasterImageError.cancelled);
        auto points=new ContourVertex[source.vertices.length];auto records=new ContourPath[source.paths.length];
        auto input=new Point2!double[longest];auto output=new Point2!double[longest];auto workspace=new size_t[douglasPeuckerWorkspaceSize(longest)];size_t at=0;
        foreach(i,original;source.paths)
        {
            if(contourStopped(limits))return R.failure(RasterImageError.cancelled);
            foreach(k;0..original.count){const p=source.vertices[original.first+k];input[k]=Point2!double(p.x,p.y);}
            size_t written;
            if(!trySimplifyDouglasPeuckerInto(Polyline2View!double(input[0..original.count]),tolerance,output,workspace,written))return R.failure(RasterImageError.invalidSample);
            double area(scope const(Point2!double)[] p)
            {
                double sum=0,error=0;foreach(k;1..p.length)contourAdd(sum,error,(p[k-1].x-p[0].x)*(p[k].y-p[0].y)-(p[k].x-p[0].x)*(p[k-1].y-p[0].y));return sum/2;
            }
            if(original.closed&&(written<4||area(output[0..written])==0||(area(output[0..written])<0)!=(original.signedArea<0)))
            {written=original.count;output[0..written]=input[0..written];}
            if(at>limits.maxVertices||written>limits.maxVertices-at||i>=limits.maxPaths)return R.failure(RasterImageError.budgetExceeded);
            ContourPath path=original;path.first=at;path.count=written;path.length=0;double error=0;
            path.left=path.right=output[0].x;path.top=path.bottom=output[0].y;
            foreach(k;0..written)
            {
                const p=output[k];points[at+k]=ContourVertex(p.x,p.y);path.left=min(path.left,p.x);path.right=max(path.right,p.x);path.top=min(path.top,p.y);path.bottom=max(path.bottom,p.y);
                if(k)contourAdd(path.length,error,physicalHypot(p.x-output[k-1].x,p.y-output[k-1].y));
            }
            path.signedArea=path.closed?area(output[0..written]):0;path.hole=path.closed&&path.signedArea<0;
            path.validity=path.closed?(validateRing(LinearRing2View!double(output[0..written-1])).valid?ContourValidity.valid:ContourValidity.invalid):ContourValidity.notChecked;
            records[i]=path;at+=written;
        }
        size_t retained=0;if(!contourBytes(retained,at,ContourVertex.sizeof)||!contourBytes(retained,records.length,ContourPath.sizeof)||retained>limits.maxResultBytes)return R.failure(RasterImageError.budgetExceeded);
        if(contourStopped(limits))return R.failure(RasterImageError.cancelled);
        return R.success(ContourSet.own(points[0..at],records,source.sourceRegion,ContourGeometry.simplified,source.scalarLevel));
    }
    else return R.failure(RasterImageError.invalidParameter);
}
/// Select the explicit adapter configuration; `.init` is never an extracted set.
@safe unittest
{
    import imagery.contours : ContourSet,ContourLimits;
    import imagery.contour_geometry : trySimplifyContoursOwned;
    import imagery.raster_ops : RasterImageError;
    auto result=ContourSet.init.trySimplifyContoursOwned(.5,ContourLimits.init);
    assert(result.hasError&&result.error()==RasterImageError.invalidParameter);
}
