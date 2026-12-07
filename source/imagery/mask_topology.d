/++
Measure and clean binary image regions on an explicit whole analysis domain.
Start with `tryDistanceTransformOwned` for physical distances to background.
Select the byte value and optional validity plane explicitly; zero is valid
background, not missing data or transparency. All results reuse raster-d owners.

Global domain: The source ROI defines the complete topology/distance domain.
Cropping input can change results; crop completed output for viewport use.
No fixed halo makes these global operations independently tileable.
+/
module imagery.mask_topology;
import imagery.raster_ops : ImageOperationLimits,RasterImageError,preflight,payload,allocateRaster,validAt;
import imagery.result : Result,rasterSuccess;
import imagery.analysis.feature_components : ComponentReader,ComponentSample,ComponentStore,
    ComponentPolicy,ComponentStatistics,ComponentProvenance,ComponentFailure,ComponentError,labelComponents,componentScratchBytes;
import raster : RasterView,RasterLease,Region2D;
import std.algorithm : min,max;
import std.math : abs,isFinite,sqrt,hypot;
@safe:
private alias Status=Result!(void,RasterImageError);
private enum maxExtent=1UL<<30;

/// Declare binary value/availability planes; `.init` reads plane zero without an internal validity plane.
struct MaskInput
{
    /// Byte plane whose nonzero observations are foreground.
    size_t valuePlane;
    /// Nonzero availability plane, or size_t.max for no internal availability plane.
    size_t validityPlane=size_t.max;
}
/// Neighborhood for connected binary operations; `.init` is four-connected.
enum MaskConnectivity : ubyte
{
    /// Horizontal and vertical neighbors.
    four,
    /// Horizontal, vertical and diagonal neighbors.
    eight
}
/// Plane indices of an owned binary result.
enum MaskPlane : ubyte
{
    /// 0/255 background/foreground value.
    value,
    /// 0/255 unavailable/available center.
    validity
}
/// Plane indices of a double distance result.
enum DistancePlane : ubyte
{
    /// Nonnegative Euclidean distance in the declared spacing units.
    distance,
    /// Full-source x of the nearest background center; may be -1 for exterior background.
    nearestX,
    /// Full-source y of the nearest background center; may be -1 for exterior background.
    nearestY,
    /// 1 for a finite defined result, 0 for unavailable center or absent background.
    validity
}
/// Euclidean pixel geometry; `.init` uses unit square pixels and no implicit exterior seeds.
struct DistanceOptions
{
    /// Finite positive horizontal center spacing in caller-chosen units.
    double spacingX=1;
    /// Finite positive vertical center spacing in the same units.
    double spacingY=1;
    /// Include the immediate one-cell exterior shell as available background centers.
    bool outsideBackground;
}
private struct Domain
{
    Region2D roi;
    ubyte[] value,valid;
    size_t length() const pure nothrow @nogc{return value.length;}
}
private bool cancelled(scope ImageOperationLimits limits)
{return limits.cancelled !is null&&limits.cancelled();}
private bool addBytes(ref size_t total,size_t count,size_t item) pure nothrow @nogc
{if(count>size_t.max/item||count*item>size_t.max-total)return false;total+=count*item;return true;}
private Status checked(scope RasterView!ubyte source,Region2D roi,MaskInput input,scope RasterView!ubyte validity,out size_t n)
{
    const r=preflight(source,roi,validity);if(r.hasError)return r;
    if(input.valuePlane>=source.planeCount||(input.validityPlane!=size_t.max&&input.validityPlane>=source.planeCount))
        return Status.failure(RasterImageError.invalidChannels);
    if(roi.width>maxExtent||roi.height>maxExtent||roi.x>maxExtent-roi.width||roi.y>maxExtent-roi.height)
        return Status.failure(RasterImageError.invalidRegion);
    n=roi.width*roi.height;return Status.success();
}
private Status gather(scope RasterView!ubyte source,Region2D roi,MaskInput input,
    scope RasterView!ubyte validity,scope ImageOperationLimits limits,out Domain output)
{
    output.roi=roi;const n=roi.width*roi.height;output.value=new ubyte[n];output.valid=new ubyte[n];
    foreach(y;0..roi.height)
    {
        if(cancelled(limits))return Status.failure(RasterImageError.cancelled);
        foreach(x;0..roi.width)
        {
            ubyte value,available=1;
            if(!source.trySample(input.valuePlane,roi.x+x,roi.y+y,value)||
                (input.validityPlane!=size_t.max&&!source.trySample(input.validityPlane,roi.x+x,roi.y+y,available)))
                return Status.failure(RasterImageError.sampleFailure);
            const i=y*roi.width+x;output.valid[i]=cast(ubyte)(available&&validAt(validity,roi.x+x,roi.y+y));
            output.value[i]=cast(ubyte)(output.valid[i]&&value!=0);
        }
    }
    return Status.success();
}
private Result!(RasterLease!ubyte,RasterImageError) binaryResult(scope Domain domain,
    scope const(ubyte)[] values,scope ImageOperationLimits limits)
{
    alias R=Result!(RasterLease!ubyte,RasterImageError);
    size_t bytes;if(!payload(domain.roi.width,domain.roi.height,2,1,bytes))return R.failure(RasterImageError.invalidParameter);
    if(bytes>limits.maxResultBytes)return R.failure(RasterImageError.budgetExceeded);
    RasterLease!ubyte owner;if(!allocateRaster(domain.roi.width,domain.roi.height,2,bytes,owner))return R.failure(RasterImageError.allocationFailed);
    bool writable;scope auto destination=owner.tryWritableView(writable);if(!writable)return R.failure(RasterImageError.sampleFailure);
    foreach(y;0..domain.roi.height)
    {
        if(cancelled(limits))return R.failure(RasterImageError.cancelled);
        foreach(x;0..domain.roi.width)
        {
            const i=y*domain.roi.width+x;
            if(!destination.trySetSample(0,x,y,cast(ubyte)(domain.valid[i]&&values[i]?255:0))||
                !destination.trySetSample(1,x,y,cast(ubyte)(domain.valid[i]?255:0)))return R.failure(RasterImageError.sampleFailure);
        }
    }
    if(cancelled(limits))return R.failure(RasterImageError.cancelled);
    return rasterSuccess!RasterImageError(owner);
}

