/++
Separate touching image objects by flooding elevation from caller-supplied markers.
Start with `tryMarkerWatershedOwned`; choose scalar/luminance units, four/eight
connectivity and availability explicitly. Positive uint markers name regions;
zero is unseeded. This operation is distinct from the approximate repeated-scan
`imagery.analysis.primitives.watershed` feature kernel.
+/
module imagery.watershed;
import imagery.raster_ops : ImageOperationLimits,RasterImageError,preflight,payload,allocateRaster;
import imagery.mask_topology : MaskConnectivity;
import imagery.threshold : ThresholdInput,ThresholdMissing,inputValid,measurement;
import imagery.result : Result,rasterSuccess;
import raster : RasterView,RasterLease,Region2D;
import std.algorithm : max;
@safe:

/// Ridge construction; `.init` floods membership without zero-label separators.
enum WatershedLinePolicy : ubyte
{
    /// Assign once on enqueue; no ridge cells, even at contacts of different labels.
    none,
    /// On pop, block nonmarkers touching a different assigned/protected positive label.
    blockConflicts
}
/// Elevation/marker flood policy; `.init` uses plane zero, four neighbors, missing exclusion and no lines.
struct WatershedOptions
{
    /// Explicit uint marker plane; other marker planes are ignored.
    size_t markerPlane;
    /// Four/eight sample neighbors; diagonal steps have no extra metric cost.
    MaskConnectivity connectivity=MaskConnectivity.four;
    /// Exclude unavailable/nonfinite/domain-invalid observations, or reject them.
    ThresholdMissing missing=ThresholdMissing.exclude;
    /// Optional procedural conflict barriers; not a universal one-pixel ridge guarantee.
    WatershedLinePolicy lines=WatershedLinePolicy.none;
}
/// uint output roles; `.init` is the label plane, not validity.
enum WatershedPlane : ubyte
{
    /// Original positive marker ID, or zero for unreached, excluded or ridge cells.
    label,
    /// One for an available observation, including unreached/ridge cells; zero otherwise.
    validity,
    /// One only for a blockConflicts ridge; otherwise zero, independently of label/validity.
    ridge
}
private struct FloodNode
{
    double level;
    ulong serial;
    uint index,label;
}
private bool precedes(FloodNode a,FloodNode b) pure nothrow @nogc
{return a.level<b.level||(a.level==b.level&&a.serial<b.serial);}
// Domain-specific fixed-capacity queue. Each pixel is admitted once, so heap
// capacity n is a hard payload bound; no growing generic container is hidden.
private void push(scope FloodNode[] heap,ref size_t count,FloodNode value) pure nothrow @nogc
{
    assert(count<heap.length);size_t at=count++;
    while(at){const parent=(at-1)/2;if(!precedes(value,heap[parent]))break;heap[at]=heap[parent];at=parent;}
    heap[at]=value;
}
private FloodNode pop(scope FloodNode[] heap,ref size_t count) pure nothrow @nogc
{
    assert(count);const value=heap[0],last=heap[--count];size_t at=0;
    while(at<count/2)
    {
        size_t child=2*at+1;if(child+1<count&&precedes(heap[child+1],heap[child]))++child;
        if(!precedes(heap[child],last))break;heap[at]=heap[child];at=child;
    }
    if(count)heap[at]=last;return value;
}
private bool stopped(scope ImageOperationLimits limits)
{return limits.cancelled !is null&&limits.cancelled();}

/++
Flood a complete elevation domain from explicit protected uint markers.
Params:
 T = ubyte, ushort, float or double elevation storage.
 elevation = Stable caller observations, interpreted by input without alpha inference.
 markers = Stable uint raster with the same full-source width/height; positive IDs seed regions.
 roi = Complete global analysis domain in source-view coordinates; output starts at local zero.
 input = Explicit raw/normalized scalar plane or declared straight-RGB luminance measurement.
 options = Marker plane, connectivity, missing policy and optional conflict barriers.
 limits = New result pixel bytes, explicit dynamic work payload and cancellation.
 validity = Optional one-plane full-source nonzero byte availability and analysis mask.
