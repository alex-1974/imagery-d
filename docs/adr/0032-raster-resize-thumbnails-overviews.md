# Raster resize, thumbnails and overview delivery

Status: accepted for #239, 2026-12-05; builds on ADR 0030.

Use direct typed RasterViews, existing raster-d owners, RasterImageError and
ImageOperationLimits. No registered mosaic provider, codec, CRS or scheduler
is needed. Reuse the qualified integer nearest/bilinear/area coordinate math
through an internal sampling module. Existing mosaic behavior is unchanged.
Catmull–Rom cubic (a=-.5) and three-lobe Lanczos are small image-domain kernels;
they do not justify another mandatory native runtime. Independent mathematical
and Pillow controls qualify the adaptation.

## Geometry and plans

A source ROI maps its complete pixel-cell extent to a target grid. Centers are
integer coordinates; target center j maps to (j+.5)*source/target-.5. Each axis
is bounded to 2^30. Nearest ties select the higher index with integer arithmetic.
Area integrates exact integer pixel-cell overlaps, for reduction or enlargement.
Bilinear without reduction antialiasing uses the existing rational center math.
For reduction with antialiasing, triangle/cubic/Lanczos support widens by
max(1,source/target) independently per axis. Cubic support is two, Lanczos three.
Outside-ROI kernel support is discarded and remaining weights normalized;
this matches Pillow's support truncation, rather than inventing outside pixels.
Unwidened bilinear retains the qualified clamped-center edge behavior.

An immutable ResizePlan owns separable axis coefficients. Its source dimensions,
target dimensions, filter and antialiasing are explicit; .init is invalid.
Checked construction blocks public memberwise injection. Plan preparation has
separate retained-plan and transient-work limits and cancellation. Copies share
immutable GC payload; no source pixels are retained.

An optional target rectangle is a partition of the SAME full target grid.
The source ROI and prepared plan stay fixed. Its samples must equal the same
rectangle of a full resize, including source edges, odd sizes and color. The
returned owner has local origin zero; caller-supplied target coordinates are
the grid metadata. Independent source crops/plans are not partition invariant.

ResizeWorkspace is mutable, noncopyable scratch with no source/cache identity.
It reuses a gathered source-row span and a ring of horizontally filtered rows,
not a full-frame intermediate. Row IDs reset per operation. Complete retained
capacity must fit the explicit work budget. No warm-allocation-free promise:
owners, plan construction and raster metadata can still allocate.

## Samples and validity

Numeric mode treats all planes independently in raw sample units. u8/u16/f32/f64
are supported and retain their output type. Nearest/automatic numeric mode is
an exact sample copy, including floating NaN payloads and signed zero. Weighted
kernels require finite participating samples and use double accumulators;
nonrepresentable computations return invalidSample. Unsigned output saturates
and rounds half-up; floating output preserves signed-kernel overshoot by default.
An explicit finite output range can clip numeric results in their declared units.

Declared color modes are encoded sRGB RGB/straight RGBA, linear RGB/straight
RGBA, and linear-premultiplied RGBA. No roles are inferred from channel count.
Unsigned color samples normalize by their maximum; float color is finite [0,1].
color-d supplies transfer/association mathematics. Filtering happens in linear
premultiplied RGBA; RGB supplies opaque alpha. On output, signed-kernel overshoot
is clipped to the valid premultiplied cone before unassociation/encoding.
Zero output alpha canonicalizes RGB to zero. Encoded-premultiplied input and
unlabeled extra color planes are outside this first contract.

Validity is absent or full-source u8, separate from alpha and NoData. Strict
mode rejects any unavailable nonzero-weight tap. Explicit exclusion renormalizes
available contributions for nearest/triangle/area only; no available support is
an error. Signed kernels reject exclusion because near-zero signed support would
require a separately qualified policy. An invalid-but-available numeric/color
sample is an error, never automatically classified as missing. Validity outside
the actual footprint does not affect a pixel. No numeric NoData fill is invented.

## Thumbnails and overviews