/++
Measure Euclidean distance to the nearest available background center.
Use the distance plane for object thickness or marker construction. The other
planes retain nearest-background provenance and result validity. Ties in computed
distance select the lowest full-source row, then column. Background points to
itself with zero distance. Missing centers and seedless foreground store four
zeros, including zero validity; valid zero distance is a different result.

Params:
    source = Borrowed byte raster; alpha is not inferred.
    roi = Complete global analysis domain in full-source pixel coordinates.
    input = Value plane and optional internal validity plane.
    options = Positive physical spacings and optional immediate exterior background.
    limits = New four-plane double pixel payload, scratch payload and cancellation.
    validity = Optional one-plane full-source availability mask, combined with input validity.
Returns: Independently owned distance/nearestX/nearestY/validity planes or an
error without a partial owner. Output starts at zero; nearest coordinates remain
full-source and may lie one cell outside roi. NoData is excluded as seeds/output,
not interpreted as a geodesic obstacle to straight Euclidean measurement.
Finite output overflow fails as invalidSample. Inputs must stay stable; source
is unchanged. Result budgets exclude metadata; work budgets exclude stack,
allocator overhead and unreachable GC blocks, and are not an RSS bound.
Throws: Allocation and cancellation-query exceptions propagate. Ordinary work
is linear in pixels plus axis envelopes. Extreme spacing ratios whose squared
normalization is subnormal use a slower complete scalar seed comparison.
Cancellation is cooperative per source row, output column and fallback seed row;
there is no real-time bound.
+/
Result!(RasterLease!double,RasterImageError) tryDistanceTransformOwned(scope RasterView!ubyte source,
    Region2D roi,MaskInput input,DistanceOptions options,scope ImageOperationLimits limits,
    scope RasterView!ubyte validity=RasterView!ubyte.init)
{
    alias R=Result!(RasterLease!double,RasterImageError);
    size_t n;const check=checked(source,roi,input,validity,n);if(check.hasError)return R.failure(check.error());
    if(!isFinite(options.spacingX)||!isFinite(options.spacingY)||options.spacingX<=0||options.spacingY<=0)
        return R.failure(RasterImageError.invalidParameter);
    const padding=options.outsideBackground?1UL:0UL;
    const w=roi.width+2*padding,h=roi.height+2*padding;
    size_t work=0,bytes,seedBytes;
    if(!payload(w,h,1,long.sizeof,seedBytes)||!addBytes(work,n,2)||!addBytes(work,seedBytes,1)||!addBytes(work,h,size_t.sizeof)||!addBytes(work,h+1,double.sizeof)||
        !payload(roi.width,roi.height,4,double.sizeof,bytes))return R.failure(RasterImageError.invalidParameter);
    if(work>limits.maxWorkBytes||bytes>limits.maxResultBytes)return R.failure(RasterImageError.budgetExceeded);
    if(cancelled(limits))return R.failure(RasterImageError.cancelled);
    Domain domain;const gathered=gather(source,roi,input,validity,limits,domain);if(gathered.hasError)return R.failure(gathered.error());
    auto nearest=new long[w*h];nearest[]=-1;
    bool seed(size_t x,size_t y)
    {
        if(padding&&(x==0||y==0||x==w-1||y==h-1))return true;
        const i=(y-padding)*roi.width+x-padding;return domain.valid[i]&&!domain.value[i];
    }
    foreach(y;0..h)
    {
        if(cancelled(limits))return R.failure(RasterImageError.cancelled);
        long left=-1;
        foreach(x;0..w){if(seed(x,y))left=cast(long)x;nearest[y*w+x]=left;}
        long right=-1;
        foreach_reverse(x;0..w)
        {
            if(seed(x,y))right=cast(long)x;
            const previous=nearest[y*w+x];
            if(right>=0&&(previous<0||right-cast(long)x<cast(long)x-previous))nearest[y*w+x]=right;
        }
    }
    RasterLease!double owner;if(!allocateRaster(roi.width,roi.height,4,bytes,owner))return R.failure(RasterImageError.allocationFailed);
    bool writable;scope auto destination=owner.tryWritableView(writable);if(!writable)return R.failure(RasterImageError.sampleFailure);
    auto candidates=new size_t[h];auto edges=new double[h+1];
    const scale=max(options.spacingX,options.spacingY),rx=options.spacingX/scale,ry=options.spacingY/scale;
    const ax=rx*rx,ay=ry*ry;const fallback=ax<double.min_normal||ay<double.min_normal;
    double f(size_t x,size_t y){const dx=cast(double)x-nearest[y*w+x];return dx*dx*ax;}
    foreach(x;0..roi.width)
    {
        if(cancelled(limits))return R.failure(RasterImageError.cancelled);
        const gx=x+padding;size_t count=0;
        if(!fallback)foreach(q;0..h)if(nearest[q*w+gx]>=0)
        {
            double crossing=-double.infinity;
            while(count)
            {
                const v=candidates[count-1];
                crossing=((f(gx,q)-f(gx,v))/cast(double)(q-v)+ay*(q+v))/(2*ay);
                if(crossing>=edges[count-1])break;
                --count;
            }
            candidates[count]=q;edges[count]=count?crossing:-double.infinity;++count;edges[count]=double.infinity;
        }
        size_t active=0;
        foreach(y;0..roi.height)
        {
            const i=y*roi.width+x,gy=y+padding;double distance=0,nx=0,ny=0,defined=0;
            if(domain.valid[i])
            {
                size_t bestY=0;long bestX=-1;
                if(fallback)
                {
                    double best=double.infinity;
                    foreach(sy;0..h)
                    {
                        if(cancelled(limits))return R.failure(RasterImageError.cancelled);
                        const sx=nearest[sy*w+gx];if(sx<0)continue;
                        const d=hypot((cast(double)gx-sx)*options.spacingX,(cast(double)gy-sy)*options.spacingY);
                        if(bestX<0||d<best){best=d;bestX=sx;bestY=sy;}
                    }
                    distance=best;
                }
                else if(count)
                {
                    while(active+1<count&&edges[active+1]<gy)++active;
                    bestY=candidates[active];bestX=nearest[bestY*w+gx];
                    double best=f(gx,bestY)+ay*(cast(double)gy-bestY)*(cast(double)gy-bestY);
                    // Recheck adjacent envelope pieces to absorb rounded crossings;
                    // equal computed scores preserve the lowest source row.
                    foreach(k;active?active-1:0..min(count,active+2))
                    {
                        const sy=candidates[k],d=f(gx,sy)+ay*(cast(double)gy-sy)*(cast(double)gy-sy);
                        if(d<best||(d==best&&sy<bestY)){best=d;bestY=sy;bestX=nearest[sy*w+gx];}
                    }
                    distance=sqrt(best)*scale;
                }
                if(bestX>=0)
                {
                    if(!isFinite(distance))return R.failure(RasterImageError.invalidSample);
                    nx=cast(double)roi.x+bestX-padding;ny=cast(double)roi.y+bestY-padding;defined=1;
                }
                else distance=0;
            }
            if(!destination.trySetSample(0,x,y,distance)||!destination.trySetSample(1,x,y,nx)||
                !destination.trySetSample(2,x,y,ny)||!destination.trySetSample(3,x,y,defined))return R.failure(RasterImageError.sampleFailure);
        }
    }
    if(cancelled(limits))return R.failure(RasterImageError.cancelled);
    return rasterSuccess!RasterImageError(owner);
}