Returns: Independent three-plane uint raster, or error with no partial owner.
Label IDs are not compacted; adjacent markers, including uint.max, remain protected.
A marker on an excluded observation fails invalidSample. Unreached valid components
store (label0,validity1,ridge0); excluded cells store three zeros. Default no-line
mode floods each seeded connected component completely. All eligible markers are
queued initially in row-major order. Queue priority is max(parent flood level,
neighbor elevation), then unique insertion serial; equal-level expansion is FIFO.
Neighbors are visited row-major (north, west, east, south for four-connectivity).
These exact procedural rules define plateaus; label magnitude has no priority.
Each pixel is queued once at first discovery. In blockConflicts mode labels are
assigned on pop: an unprotected cell beside an already assigned/protected positive
label different from its candidate becomes a zero-label ridge and does not expand.
Protected adjacent markers are never erased, so a separator need not fit between
them. This policy may leave unseeded pockets or variable-width barriers; it is not
asserted identical to another library's watershed_line algorithm. No automatic
minima, compactness or path-distance weighting is inferred.
Invalid/unusable elevation yields invalidSource, an empty/outside/unrepresentable
ROI invalidRegion, and incompatible external availability invalidMask. Marker
extent/unsupported input or options yield invalidParameter; bad markerPlane yields
invalidChannels. Missing-reject or a positive marker on excluded support yields
invalidSample. Caps yield budgetExceeded, a positive query cancelled, failed
marker/availability reads sampleFailure, and failed output allocation/import
allocationFailed. Failed elevation measurements follow the missing policy. No
priority among simultaneous invalid conditions is promised.
Inputs stay unchanged and must remain stable through callbacks. No borrow survives.
Full-domain results cannot be reproduced by independent fixed-halo viewport tiles;
retain source ROI/grid offsets externally after this zero-origin operation.
Work is O(n log n). Explicit dynamic storage consists of n double observations,
n uint labels, n byte flags and n priority-queue entries. On qualified Linux
x86-64 with DMD 2.111–2.113/LDC 1.41–1.43, one queue entry uses 24 bytes,
so the conservative working payload is 37*n bytes. Other ABIs are not qualified
by that numeric coefficient; admission uses the actual internal layout. Newly owned output uses 12*n pixel bytes, separately
capped. Both caps exclude metadata/stack/allocator overhead, old results and RSS.
Pixel count is bounded by uint.max. Failure destroys staging; no partial raster
is published. Throws: Allocation and cancellation-query exceptions propagate.
Cancellation is checked per snapshot/seed/output row, per 256 pops and before
publication; it is cooperative, not a real-time deadline.
+/
Result!(RasterLease!uint,RasterImageError) tryMarkerWatershedOwned(T)(
    scope RasterView!T elevation,scope RasterView!uint markers,Region2D roi,
    ThresholdInput input,WatershedOptions options,scope ImageOperationLimits limits,
    scope RasterView!ubyte validity=RasterView!ubyte.init)
if(is(T==ubyte)||is(T==ushort)||is(T==float)||is(T==double))
{
    alias R=Result!(RasterLease!uint,RasterImageError);
    const check=preflight(elevation,roi,validity);if(check.hasError)return R.failure(check.error());
    if(!markers.planeCount||markers.width!=elevation.width||markers.height!=elevation.height)return R.failure(RasterImageError.invalidParameter);
    if(options.markerPlane>=markers.planeCount)return R.failure(RasterImageError.invalidChannels);
    if(!inputValid(input,elevation.planeCount)||cast(uint)options.connectivity>MaskConnectivity.max||cast(uint)options.missing>ThresholdMissing.max||cast(uint)options.lines>WatershedLinePolicy.max)return R.failure(RasterImageError.invalidParameter);
    const w=roi.width,h=roi.height,n=w*h;size_t bytes,work;
    if(n>uint.max||!payload(w,h,3,uint.sizeof,bytes)||bytes>limits.maxResultBytes||!payload(w,h,1,13+FloodNode.sizeof,work)||work>limits.maxWorkBytes)return R.failure(RasterImageError.budgetExceeded);
    if(stopped(limits))return R.failure(RasterImageError.cancelled);
    auto values=new double[n];auto labels=new uint[n];auto flags=new ubyte[n];auto heap=new FloodNode[n];
    foreach(y;0..h)
    {
        if(stopped(limits))return R.failure(RasterImageError.cancelled);
        foreach(x;0..w)
        {
            const i=y*w+x;ubyte available=1;uint marker;
            if(!markers.trySample(options.markerPlane,roi.x+x,roi.y+y,marker)||(validity.planeCount&&!validity.trySample(0,roi.x+x,roi.y+y,available)))return R.failure(RasterImageError.sampleFailure);
            const valid=available!=0&&measurement(elevation,roi.x+x,roi.y+y,input,values[i]);
            if(!valid&&(marker!=0||options.missing==ThresholdMissing.reject))return R.failure(RasterImageError.invalidSample);
            if(valid){flags[i]=cast(ubyte)(1|(marker?2:0));labels[i]=marker;}
        }
    }
    size_t count=0;ulong serial=0;
    foreach(y;0..h)
    {
        if(stopped(limits))return R.failure(RasterImageError.cancelled);
        foreach(x;0..w){const i=y*w+x;if(flags[i]&2){flags[i]|=4;push(heap,count,FloodNode(values[i],serial++,cast(uint)i,labels[i]));}}
    }
    size_t iterations=0;
    while(count)
    {
        if(iterations++%256==0&&stopped(limits))return R.failure(RasterImageError.cancelled);
        const node=pop(heap,count),i=node.index;const x=cast(long)(i%w),y=cast(long)(i/w);
        bool neighbor(long dx,long dy,out size_t index)
        {
            const nx=x+dx,ny=y+dy;if(nx<0||ny<0||nx>=w||ny>=h)return false;
            index=cast(size_t)ny*w+cast(size_t)nx;return (flags[index]&1)!=0;
        }
        if(options.lines==WatershedLinePolicy.blockConflicts&&!(flags[i]&2))
        {
            bool conflict=false;
            foreach(long dy;-1..2)foreach(long dx;-1..2)
            {
                if((dx==0&&dy==0)||(options.connectivity==MaskConnectivity.four&&dx!=0&&dy!=0))continue;
                size_t j;if(neighbor(dx,dy,j)&&labels[j]!=0&&labels[j]!=node.label)conflict=true;
            }
            if(conflict){flags[i]|=16;continue;}
            labels[i]=node.label;
        }
        foreach(long dy;-1..2)foreach(long dx;-1..2)
        {
            if((dx==0&&dy==0)||(options.connectivity==MaskConnectivity.four&&dx!=0&&dy!=0))continue;
            size_t j;if(!neighbor(dx,dy,j)||(flags[j]&4))continue;
            flags[j]|=4;if(options.lines==WatershedLinePolicy.none)labels[j]=node.label;
            push(heap,count,FloodNode(max(node.level,values[j]),serial++,cast(uint)j,node.label));
        }
    }
    RasterLease!uint owner;if(!allocateRaster(w,h,3,bytes,owner))return R.failure(RasterImageError.allocationFailed);
    bool writable;scope auto destination=owner.tryWritableView(writable);if(!writable)return R.failure(RasterImageError.sampleFailure);
    foreach(y;0..h)
    {
        if(stopped(limits))return R.failure(RasterImageError.cancelled);
        foreach(x;0..w)
        {
            const i=y*w+x;
            if(!destination.trySetSample(WatershedPlane.label,x,y,labels[i])||!destination.trySetSample(WatershedPlane.validity,x,y,cast(uint)((flags[i]&1)!=0))||!destination.trySetSample(WatershedPlane.ridge,x,y,cast(uint)((flags[i]&16)!=0)))return R.failure(RasterImageError.sampleFailure);
        }
    }
    if(stopped(limits))return R.failure(RasterImageError.cancelled);
    return rasterSuccess!RasterImageError(owner);
}

