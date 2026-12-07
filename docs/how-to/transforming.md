# Orient, deskew and warp an image

This develop addition after v0.5.0 accepts supplied u8/u16/f32/f64 raster views.
Import `imagery.transform` directly. Exact orientation preserves every plane,
including floating NaN payloads, signed zero and infinity. General interpolation
requires finite numeric samples or a declared normalized RGB/alpha model.

| Task | Entry point |
| --- | --- |
| Flip, transpose, turn by an exact quarter/half turn | `source.tryOrientOwned(...)` |
| Carry exact orientation into external grid metadata | `roi.tryOrientationGeometry(...)` |
| Construct a rotation around a declared center | `tryRotationHomography(...)` |
| Prepare affine/projective forward and backward geometry | `request.tryPrepareWarp(plan)` |
| Render a full target canvas or target ROI | `source.tryWarpOwned(...)` |

Matrices are row-major and map **full-source integer pixel centers forward**:
`(u,v) = ((m00*x+m01*y+m02)/w, (m10*x+m11*y+m12)/w)`, where
`w=m20*x+m21*y+m22`. An affine matrix ends with `[0,0,1]`; projective matrices
have a varying denominator. Rendering evaluates the inverse at each target
center. Positive rotation angles turn clockwise in a downward-y image grid.

A fixed `WarpGrid` declares dimensions and the first center's coordinates.
With `expand=true`, preparation transforms the source **cell corners**, from
`origin-.5` to `origin+size-.5`, and rounds outwards onto an integer-center grid.
A projective horizon through the closed extent makes expansion invalid.
Floating corner rounding may add an edge pixel near exact integer bounds;
use lossless orientation for exact quarter turns.

The returned raster starts at zero. Retain `plan.grid` externally: output pixel
`(x,y)` represents `(grid.originX+window.x+x, grid.originY+window.y+y)`.
`tryOrientationGeometry` gives the equivalent forward matrix and zero-origin
grid for exact copies. Apply this pixel-grid change to your own metadata;
imagery-d neither changes a CRS nor estimates alignment.

## Deskew with a bounded target window

This complete example creates a small grayscale fixture, performs an exact
quarter turn and samples a rotated canvas. Replace fixture creation with your
decoder's raster-d owner in an application.

```d
import imagery.transform;
import imagery.raster_ops : ImageOperationLimits;
import imagery.resize : ResizeFilter, ResizePixels, ResizeValidity;
import imagery.convolution : FilterBorder;
import raster : RasterLease, OwnedByteResource, PlaneByteLayout, Region2D,
    tryAdoptMallocResource, tryImportOwnedRaster;
import core.stdc.stdlib : malloc, free;
import std.exception : enforce;
import std.math : PI;

RasterLease!ubyte fixture() @trusted
{
    // Test/example setup only: the validated owner takes the entire allocation.
    auto memory=cast(ubyte*)malloc(12);
    enforce(memory !is null);
    memory[0..12]=[ubyte(0),16,32,48,64,80,96,112,128,144,160,176];
    OwnedByteResource resource;
    if(!tryAdoptMallocResource(memory,12,resource)){free(memory);enforce(false);}
    RasterLease!ubyte owner;
    enforce(tryImportOwnedRaster!ubyte(resource,[PlaneByteLayout(0,4,1)],
        Region2D(0,0,4,3),owner).ok);
    return owner;
}

void main() @safe
{
    auto source=fixture();
    const roi=Region2D(0,0,4,3);
    auto limits=ImageOperationLimits(1_000_000,1_000_000);
    auto orientedStatus=source.view.tryOrientOwned(roi,
        ImageOrientation.clockwise90,limits);
    enforce(orientedStatus.hasValue);
    auto oriented=orientedStatus.value();
    enforce(oriented.view.width==3&&oriented.view.height==4);

    WarpRequest request;
    request.source=roi;
    request.expand=true;
    enforce(tryRotationHomography(15*cast(double)PI/180,1.5,1,
        request.forward).hasValue);
    WarpPlan plan;
    enforce(request.tryPrepareWarp(plan).hasValue);
    WarpWorkspace workspace;
    const window=Region2D(0,0,2,2);
    auto status=source.view.tryWarpOwned(plan,WarpOptions.init,limits,
        workspace,window);
    enforce(status.hasValue);
    auto result=status.value();
    enforce(result.view.width==2&&result.view.height==2);
    // Keep plan.grid.originX/Y plus window.x/y with this result's metadata.
}
```

## Sampling, availability and cost

Warp reuses resize's explicit `ResizeOptions`: independent raw numeric planes,
straight encoded sRGB RGB/RGBA, straight linear RGB/RGBA, or linear-premultiplied
RGBA. Unsigned color scales by its storage maximum; floating color must be in
[0,1]. Weighted color reconstruction occurs in linear-premultiplied light.
Numeric output preserves finite floating overshoot or uses explicit clipping;
unsigned output saturates and rounds half up.

Choose nearest, bilinear, Catmull–Rom bicubic or Lanczos3. Pixel-cell area
integration remains available through resize and is rejected as a warp filter.
Nearest ties go to the higher source index. Bicubic/Lanczos have signed weights
and require strict validity; bilinear may renormalize available observations.
Nonfinite observations are errors, independently of availability policy.

`footprintX/Y` declare source-space reconstruction widening in [1,32]. Use them
to filter a known minification; they are not automatic projective Jacobian/EWA
antialiasing. A footprint of one is the default and is required for nearest.
General perspective minification may need a selected source overview and/or
caller-chosen footprints before rendering.

The filter, color and availability policy types `ResizeFilter`, `ResizePixels`
and `ResizeValidity` come from `imagery.resize`; `FilterBorder` comes from
`imagery.convolution`. Import them as shown in the complete example.

Border extension applies to the prepared source region: replicate, two
reflection conventions, wrap, or constant. Constant fill is supplied in storage
units, with one value per plane or implicit zeros. It is an available sample,
independent of input NoData. In a fixed canvas, an undefined inverse location
uses constant fill; other borders fail. Empty available support fails.

An optional availability view is one byte plane covering the full source.
Nonzero means available, independently of zero-valued pixels or alpha. Both
pixel and mask backing, and supplied fill arrays, must remain stable throughout
the call. Sampling full canvas and target partitions uses the same coordinates
and arithmetic; no fixed source halo substitutes for inverse source access.

Matrix/grid preparation uses fixed scalar stack storage. Rendering retains only
per-channel working arrays, not a full-frame intermediate. Result limits count
the new pixel owner. Work limits count retained arrays plus conservative old/new
growth overlap; neither limit is an RSS/allocator/native-process bound.
Cancellation is cooperative per output row and kernel row, and before returning
the owner. Failed calls publish no partial owner and never modify the source;
working storage can change. Allocation and query exceptions propagate.

Geometry extents are at most 2^30. Grid origins and inverse support indices are
bounded by 2^50 after constant/replicate border shortcuts. Finite matrix,
inversion and coordinate intermediate arithmetic must fit binary64; no hidden
singularity epsilon or arbitrary-precision inversion is promised.

Exact orientation is linear in copied samples. General interpolation costs
output pixels times the widened Cartesian support and channel count; no general
60-fps claim applies. Reuse avoids repeated working allocation, not allocation
of the independent result. Normal-release measurements and independent numeric
qualification accompany integration.

See the [numerical and runtime qualification](https://github.com/alex-1974/imagery-d/blob/develop/docs/qualification/transform-2026-12-07.md)
for the measured domain, compiler matrix and remaining cost boundaries.
