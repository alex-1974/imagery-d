# Resize images, make thumbnails and supply overview levels

These APIs are develop additions after v0.5.0. Import `imagery.resize` and
`ImageOperationLimits` from `imagery.raster_ops`. They accept checked raster-d
views of `ubyte`, `ushort`, `float` or `double`, retain the sample type and all
planes, and return independent raster-d owners. No codec or OpenCV is needed.

| Operation | Entry point |
| --- | --- |
| One resize | `source.tryResizeOwned(roi, width, height, filter, options, limits)` |
| Repeated grid or output partitions | `request.tryPrepareResize(plan)`, then `source.tryResizeOwned(roi, plan, options, limits, workspace, targetRegion)` |
| Aspect-preserving image or canvas | `source.tryThumbnailOwned(roi, request, options, limits, geometry)` |
| Explicit overview grids | `source.tryGenerateOverviews(roi, levels, filter, options, limits, sink, delivered)` |

## Choose sample meaning and a filter

`ResizeOptions.init` treats every plane as an independent number in raw units.
It does not infer RGB, alpha, NoData or normalization from plane count. Nearest
with automatic numeric clipping copies sample bits, including NaNs and signed
zero. Weighted numeric filters require finite participating samples. Floating
outputs preserve overshoot; unsigned outputs saturate and round half up. Use
`ResizeClip.explicitRange` and finite `minimum`/`maximum` for a numeric range.
Clipping happens once after filtering. Coefficients and accumulation use double;
half-boundary integer results may differ by one quantum from exact arithmetic.

For RGB/RGBA, set `pixels` to `srgbRgb`, `srgbRgba`, `linearRgb`, `linearRgba` or
`linearPremultipliedRgba`. Unsigned channels normalize by the type maximum;
floating color channels must be finite in [0,1]. Encoded sRGB with premultiplied
alpha is unsupported: convert it to straight sRGB or linear premultiplied first.
Color filters decode transfer, premultiply, filter, clip to `0 <= RGB <= alpha
<= 1`, then unassociate/encode where requested. Zero stored alpha gives zero RGB.
Alpha represents opacity, independently of the availability mask.

| Filter | Sampling and reduction behavior |
| --- | --- |
| `nearest` | Exact integer center mapping; halfway ties select the higher index |
| `bilinear` | Triangle kernel; reduction widens support when antialias is true |
| `area` | Exact integer pixel-cell overlap weights; supports reduction and enlargement |
| `bicubic` | Catmull–Rom cubic (a=-0.5), support two before reduction widening |
| `lanczos3` | Three-lobe windowed sinc; signed weights and possible numeric ringing |

Antialias defaults to true. For reconstruction filters, support expands separately
on each reduced axis. At a source-ROI boundary, outside taps are discarded and
retained weights normalized. Area always integrates cells. Bicubic/Lanczos color
overshoot clips to the premultiplied cone before transfer encoding. Numeric float
overshoot is intentional unless explicitly clipped.

An optional single-plane full-source byte mask declares availability. Strict mode
rejects missing support with nonzero weight. `ResizeValidity.exclude` renormalizes
available support for nearest, bilinear and area; empty support is an error.
Exclusion with signed kernels is rejected. Unavailable values are not interpreted
as color/numbers; an available nonfinite/out-of-domain participating value is an
error even with exclusion. Zero-weight taps do not create dependencies.

## Compose operations with UFCS

This standalone example creates a tiny raster; a decoder or consumer can instead
supply its own retained input. Check each Result before extracting its owner.

```d
import imagery.resize;
import imagery.raster_ops : ImageOperationLimits;
import raster : RasterLease,Region2D;
void main()
{
    import core.stdc.stdlib : malloc;
    import std.exception : enforce;
    import raster : OwnedByteResource,PlaneByteLayout,tryAdoptMallocResource,tryImportOwnedRaster;
    auto memory=cast(ubyte*)malloc(3);enforce(memory !is null);
    memory[0..3]=[cast(ubyte)0,255,0];
    OwnedByteResource bytes;enforce(tryAdoptMallocResource(memory,3,bytes));
    PlaneByteLayout[1] layout=[PlaneByteLayout(0,3,1)];RasterLease!ubyte input;
    const roi=Region2D(0,0,3,1);
    enforce(tryImportOwnedRaster!ubyte(bytes,layout[],roi,input).ok);
    const limits=ImageOperationLimits(4096,65536);
    auto resized=input.view.tryResizeOwned(roi,2,1,ResizeFilter.area,ResizeOptions.init,limits);
    enforce(resized.hasValue);auto output=resized.value();ubyte v;
    enforce(output.view.trySample(0,0,0,v)&&v==85);
    ThumbnailRequest request=ThumbnailRequest(2,2);request.fit=ThumbnailFit.pad;
    ThumbnailGeometry geometry;
    auto thumbnail=input.view.tryThumbnailOwned(roi,request,ResizeOptions.init,limits,geometry);
    enforce(thumbnail.hasValue&&geometry.width==2&&geometry.content.height==1);
    OverviewSize[2] grids=[OverviewSize(2,1),OverviewSize(1,1)];size_t delivered;
    RasterLease!ubyte retained;
    auto status=input.view.tryGenerateOverviews(roi,grids[],ResizeFilter.area,ResizeOptions.init,limits,
        (size_t index,RasterLease!ubyte level) @safe {retained=level;return true;},delivered);
    enforce(status.hasValue&&delivered==2&&retained.view.width==1);
}
```