/// Separate touching objects with distance elevation and explicit markers using UFCS.
@system unittest
{
import imagery.watershed;
import imagery.threshold : ThresholdInput;
import imagery.mask_topology : MaskInput,DistanceOptions,DistancePlane,tryDistanceTransformOwned;
import imagery.raster_ops : ImageOperationLimits;
import raster : RasterLease,OwnedByteResource,PlaneByteLayout,Region2D,
    tryAdoptMallocResource,tryImportOwnedRaster;
import core.stdc.stdlib : malloc,free;
import std.exception : enforce;

RasterLease!T fixture(T)(bool markers) @trusted
{
    // Example setup only: 45 initialized POD samples; validated layout adopts them.
    auto memory=cast(T*)malloc(45*T.sizeof);enforce(memory !is null);memory[0..45]=0;
    foreach(y;0..5)foreach(x;0..9)
    {
        const dx=cast(double)x-2,ex=cast(double)x-6,dy=cast(double)y-2;
        memory[y*9+x]=cast(T)(markers?(y==2&&x==2?7:y==2&&x==6?11:0):
            (dx*dx+dy*dy<=6.25||ex*ex+dy*dy<=6.25?255:0));
    }
    OwnedByteResource backing;
    if(!tryAdoptMallocResource(memory,45*T.sizeof,backing)){free(memory);enforce(false);}
    RasterLease!T owner;
    enforce(tryImportOwnedRaster!T(backing,[PlaneByteLayout(0,9*T.sizeof,T.sizeof)],
        Region2D(0,0,9,5),owner).ok);
    return owner;
}

    auto mask=fixture!ubyte(false);auto markers=fixture!uint(true);
    const roi=Region2D(0,0,9,5);auto limits=ImageOperationLimits(1_000_000,1_000_000);
    auto distanceStatus=mask.view.tryDistanceTransformOwned(roi,MaskInput.init,
        DistanceOptions(1,1,true),limits);
    enforce(distanceStatus.hasValue);auto height=distanceStatus.value();
    // Peaks of distance become minima of elevation. Other distance/provenance
    // planes stay intact; the original binary mask supplies the analysis domain.
    {
        bool writable;scope auto view=height.tryWritableView(writable);enforce(writable);
        foreach(y;0..5)foreach(x;0..9)
        {
            double value;enforce(view.trySample(DistancePlane.distance,x,y,value));
            enforce(view.trySetSample(DistancePlane.distance,x,y,-value));
        }
    }
    auto status=height.view.tryMarkerWatershedOwned(markers.view,roi,
        ThresholdInput.init,WatershedOptions.init,limits,mask.view);
    enforce(status.hasValue);auto separated=status.value();uint left,right,available;
    enforce(separated.view.trySample(WatershedPlane.label,2,2,left)&&left==7);
    enforce(separated.view.trySample(WatershedPlane.label,6,2,right)&&right==11);
    enforce(separated.view.trySample(WatershedPlane.validity,0,0,available)&&available==0);
    mask=RasterLease!ubyte.init;markers=RasterLease!uint.init;height=RasterLease!double.init;
    enforce(separated.view.trySample(WatershedPlane.label,2,2,left)&&left==7);
}