/// Choose anisotropic physical spacing explicitly and check the returned status.
@safe unittest
{
    auto result=RasterView!ubyte.init.tryDistanceTransformOwned(Region2D(0,0,3,2),
        MaskInput.init,DistanceOptions(2,1),ImageOperationLimits(4096,4096));
    assert(result.hasError);
}

private size_t adjacent(size_t i,size_t w,size_t h,MaskConnectivity connectivity,out size_t[8] neighbors)
pure nothrow @nogc
{
    const x=cast(long)(i%w),y=cast(long)(i/w);size_t count=0;
    foreach(dy;-1..2)foreach(dx;-1..2)
    {
        if((dx==0&&dy==0)||(connectivity==MaskConnectivity.four&&dx!=0&&dy!=0))continue;
        const nx=x+dx,ny=y+dy;if(nx>=0&&ny>=0&&nx<w&&ny<h)neighbors[count++]=cast(size_t)ny*w+cast(size_t)nx;
    }
    return count;
}
/// Geodesic binary reconstruction; `.init` is dilation from foreground seeds.
enum MaskReconstruction : ubyte
{
    /// Grow marker foreground inside mask foreground; marker must be a subset.
    dilation,
    /// Grow marker background inside mask background, then complement; marker must contain mask.
    erosion
}

