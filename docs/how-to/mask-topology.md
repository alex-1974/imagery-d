# Measure and clean binary regions

This develop addition after v0.5.0 accepts byte raster views through the direct
import `imagery.mask_topology`. Select a value plane and optional validity plane
with `MaskInput`. Zero is background and any nonzero value is foreground.
Unrelated planes, alpha and zero-valued observations do not imply missing data.

| Task | Entry point |
| --- | --- |
| Euclidean distance and nearest background | `source.tryDistanceTransformOwned(...)` |
| Topological thinning | `source.trySkeletonizeOwned(...)` |
| Remove small objects and fill enclosed holes | `source.tryCleanMaskOwned(...)` |
| Grow a marker under a mask, or its erosion dual | `marker.tryReconstructMaskOwned(...)` |
| Sparse/asymmetric binary footprints | `source.tryMaskMorphologyOwned(...)` |

The ROI is the complete analysis domain. Distances, topology, reconstruction and
component size can change when input is cropped. Compute a fixed complete domain
and crop finalized results for a viewport. A fixed local halo does not make
these global results independently tileable. Footprint operations also declare
this bounded-domain border convention; opening/closing apply it on each pass.

## Compose threshold masks, cleanup, skeletons and distances

Threshold owners already provide byte value/validity planes. Pass their view
with `MaskInput(0,1)` to preserve that distinction without copying. This complete
example constructs the same layout directly, removes an isolated pixel, fills
a one-pixel enclosed hole, and obtains a skeleton and distance field.

```d
import imagery.mask_topology;
import imagery.raster_ops : ImageOperationLimits;
import raster : RasterLease, OwnedByteResource, PlaneByteLayout, Region2D,
    tryAdoptMallocResource, tryImportOwnedRaster;
import core.stdc.stdlib : malloc, free;
import std.exception : enforce;

RasterLease!ubyte fixture() @trusted
{
    // Example setup only: the validated owner takes the entire allocation.
    auto memory=cast(ubyte*)malloc(9*7*2);
    enforce(memory !is null);
    foreach(y;0..7)foreach(x;0..9)
    {
        const member=(x>=2&&x<=6&&y>=1&&y<=5)&&!(x==4&&y==3);
        memory[2*(y*9+x)]=cast(ubyte)(member||(x==0&&y==0)?255:0);
        memory[2*(y*9+x)+1]=255;
    }
    OwnedByteResource resource;
    if(!tryAdoptMallocResource(memory,9*7*2,resource)){free(memory);enforce(false);}
    RasterLease!ubyte owner;
    enforce(tryImportOwnedRaster!ubyte(resource,
        [PlaneByteLayout(0,18,2),PlaneByteLayout(1,18,2)],
        Region2D(0,0,9,7),owner).ok);
    return owner;
}

void main() @safe
{
    auto source=fixture();
    const roi=Region2D(0,0,9,7),input=MaskInput(0,1);
    auto limits=ImageOperationLimits(1_000_000,1_000_000);
    MaskCleanupOptions options;
    options.minObjectPixels=3;
    options.maxHolePixels=1;
    auto cleanedStatus=source.view.tryCleanMaskOwned(roi,input,options,limits);
    enforce(cleanedStatus.hasValue);
    auto cleaned=cleanedStatus.value();
    auto skeletonStatus=cleaned.view.trySkeletonizeOwned(roi,input,limits);
    enforce(skeletonStatus.hasValue);
    auto skeleton=skeletonStatus.value();
    auto distanceStatus=cleaned.view.tryDistanceTransformOwned(roi,input,
        DistanceOptions(1,1),limits);
    enforce(distanceStatus.hasValue);
    auto distance=distanceStatus.value();
    double thicknessRadius,available;
    enforce(distance.view.trySample(DistancePlane.distance,4,3,thicknessRadius));
    enforce(distance.view.trySample(DistancePlane.validity,4,3,available));
    enforce(thicknessRadius==3&&available==1);
}
```

Every binary result has value/validity byte planes, each 0/255. Valid background
is `(0,255)` and an unavailable center is `(0,0)`. Reconstruction combines marker,
mask and external availability. A source validity plane is optional; select it
explicitly when it represents availability. An unrelated zero alpha plane is
ignored when `validityPlane=size_t.max`.

