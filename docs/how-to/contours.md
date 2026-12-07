# Extract ordered regions and scalar curves

This develop addition after v0.5.0 is a direct image-domain API. Import
`imagery.contours`; no Engine, CRS, codec or scene metadata is required.

| Input and task | UFCS entry point | Geometry |
| --- | --- | --- |
| Byte mask, any nonzero member | `source.tryMaskContoursOwned(...)` | Pixel-cell rings, synthetic label 1 |
| uint positive object IDs | `source.tryLabelContoursOwned(...)` | Pixel-cell rings, original labels |
| ubyte/ushort/float/double scalar or RGB luminance | `source.tryIsolinesOwned(...)` | Interpolated center-grid curves, label 1 |
| Optional tolerance reduction | `rings.trySimplifyContoursOwned(...)` | Vertex subsets through published geo-d |

## Retain label, origin and ownership

The complete program exercises all extraction families and the optional adapter.
It constructs a ring with one hole in a nonzero ROI; an application can pass a
threshold owner's value/availability planes with `MaskInput(0,1)` instead.

```d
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
void main() @safe
{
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
```

The default and `no-io` configurations expose the adapter call and report
`invalidParameter` because geo-d is disabled. Choose imagery-d's `geometry`
configuration to depend on published geo-d 3.x and enable it; this configuration
has no automatic image ingestion. Extraction itself has no geo dependency.
An external consumer enables the dependency configuration explicitly, for example:

```json
{
  "name": "contour-consumer", "targetType": "executable",
  "dependencies": {"imagery-d": {"path": "/path/to/imagery-d"}},
  "subConfigurations": {"imagery-d": "geometry"}
}
```

This selects imagery-d's adapter; `--config=geometry` alone selects a
configuration of the consumer package. In an enabled consumer, require
`adapted.hasValue` rather than accepting the disabled branch of the portable
example. The adapter's reference links to its successful shared UFCS example.

Geometry values copy immutable arrays and remain usable after input owners and
Result carriers go away. Copies share immutable storage. `ContourSet.init` is
invalid; a successful empty set has a valid sourceRegion and no paths.

## Pixel geometry and topology

Coordinates refer to the passed source view with downward y. Integer sample
centers have cell edges at plus/minus half a pixel. Rings repeat the first point
and start at the lowest row, then column. Foreground lies on the right, so image
exteriors have positive signed area and holes negative area. Area is exactly the
number of enclosed signed cells; perimeter counts unit cell edges, not a smoothed
physical perimeter. The ROI's one-past endpoints `roi.x + roi.width` and
`roi.y + roi.height` must each be at most 2^24; a small ROI with a larger absolute
offset is rejected with `invalidRegion`. The full source may be larger if this
ROI fits. Grid/edge indexing is bounded before allocation. Extracted paths retain all unit edges.

Foreground interiors use four-connectivity and exclusions eight-connectivity.
Diagonal contacts split interiors; weak rings may revisit a vertex. Shared label
boundaries appear twice in opposite directions. `parent` is the smallest containing
ring of the same label, including nested islands. Other labels can occupy a hole.
These digital rules do not imply OGC-valid simple polygons. `notChecked` is the
normal extraction validity. Build any consumer geo polygon with one shell and its
holes explicitly; geo-d rings are implicitly closed, so omit our repeated last point.

The ROI is the complete domain. Border-touching cell rings close along its edge;
`touchesDomainEdge` marks this. Unavailable cells are excluded and flagged by
`touchesUnavailable`; this does not assert observed background there. Label zero
is valid background. Mask value and availability planes are independent and an
optional full-source one-plane byte validity view is combined with them. Alpha
is not inferred. Cropping before extraction can change connectivity and nesting;
compute the full chosen domain before display cropping. After a prior zero-origin
owned raster operation, keep its original offset externally.

## Scalar curves and equality

ThresholdInput chooses raw/normalized plane measurements or declared straight-RGB
linear/sRGB luminance. Levels use those units. Finite values are classified by
explicit `>` or `>=`; default high-side saddle connectivity is four, optionally
eight. Entire four-corner cells touching unavailable/nonfinite/out-of-domain data
are omitted under exclude, or the request fails under reject. Fewer than two
rows/columns produces no curves but still validates observations.

Marching squares linearly interpolates pixel-center edges. It does not construct
a bilinear curved level set. High values lie to the right; closed paths repeat
closure and use canonical starts, while open paths keep high-side direction.
Parent indices remain size_t.max. Unique open arrivals/departures at an exactly
level-valued corner join without an epsilon; ambiguous multiple arrivals/departures
retain their edge-graph separation. Adjacent coincident points are compacted;
zero-dimensional paths and loops with fewer than three distinct points are omitted.
Length/area are binary64 Euclidean approximations, not exact cell measurements.

## Simplification and explicit limits

The geo-d adapter uses computed point-to-segment Douglas–Peucker thresholds,
keeps ordered source vertices/endpoints/closure, and measures current geometry
beside original source metrics. Degenerate/reversed closed reductions fall back
to the original ring. It rejects already simplified sets to avoid silently
accumulating error. Each closed ring is independently validated; `valid` does
not promise correct hole nesting, cross-ring/label contacts or full polygon
validity. Parent/label fields remain extraction provenance. Positive tolerance
can change these relationships. The adapter does not invoke geo-d's potentially
allocating whole-polygon validation under an unverified scratch cap.

ContourLimits separately caps new immutable payload, explicit dynamic snapshots,
maps/staging/provider workspace, stored vertices and paths (including holes).
All default caps are zero. Old results, source storage, fixed stack, metadata,
allocator overhead and process RSS are excluded. Cell storage is linear in pixels
and edges; hierarchy lookup can cost O(paths*edges). Scalar graph construction
is linear. The optional provider can cost quadratic time per path; its calls are
allocation-free but cannot be cancelled mid-call. Cancellation is cooperative
between rows/blocks/paths and before publication. No failed Result contains a
partial set and inputs stay unchanged. Allocation/query exceptions propagate.


## Handle errors

Extraction returns invalidSource for an unusable source, invalidRegion for an
empty/outside/unrepresentable ROI (including the endpoint bound), invalidChannels
for bad value/label/availability-plane choices, and invalidMask for incompatible external
availability. Isolines use invalidParameter for unsupported measurement/options
or nonfinite levels and invalidSample for missing-reject observations. Caps
return budgetExceeded, positive cancellation queries cancelled, and failed
checked raster reads sampleFailure. The adapter uses invalidParameter for an
invalid/already simplified set, invalid tolerance or disabled configuration;
provider rejection uses invalidSample. No simultaneous-error priority is promised.
Allocation/query exceptions are separate from these Result errors; no partial
set or owner is published on failure.