/++
Reconstruct a binary marker under a mask with a bounded connected flood.
Use dilation to keep only mask objects reached by a seed, or erosion for the
dual background reconstruction. Unavailable cells are closed flood barriers;
outside the complete ROI supplies no implicit marker.

Params:
    marker = Stable full-source byte marker, with the same width/height as mask.
    mask = Stable binary constraint raster, with no inferred alpha meaning.
    roi = Complete global reconstruction domain.
    markerInput = Marker value/availability planes.
    maskInput = Mask value/availability planes.
    kind = Dilation subset or erosion superset reconstruction.
    connectivity = Four or eight neighbors; diagonal contact is explicit.
    limits = Two-plane result, four byte snapshots plus size_t queue per pixel, and cancellation.
    validity = Optional full-source availability combined with both internal availability planes.
Returns: Independently owned 0/255 value/validity planes, or an error without a
partial owner. Invalid marker/mask containment at an available cell fails as
invalidParameter. Output validity is the intersection of marker, mask and
external availability. Empty marker under dilation stays empty. No source is
modified; keep all backing stable during the synchronous call. Limits exclude
metadata, scalar stack, allocator overhead and total-process/RSS memory.
Throws: Allocation and cancellation-query exceptions propagate. Each pixel
enters the queue at most once; work is linear in pixels and neighbors.
Cancellation is checked per source row, queue item and final publication.
+/
Result!(RasterLease!ubyte,RasterImageError) tryReconstructMaskOwned(scope RasterView!ubyte marker,
    scope RasterView!ubyte mask,Region2D roi,MaskInput markerInput,MaskInput maskInput,
    MaskReconstruction kind,MaskConnectivity connectivity,scope ImageOperationLimits limits,
    scope RasterView!ubyte validity=RasterView!ubyte.init)
{
    alias R=Result!(RasterLease!ubyte,RasterImageError);
    if(marker.width!=mask.width||marker.height!=mask.height)return R.failure(RasterImageError.invalidSource);
    size_t n,other;const c1=checked(marker,roi,markerInput,validity,n),c2=checked(mask,roi,maskInput,validity,other);
    if(c1.hasError)return R.failure(c1.error());if(c2.hasError)return R.failure(c2.error());
    if(cast(uint)kind>MaskReconstruction.max||cast(uint)connectivity>MaskConnectivity.max)return R.failure(RasterImageError.invalidParameter);
    size_t work=0;if(!addBytes(work,n,4+size_t.sizeof))return R.failure(RasterImageError.invalidParameter);
    if(work>limits.maxWorkBytes||n>limits.maxResultBytes/2)return R.failure(RasterImageError.budgetExceeded);
    if(cancelled(limits))return R.failure(RasterImageError.cancelled);
    Domain seedDomain,maskDomain;const a=gather(marker,roi,markerInput,validity,limits,seedDomain);if(a.hasError)return R.failure(a.error());
    const b=gather(mask,roi,maskInput,validity,limits,maskDomain);if(b.hasError)return R.failure(b.error());
    auto queue=new size_t[n];size_t head=0,tail=0;const dual=kind==MaskReconstruction.erosion;
    foreach(i;0..n)
    {
        maskDomain.valid[i]&=seedDomain.valid[i];
        if(!maskDomain.valid[i]){seedDomain.value[i]=0;continue;}
        const seed=dual?!seedDomain.value[i]:seedDomain.value[i]!=0;
        const allowed=dual?!maskDomain.value[i]:maskDomain.value[i]!=0;
        if(seed&&!allowed)return R.failure(RasterImageError.invalidParameter);
        seedDomain.value[i]=cast(ubyte)seed;if(seed)queue[tail++]=i;
    }
    size_t[8] neighbors;
    while(head<tail)
    {
        if(cancelled(limits))return R.failure(RasterImageError.cancelled);
        const count=adjacent(queue[head++],roi.width,roi.height,connectivity,neighbors);
        foreach(j;neighbors[0..count])if(maskDomain.valid[j]&&!seedDomain.value[j])
        {
            const allowed=dual?!maskDomain.value[j]:maskDomain.value[j]!=0;
            if(allowed){seedDomain.value[j]=1;queue[tail++]=j;}
        }
    }
    if(dual)foreach(ref v;seedDomain.value)v=cast(ubyte)!v;
    return binaryResult(maskDomain,seedDomain.value,limits);
}