All binary and distance owners start at local `(0,0)` and have the ROI's width
and height. For example, after cleaning source ROI `(1,1,3,1)`, use
`Region2D(0,0,3,1)` on the cleaned owner's view for thinning or distances;
reusing `(1,1,3,1)` would be outside that 3x1 view. Keep the earlier `(1,1)`
offset externally when translating later provenance to the original image.

## Distances and nearest-source provenance

Distance output has four double planes: distance, nearest-background x and y,
and 0/1 validity. Background points to itself with zero distance and validity
one. Missing centers and foreground with no background seeds store four zeros.
Thus valid zero distance is distinguishable from undefined distance.

Spacings are finite, positive center distances along orthogonal image axes, in
caller-chosen common units. They do not infer a CRS, geodesic metric or camera
calibration. Exactly equal squared physical distances choose the lowest source
row, then column. Fixed exact dyadic comparisons retain tiny contributions when
ordinary rounded distances agree. Returned distances remain binary64 numeric
approximations; a nonrepresentable result fails rather than becoming zero.

Nearest coordinates are full coordinates in the passed source view. With
`outsideBackground=true`, an immediate one-cell exterior shell supplies seeds,
so coordinates may be one cell outside the ROI. By default the border supplies
no extra background. Unavailable cells are not seeds; straight Euclidean distance
is not a geodesic path around NoData barriers. If earlier operations returned a
zero-origin owner, keep its original grid/ROI origin externally when translating
these coordinates back to an earlier image.

## Topology, reconstruction and footprints

Thinning uses Guo–Hall simultaneous subiterations with eight-connected
foreground and four-connected background. Outside and unavailable support are
false. It preserves topological centerline candidates; it is not a distance-ridge
medial axis or a guaranteed geometric centerline. Empty input remains empty;
a finite full mask uses false exterior support. Cleanup defaults to the same
8/4 convention; choose four-connected objects to get eight-connected holes.
Object removal happens before hole filling. Holes touching the domain boundary
or unavailable neighbors are not filled. Size thresholds count pixels, not area
in physical units.

Reconstruction dilation requires marker foreground to be a subset of mask
foreground. Its erosion dual requires the marker to contain the mask. Only
available cells participate; unavailable cells are closed flood barriers.
There is no implicit exterior seed. Four/eight adjacency is explicit, including
diagonal contact. Each pixel enters the bounded queue at most once.

Footprints are nonempty integer-offset lists, with coordinates in [-128,128]
and at most 66049 entries. Duplicates do not change binary results. Dilation
samples output-minus-offset; erosion uses output-plus-offset. Opening is erosion
then dilation, closing the reverse. Each pass uses the same explicit outside
foreground/background value; unavailable interior support remains false.
Footprints are snapshotted before cancellation callbacks can change the caller's
list. Keep pixel/mask backing stable throughout every synchronous call.

## Failure, memory and runtime

ImageOperationLimits separately bounds new owned pixels and admitted dynamic
work payload. Distance pixels use 32 bytes per output, binary pixels two.
Distance work is a pair of source byte snapshots, a horizontal nearest-seed
array and axis envelopes. Integer crossings are verified; difficult crossings
use binary search, giving O(pixels log height) worst-case work and linear dynamic
storage. Fixed exact-arithmetic stack values are excluded from payload limits.
Thinning uses three byte planes and repeated subiterations. Reconstruction adds
a size_t queue to four byte snapshots. Footprints use three byte planes plus
their offset snapshot.

Cleanup reuses the established canonical component engine, including its
conservative provisional-label storage and statistics machinery. A horizontal
candidate-run count bounds provisional labels before each pass; holes are
recounted after object removal. This avoids reserving a full statistics record
for every pixel when a mask has broad solid regions. This may need
substantially more work memory than a specialized count-only routine. Neutral
cleanup avoids component work. Neither work nor result caps include metadata,
allocator overhead, inputs, unreachable GC blocks or independent previous
outputs; they are not total-process/RSS bounds.

Returned failures publish no partial owner and never change source pixels.
Allocation and cancellation-query exceptions propagate. Cancellation is
cooperative at documented row, block, queue and publication checkpoints; no
real-time interruption or general 60-fps guarantee applies. Numerical references,
compiled examples and normal-release measurements accompany integration.