Thumbnail modes: fit stretches to the box; contain preserves aspect inside it;
cover scales to cover then crops a target-grid window; pad contains then fills
the remaining canvas with explicitly supplied output-representation samples
(default zero). Contain uses nearest integer aspect rounding (half up), cover
uses ceiling so the canvas is covered. Start/center/end anchors are per-axis;
center uses floor for the leading offset, leaving the extra cell trailing.
Upscaling is explicit. Geometry records the source ROI, resized grid, target
window and destination content rectangle. Padding is not invalid/NoData.
Rendering directly into the final canvas avoids an intermediate raster owner.

Overview generation accepts explicit per-level dimensions, including odd grids.
Every level resamples the original ROI, not the previously quantized level.
A synchronous sink receives a normal independently retainable RasterLease per
level. Aggregate pixel payload is admitted before delivery, workspace is reused,
and the library retains no delivered level. Failure/cancellation can leave an
already delivered prefix; an out count reports it and starts at zero on entry.
The sink may retain/copy levels under raster-d's non-atomic lease contract.
This is not last-release accounting (#74); subscriber aliasing is caller policy.

## Failure, ownership and qualification

Single owned resize/thumbnail calls publish only complete independent owners;
thumbnail geometry changes only on success. Exceptions/Errors from allocation
or cancellation callbacks can propagate. Result conventions reuse the existing
typed rasterSuccess path; no composite owning Result or new generic trust.
Payload limits exclude inputs, metadata, allocator/GC overhead, unreclaimed GC
blocks and other independently live results; they are not hard process RSS caps.

Independent rational/color tests include the three-to-two boundary-sharing case,
opacity 255/128 and transparent hidden RGB. Direct 2D controls, Pillow float
comparisons, impulses/checkerboards, partition/layout invariance and failure/lifetime
tests cover the filters and geometry. Six compilers, strict API probes, actual
archive consumers, executable UFCS guides, rendered Ddoc and representative
preparation/warm/one-shot payload/time receipts gate integration. No broader
60-fps, semantic image or CRS-transformation guarantee is added.

References: [Pillow resampling source](https://github.com/python-pillow/Pillow/blob/12.3.0/src/libImaging/Resample.c),
[libvips resampling layers](https://www.libvips.org/API/current/libvips-resample.html),
ADRs 0017 and 0030, #144, #148, #238, #239.

## Internal throughput refinement (#264, 2026-12-06)

Keep the same public contracts and double arithmetic. Process vertical taps
outside the pixel loop so ring slots are resolved once per tap/target row.
Strict horizontal success explicitly establishes positive full support; the
vertical strict path can reuse one support sum for the row. Exclusion keeps
per-pixel support/availability checks. Raw numeric double retains the scaled,
constant-preserving accumulator and complete path for extreme values.

For bounded unsigned/float32/color data, use consecutive-tap slices and small
independent lane accumulators for one/three/four channels, with a generic path
for other numeric plane counts. Each component keeps its original tap order.
These are ordinary portable D loops, without fast-math, unchecked pointer
borrows or ISA requirements.

After all contributing horizontal rows have been gathered, reuse gathered-row
storage for one vertical output row and support. This can grow that buffer to
max(source-span * channels, target-width * (channels+1)) doubles. The factory
and prepared overload admit that exact retained/growth payload through the
existing reserve path; it is not an unbudgeted/full-frame intermediate. Cache
rows and source gathering never use this buffer concurrently.

An opt-in `ImageryResizeProfile` diagnostic adds per-phase clocks and records;
ordinary builds exclude it entirely. Instrumented timings explain work but do
not decide speed. Paired ordinary-release baseline/candidate measurements,
independent references and exact partition/layout checks qualify promotion.

For declared sRGB8 input, index color-d's decoder directly with the source byte
instead of normalizing a byte and rounding it back to the same LUT index.
Premultiplication still uses color-d. Domain checks that are tautological for
ubyte sRGB/alpha and finite raw unsigned types are removed only in those typed
paths. Floating/color-range and premultiplied-cone validation remain complete;
pad values keep the general conversion/validation path.