/// Keep marker/mask roles and connectivity visible in the UFCS call.
@safe unittest
{
    auto source=RasterView!ubyte.init;
    auto result=source.tryReconstructMaskOwned(source,Region2D(0,0,3,3),MaskInput.init,MaskInput.init,
        MaskReconstruction.dilation,MaskConnectivity.eight,ImageOperationLimits(4096,4096));
    assert(result.hasError);
}

/// Size-based object/hole cleanup; `.init` changes no available pixel.
struct MaskCleanupOptions
{
    /// Remove foreground components with fewer pixels; zero/one disables removal.
    size_t minObjectPixels;
    /// Fill enclosed background components with at most this many pixels; zero disables filling.
    size_t maxHolePixels;
    /// Foreground connectivity; hole connectivity uses the complementary convention.
    MaskConnectivity objects=MaskConnectivity.eight;
}

private Status cleanupComponents(ref Domain domain,MaskCleanupOptions options,scope ImageOperationLimits limits)
{
    const n=domain.length,roi=domain.roi;
    if(n>=uint.max)return Status.failure(RasterImageError.budgetExceeded);
    size_t base=0;if(!addBytes(base,n,2+uint.sizeof)||!addBytes(base,n+1,1))return Status.failure(RasterImageError.invalidParameter);
    size_t scratch;
    try {scratch=componentScratchBytes(cast(uint)n);}
    catch(ComponentFailure error){return Status.failure(RasterImageError.budgetExceeded);}
    if(base>limits.maxWorkBytes||scratch>limits.maxWorkBytes-base)return Status.failure(RasterImageError.budgetExceeded);
    auto labels=new uint[n];auto keep=new ubyte[n+1];
    auto values=domain.value,available=domain.valid;
    foreach(pass;0..2)
    {
        const holes=pass==1;
        if((!holes&&options.minObjectPixels<=1)||(holes&&!options.maxHolePixels))continue;
        labels[]=0;keep[]=0;
        ComponentReader reader=(Region2D row,scope ComponentSample[] output) @safe
        {
            foreach(k,ref value;output)
            {
                const i=(row.y-roi.y)*roi.width+row.x-roi.x+k;value=ComponentSample.init;
                value.valid=available[i]!=0;value.state=(holes?!values[i]:values[i]!=0)?ComponentSample.State.candidate:ComponentSample.State.excluded;
            }
        };
        ComponentStore store;
        store.read=(Region2D row,scope uint[] output) @safe {const i=(row.y-roi.y)*roi.width+row.x-roi.x;output[]=labels[i..i+output.length];};
        store.write=(Region2D row,scope const(uint)[] input) @safe {const i=(row.y-roi.y)*roi.width+row.x-roi.x;labels[i..i+input.length]=input[];};
        ComponentPolicy policy;policy.diagonal=holes?options.objects==MaskConnectivity.four:options.objects==MaskConnectivity.eight;
        bool inQuery=false;
        try
        {
            labelComponents(roi,reader,store,policy,cast(uint)n,256,
                (ComponentStatistics stats) @safe
                {
                    const border=stats.bounds.x==roi.x||stats.bounds.y==roi.y||
                        stats.bounds.x+stats.bounds.width==roi.x+roi.width||stats.bounds.y+stats.bounds.height==roi.y+roi.height;
                    keep[stats.id]=cast(ubyte)(holes?stats.pixels<=options.maxHolePixels&&!border:stats.pixels>=options.minObjectPixels);
                },null,null,ComponentProvenance.init,limits.maxWorkBytes-base,
                () @safe {inQuery=true;const stop=cancelled(limits);inQuery=false;return stop;});
        }
        catch(ComponentFailure error)
        {
            if(inQuery)throw error;
            return Status.failure(error.reason==ComponentError.cancelled?RasterImageError.cancelled:
                error.reason==ComponentError.scratchBudgetExceeded?RasterImageError.budgetExceeded:RasterImageError.sampleFailure);
        }
        if(holes)
        {
            const connectivity=policy.diagonal?MaskConnectivity.eight:MaskConnectivity.four;size_t[8] neighbors;
            foreach(i;0..n)if(labels[i])
            {
                if(i%roi.width==0&&cancelled(limits))return Status.failure(RasterImageError.cancelled);
                const count=adjacent(i,roi.width,roi.height,connectivity,neighbors);
                foreach(j;neighbors[0..count])if(!available[j])keep[labels[i]]=0;
            }
        }
        foreach(i;0..n)if(labels[i])values[i]=cast(ubyte)(keep[labels[i]]!=0);
    }
    return Status.success();
}