## Thumbnail geometry

`contain` preserves aspect inside a box and returns only the image. `pad` uses
the same content size on the exact requested canvas. `cover` enlarges/reduces to
cover the box, then crops a window on that resized grid. `fit` explicitly stretches
to the box. Contain rounds the dependent dimension to nearest, half up (minimum
one); cover uses ceiling. Start/center/end anchors control placement or crop;
center uses floor for the leading offset and leaves an odd extra cell trailing.

Upscaling defaults to false. Contain/pad cap scale at one; fit/cover reject a box
that requires enlargement. `background` contains one value per plane in output
sample units, or is empty for zero. RGBA zero is transparent black; RGB zero is
opaque black. Padding is not source content. Background is used only when there
are padding pixels; it must obey the same numeric/color domain as image samples.

`ThumbnailGeometry` records the source ROI, complete resized grid, target crop
window and content rectangle on the returned canvas. For a content coordinate
`(x,y)`, source-center x is
`source.x + (targetWindow.x + x - content.x + .5) * source.width / resizedWidth - .5`;
y follows the same formula. No CRS is inferred. Metadata stays unchanged on any
rendering/geometry failure.

## Plans, output partitions and payload limits

Source and target extents are positive and at most 2^30. A `ResizePlan` is an
immutable, source-independent grid. Copies share coefficient storage and survive
releasing another copy. `.init` is invalid. The factory checks `maxPlanBytes`
and `maxWorkBytes`; preparation uses at most twice the final coefficient/offset
payload while freezing. Allocation Errors and cancellation-query exceptions
propagate. A failed preparation leaves the supplied plan unchanged.

A prepared resize accepts a target-grid rectangle. Every partition uses the same
ROI, complete plan and sample policies, so partitions reproduce full-grid samples
bit for bit. Returned owners have local origin zero. Independently resizing
separate source crops generally changes the grid/support and has no such promise.
Signed strides, plane padding and planar/interleaved layouts do not change samples.

A `ResizeWorkspace` is noncopyable mutable scratch, passed by ref for one active
call. It holds a gathered source-row span and a ring of horizontally filtered
rows. For bounded numeric/color filtering, gathering storage is reused for one
output row after all contributing cache rows are ready; it must fit the larger
of the source span and the target row including support weights. There is no full-frame intermediate. `payloadBytes` includes all retained
capacity, including capacity left after a smaller call. Budget admission for
growth covers reachable old/new replacement overlap. Reuse saves scratch and
plan allocations; owned result pixels are still newly allocated each time.

`ImageOperationLimits.maxResultBytes` bounds the complete new pixel payload.
`maxWorkBytes` bounds reachable scratch payload. The prepared overload treats the
caller's plan as existing input; the one-shot/thumbnail overloads include live
plan and scratch plus preparation. Plan and workspace metadata, GC/allocator
headers, allocation granularity and unreachable allocations awaiting collection
are excluded. These caps are not RSS limits. Zero is a real zero-byte budget.

Cancellation is queried during plan construction, per gathered/output row and
before owner publication. Failure returns an error with no partial raster owner;
source is unchanged. Caller backing must remain stable throughout the call.
Allocation Errors and callback exceptions propagate without translating them to
ordinary status values.

## Overview delivery

Specify every grid, including odd dimensions; each level samples the original
ROI directly, avoiding accumulated quantization. The generator copies the grid
list before calling the sink and admits the aggregate new pixel payload upfront.
It reuses scratch, prepares each grid and sends an ordinary retained raster-d
lease to a synchronous sink. The consumer may retain/copy that lease under
raster-d's same-thread, non-atomic ownership contract. This API adds no scheduler,
cache or exact last-external-release accounting.

`delivered` starts at zero and counts levels already handed to the sink,
including a call that returns false or throws. False returns cancellation after
that delivery. Later errors/cancellation leave the delivered prefix usable;
there is no rollback of consumer actions or retained owners. Keep source backing
stable through the sequence. Do not invalidate the source or reenter active
scratch from callbacks.

See [ADR 0032](../adr/0032-raster-resize-thumbnails-overviews.md), the
[qualification report](https://github.com/alex-1974/imagery-d/blob/develop/docs/qualification/raster-resize.md), and
`tools/verify-resize-reference.py` for numerical references and reproducible
checks. Throughput improvements and the remaining gap to Pillow are qualified in
[#264](https://github.com/alex-1974/imagery-d/issues/264) and its
[paired benchmark report](https://github.com/alex-1974/imagery-d/blob/develop/docs/qualification/resize-performance-2026-12-06.md).
The row-buffer requirements above are enforced by the work budget. There is no new
frame-rate guarantee. The older `imagery.raster_ops.tryResizeNearestOwned` remains the zero-
scratch raw-copy entry point without the general plan's extent limit.
