# Separate touching objects with supplied markers

This develop addition after v0.5.0 is a direct typed image operation. Import
`imagery.watershed` and call `height.tryMarkerWatershedOwned(markers, ...)`.
Elevation accepts ubyte/ushort/float/double through ThresholdInput's explicit raw,
normalized or declared straight-RGB luminance measurement. Marker IDs use uint;
positive values name regions, zero is unseeded. Labels are preserved, not compacted.

## Use distance peaks as marker basins

This complete program separates two touching objects. It negates the owned
Euclidean distance plane to make object interiors low elevation, chooses two
explicit seed pixels, and uses the original foreground as the analysis mask.
Marker selection is caller policy; this operation does not infer local minima.

```d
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
void main() @safe
{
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
```

ThresholdInput comes from imagery.threshold; shared budgets from
imagery.raster_ops. The returned raster-d owner has local origin zero and three
uint planes: original label, availability0/1 and ridge0/1. Keep prior source ROI
and grid offsets externally. A valid unseeded component stores (0,1,0); a missing
observation stores three zeros. A conflict ridge stores (0,1,1). Alpha is never
implicitly a domain mask. External availability is a single-plane full-source
byte view; markers have the elevation's full source width/height.

## Deterministic plateau competition

Choose four or eight neighbors explicitly. The complete ROI is a global domain;
independent fixed-halo viewport tiles cannot reproduce its watershed. A pixel is
queued at first discovery once. Every positive marker starts protected, with
unique insertion order from top row to bottom and left to right. Queue priority
is propagated flood height `max(parent height, next elevation)`, then insertion
order. Neighbors are visited row-major (north, west, east, south for four). Equal
heights therefore spread in FIFO order. Label magnitude gives no priority.

Default no-line mode assigns each reached cell on enqueue. All connected valid
cells with a seed get a label. Unseeded components stay zero/available; supplied
markers outside the ROI are outside this run. A positive marker on an excluded
observation inside the ROI fails rather than disappearing silently.

For `WatershedLinePolicy.blockConflicts`, assign on pop. A nonmarker touching an
already assigned/protected positive label different from its candidate becomes
a zero-label barrier and does not expand. Protected adjacent markers keep their
labels; a separator need not fit between them. Barrier width/topology and complete
coverage behind barriers are not universally guaranteed. The explicit ridge
plane distinguishes these barriers from unreached areas. This procedural policy
is not asserted identical to scikit-image's watershed_line; callers needing that
exact algorithm should not substitute the flag by name. No compactness or path-
distance weighting is included.

The existing approximate repeated-scan watershed in imagery.analysis.primitives
and the feature Engine remains available under its original contract. Use this
new operation for explicit marker IDs, bounded priority flooding and defined
plateau behavior; no existing algorithm is silently replaced.

## Failures, ownership and budgets

ThresholdMissing.exclude omits nonfinite, unavailable or measurement-domain-invalid
observations. Reject yields invalidSample, as does a positive marker on excluded
support. Wrong source/ROI/external mask yields invalidSource/invalidRegion/
invalidMask; mismatched marker extent or unsupported options yields
invalidParameter, bad marker plane invalidChannels. Insufficient caps yield
budgetExceeded, a positive query cancelled, failed marker/availability reads
sampleFailure, and failed owned allocation/import allocationFailed. Failed
elevation measurements follow the selected missing policy. Allocation/query exceptions
can still propagate. No priority among simultaneous invalid conditions is promised.

Source/markers/mask remain unchanged and stable through the call; no borrow
survives. Retained output remains readable after input/Result release. Working
storage is a double snapshot, uint labels, byte flags and n-entry fixed-capacity
heap: conservative 37*n explicit bytes on qualified Linux x86-64
(DMD 2.111–2.113/LDC 1.41–1.43; 24-byte queue entries). Other ABIs are not
qualified by that coefficient; admission uses their actual internal layout. Owned output
is 12*n pixel bytes, separately capped. Metadata, stack, allocator overhead,
existing inputs/results and process RSS are excluded. Both default caps are zero;
there is no hidden growing queue, second raster owner or universal memory limit.

Time is O(n log n). Pixel count is bounded by uint.max. Cancellation is cooperative
per source/seed/output row, per 256 pops and before publication. A failed Result
contains no partial owner and staging is discarded; this is not a real-time
latency guarantee. No broader 60-fps claim is made for this operation.