/++
Remove small objects and fill enclosed small holes using canonical component labels.
Choose foreground connectivity explicitly; background uses its complement to
avoid treating diagonal contacts as simultaneously connected objects and holes.
Background touching the domain edge or unavailable support is not filled.

Params:
    source = Stable borrowed byte observations; zero is valid background.
    roi = Complete fixed topology domain, not an independently tileable crop.
    input = Value and optional internal validity-plane indices.
    options = Object removal and hole filling thresholds in pixel counts; zero disables each operation.
    limits = Two-plane result, scratch/label payload and cancellation budgets.
    validity = Optional one-plane full-source availability, combined with input validity.
Returns: Independently owned 0/255 value/validity planes or an error without a
partial owner. Object removal happens first; hole filling sees that result.
Neutral options copy available membership. Unavailable centers remain 0/0.
Working storage includes byte snapshots, labels/decisions and the existing
component engine's conservative per-pixel provisional-label capacity. It excludes
metadata, scalar stack, allocator overhead and total-process/RSS memory. Source
is unchanged; keep all backing stable throughout the synchronous call.
Throws: Allocation and cancellation-query exceptions propagate. Component
validation failures become RasterImageError; user callback exceptions remain
exceptions. Cancellation is checked per source/component/output block and at publication.
+/
Result!(RasterLease!ubyte,RasterImageError) tryCleanMaskOwned(scope RasterView!ubyte source,
    Region2D roi,MaskInput input,MaskCleanupOptions options,scope ImageOperationLimits limits,
    scope RasterView!ubyte validity=RasterView!ubyte.init)
{
    alias R=Result!(RasterLease!ubyte,RasterImageError);
    size_t n;const check=checked(source,roi,input,validity,n);if(check.hasError)return R.failure(check.error());
    if(cast(uint)options.objects>MaskConnectivity.max)return R.failure(RasterImageError.invalidParameter);
    if(n>limits.maxWorkBytes/2||n>limits.maxResultBytes/2)return R.failure(RasterImageError.budgetExceeded);
    if(cancelled(limits))return R.failure(RasterImageError.cancelled);
    Domain domain;const gathered=gather(source,roi,input,validity,limits,domain);if(gathered.hasError)return R.failure(gathered.error());
    if(options.minObjectPixels>1||options.maxHolePixels)
    {const result=cleanupComponents(domain,options,limits);if(result.hasError)return R.failure(result.error());}
    return binaryResult(domain,domain.value,limits);
}

/// Configure size thresholds in pixels, independently of opacity or sample magnitude.
@safe unittest
{
    MaskCleanupOptions options;options.minObjectPixels=3;options.maxHolePixels=8;
    auto result=RasterView!ubyte.init.tryCleanMaskOwned(Region2D(0,0,3,3),MaskInput.init,options,ImageOperationLimits(4096,65536));
    assert(result.hasError);
}

/++
Thin an object mask to a topological skeleton using Guo–Hall subiterations.
Use this for connectivity-preserving centerline candidates. It is not a
distance-ridge medial axis. Foreground is eight-connected, background is
four-connected; outside and unavailable support are closed background.

Params:
    source = Borrowed binary byte observations; zero/nonzero is background/foreground.
    roi = Complete fixed topology domain, not an independently tileable crop.
    input = Explicit value and optional internal validity planes.
    limits = Two-plane result, three-byte-per-pixel scratch and cancellation budgets.
    validity = Optional full-source availability mask, combined with input validity.
Returns: Independently owned 0/255 value/validity planes or an error without a
partial owner. Unavailable centers store 0/0. Subiterations delete simultaneously,
repeat until unchanged and never add foreground. Empty input remains empty;
full finite masks use false exterior support. Source is unchanged and must stay
stable. Work/result limits exclude metadata, scalar stack and allocator/RSS.
Throws: Allocation and cancellation-query exceptions propagate. Cancellation is
checked per subiteration/source/output row and before publication. Runtime grows
with pixels times subiterations; there is no fixed-halo or frame-rate promise.
+/
Result!(RasterLease!ubyte,RasterImageError) trySkeletonizeOwned(scope RasterView!ubyte source,
    Region2D roi,MaskInput input,scope ImageOperationLimits limits,scope RasterView!ubyte validity=RasterView!ubyte.init)
{
    alias R=Result!(RasterLease!ubyte,RasterImageError);
    size_t n;const check=checked(source,roi,input,validity,n);if(check.hasError)return R.failure(check.error());
    if(n>limits.maxWorkBytes/3||n>limits.maxResultBytes/2)return R.failure(RasterImageError.budgetExceeded);
    if(cancelled(limits))return R.failure(RasterImageError.cancelled);
    Domain domain;const gathered=gather(source,roi,input,validity,limits,domain);if(gathered.hasError)return R.failure(gathered.error());
    auto remove=new ubyte[n];
    bool at(long x,long y)
    {return x>=0&&y>=0&&x<roi.width&&y<roi.height&&domain.value[cast(size_t)y*roi.width+cast(size_t)x]!=0;}
    bool changed;
    do
    {
        changed=false;
        foreach(phase;0..2)
        {
            remove[]=0;
            foreach(y;0..roi.height)
            {
                if(cancelled(limits))return R.failure(RasterImageError.cancelled);
                foreach(x;0..roi.width)if(domain.value[y*roi.width+x])
                {
                    const xx=cast(long)x,yy=cast(long)y;
                    // East, northeast, north, northwest, west, southwest,
                    // south, southeast: Guo–Hall's alternating neighbor pairs.
                    bool[8] p=[at(xx+1,yy),at(xx+1,yy-1),at(xx,yy-1),at(xx-1,yy-1),at(xx-1,yy),at(xx-1,yy+1),at(xx,yy+1),at(xx+1,yy+1)];
                    uint transitions=0,n1=0,n2=0;
                    foreach(i;0..4)
                    {
                        const k=2*i;
                        transitions+=!p[k]&&(p[k+1]||p[(k+2)%8]);
                        n1+=p[k]||p[k+1];n2+=p[k+1]||p[(k+2)%8];
                    }
                    if(transitions!=1||min(n1,n2)<2||min(n1,n2)>3)continue;
                    const preserve=phase==0?(p[1]||p[2]||!p[7])&&p[0]:(p[5]||p[6]||!p[3])&&p[4];
                    if(!preserve)remove[y*roi.width+x]=1;
                }
            }
            foreach(i;0..n)if(remove[i]){domain.value[i]=0;changed=true;}
        }
    }while(changed);
    return binaryResult(domain,domain.value,limits);
}

/// Skeleton output keeps validity separate from background, and reports missing sources.
@safe unittest
{
    auto result=RasterView!ubyte.init.trySkeletonizeOwned(Region2D(0,0,3,3),MaskInput.init,ImageOperationLimits(4096,4096));
    assert(result.hasError);
}

/// Integer footprint offset; `.init` is the center sample (0,0).
struct MaskOffset
{
    /// Column displacement in pixels; admitted range [-128,128].
    int x;
    /// Row displacement in pixels; admitted range [-128,128].
    int y;
}
/// Binary footprint operation; `.init` is dilation.
enum MaskMorphology : ubyte
{
    /// Minkowski dilation samples source at output minus offset.
    dilate,
    /// Erosion samples source at output plus offset.
    erode,
    /// Erode then dilate on the same bounded domain.
    opening,
    /// Dilate then erode on the same bounded domain.
    closing
}

/++
Apply an explicitly declared binary structuring-element footprint.
Use sparse/asymmetric footprints when a square-radius primitive is unsuitable.
Dilation reflects offsets, erosion does not. Opening/closing compose these
bounded-domain operations; each pass uses the same explicit outside value.

Params:
    source = Stable borrowed byte observations with no inferred alpha meaning.
    roi = Complete operation domain and output origin in source coordinates.
    input = Value and optional availability-plane indices.
    footprint = Borrowed nonempty offsets, at most 66049 entries in [-128,128] on each axis; duplicates do not change binary results.
    operation = Dilation, erosion or their two-pass composition.
    limits = Two-plane result and scratch payload budgets plus cancellation.
    outsideForeground = False background or true foreground outside roi, independently of NoData.
    validity = Optional full-source availability; unavailable interior support is always false, and unavailable centers remain invalid.
Returns: Independent 0/255 value/validity owner, or an error without a partial
owner. Footprints are snapshotted before cancellation callbacks. Source/mask
backing must stay stable; source is unchanged. Scratch includes three byte planes
and the copied offsets; metadata, scalar stack, allocator overhead and RSS are excluded.
Throws: Allocation and cancellation-query exceptions propagate. Work is pixels
times footprint size (twice for opening/closing). Cancellation is checked per
source/output row and before publication; one footprint evaluation is uninterrupted.
+/
Result!(RasterLease!ubyte,RasterImageError) tryMaskMorphologyOwned(scope RasterView!ubyte source,
    Region2D roi,MaskInput input,scope const(MaskOffset)[] footprint,MaskMorphology operation,
    scope ImageOperationLimits limits,bool outsideForeground=false,scope RasterView!ubyte validity=RasterView!ubyte.init)
{
    alias R=Result!(RasterLease!ubyte,RasterImageError);
    size_t n;const check=checked(source,roi,input,validity,n);if(check.hasError)return R.failure(check.error());
    if(!footprint.length||footprint.length>66049||cast(uint)operation>MaskMorphology.max)return R.failure(RasterImageError.invalidParameter);
    foreach(p;footprint)if(p.x< -128||p.x>128||p.y< -128||p.y>128)return R.failure(RasterImageError.invalidParameter);
    size_t work=0;if(!addBytes(work,n,3)||!addBytes(work,footprint.length,MaskOffset.sizeof))return R.failure(RasterImageError.invalidParameter);
    if(work>limits.maxWorkBytes||n>limits.maxResultBytes/2)return R.failure(RasterImageError.budgetExceeded);
    auto offsets=footprint.dup;
    if(cancelled(limits))return R.failure(RasterImageError.cancelled);
    Domain domain;const gathered=gather(source,roi,input,validity,limits,domain);if(gathered.hasError)return R.failure(gathered.error());
    auto temporary=new ubyte[n];const passes=operation==MaskMorphology.opening||operation==MaskMorphology.closing?2:1;
    foreach(pass;0..passes)
    {
        const dilate=operation==MaskMorphology.dilate||(operation==MaskMorphology.opening?pass==1:operation==MaskMorphology.closing&&pass==0);
        auto src=pass==0?domain.value:temporary;auto dst=pass==0?temporary:domain.value;
        foreach(y;0..roi.height)
        {
            if(cancelled(limits))return R.failure(RasterImageError.cancelled);
            foreach(x;0..roi.width)
            {
                const i=y*roi.width+x;bool value=!dilate;
                if(!domain.valid[i]){dst[i]=0;continue;}
                foreach(p;offsets)
                {
                    const nx=cast(long)x+(dilate?-p.x:p.x),ny=cast(long)y+(dilate?-p.y:p.y);
                    const inside=nx>=0&&ny>=0&&nx<roi.width&&ny<roi.height;
                    const observed=inside?src[cast(size_t)ny*roi.width+cast(size_t)nx]!=0:outsideForeground;
                    if(dilate&&observed){value=true;break;}
                    if(!dilate&&!observed){value=false;break;}
                }
                dst[i]=cast(ubyte)value;
            }
        }
    }
    return binaryResult(domain,passes==1?temporary:domain.value,limits);
}

/// Declare a sparse cross rather than inferring a footprint from radius alone.
@safe unittest
{
    MaskOffset[5] cross=[MaskOffset(0,0),MaskOffset(-1,0),MaskOffset(1,0),MaskOffset(0,-1),MaskOffset(0,1)];
    auto result=RasterView!ubyte.init.tryMaskMorphologyOwned(Region2D(0,0,3,3),MaskInput.init,cross[],MaskMorphology.dilate,ImageOperationLimits(4096,4096));
    assert(result.hasError);
}
