# Apply custom kernels and sharpen images

These are develop additions after v0.5.0. Import `imagery.convolution` directly
and `ImageOperationLimits` from `imagery.raster_ops`. The APIs accept ordinary
raster-d views of u8/u16/f32/f64, preserve the sample type and return independent
owners. For signed scientific results from unsigned imagery, convert to a
floating raster first. No CRS, codec, Engine, implicit alpha or color inference
is required.

| Task | Entry point |
| --- | --- |
| Direct supplied kernel | `ConvolutionKernel`, `source.tryConvolveOwned(...)` |
| Explicit separable kernel | `SeparableKernel`, same operation |
| Reuse coefficients/scratch | `kernel.tryPrepareConvolution(limits, plan)`, prepared overload with `ConvolutionWorkspace` |
| Gaussian unsharp | `UnsharpKernel`, `source.tryUnsharpMaskOwned(...)` |
| Repeated Gaussian settings | `kernel.tryPrepareUnsharp(limits, plan)`, prepared unsharp overload |

## Kernel geometry and numbers

`KernelOperation.correlation` samples `(x+kx-anchorX,y+ky-anchorY)`;
`convolution` samples `(x+anchorX-kx,y+anchorY-ky)`. The default anchor is
`floor(extent/2)`, including even extents. Explicit anchors may name any cell.
Kernel weights are finite row-major doubles. Normalization is none, division
by a finite nonzero divisor, or division by a nonzero finite algebraic sum.
Separable sum normalization treats each axis independently; divisor affects
only the horizontal axis. A zero-sum derivative kernel normally uses none.
An all-zero unnormalized kernel is valid and needs no source taps.

The ordered arithmetic and intermediate storage are double. Sum-normalized
constant support returns that constant exactly (before bias/clipping). Outside
this identity shortcut, nonrepresentable intermediate products/sums or final
floating casts fail with `invalidSample`, even if another evaluation order
might avoid overflow. Direct and separable evaluation can differ by rounding
or intermediate overflow. No quantization/clipping occurs between passes.
Unsigned output saturates and rounds half up; finite floating overshoot is
preserved unless `FilterClip.explicitRange` supplies finite raw-unit bounds.
Convolution bias is added after filtering. Clipping/storage conversion happens
once after editing coverage. Half-boundary integer results may differ by one
quantum across independent floating evaluation orders.

ROIs name output pixels in source-view coordinates. Halos read the complete
view; a separately rendered ROI reproduces the corresponding whole-view crop
under the same arithmetic/policy. The returned raster starts at local origin
zero. Source-view and kernel axes are positive and at most 2^30. A previously
cropped RasterView is itself the complete source: borders apply at its edges.

## Borders, channels, selection and availability

| `FilterBorder` | Extension |
| --- | --- |
| `replicate` | Nearest source edge, default |
| `reflect` | Half-sample symmetry, repeated edge: `d c b a | a b c d | d c b a` |
| `mirror` | Whole-sample symmetry: `d c b | a b c d | c b a`; singleton axes repeat |
| `wrap` | Periodic source-view coordinates |
| `constant` | Per-plane raw working values outside the source, empty values mean zero |

Supply exactly one affected flag per source plane. Unselected planes, including
alpha/auxiliary values, are copied without conversion or finite/availability
checks. Selecting alpha explicitly in numeric mode filters it as a number.
Custom kernels do not transfer-decode RGB; choose its numeric representation
before filtering.

Selection is full-source byte **editing coverage**, not availability. Zero
preserves original bits and bypasses clipping/dependencies. For positive
coverage, every nonzero kernel dependency must be finite and available. Fractional
coverage additionally needs the finite/available original and blends it with the
unclipped filtered result by byte/255. A validity zero marks an unavailable
observation; it is independent of selection, opacity and stored NoData values.
No missing-data renormalization is inferred for arbitrary signed kernels.
Constant-border samples are defined available values, in raw input units.
Only constants actually used by selected support need a valid numeric domain;
the optional constant array must be empty or have one entry per source plane.

## Sharpen channels or declared luminance

Unsharp uses `original + amount*(original - GaussianBlur(original))` when
`abs(detail) > threshold`. Amount/threshold are finite and nonnegative. Sigma
is in (0,32] source pixels. The explicit radius is 0..128; the default is
`ceil(3*sigma)`. Radius zero or tiny-sigma weights form a discrete impulse.
The double sampled Gaussian reuses the qualified structure-tensor coefficient
construction; this is not Pillow's extended-box approximation.

Channels mode uses raw sample units by default. Normalized threshold units
multiply the unsigned maximum; floating source/constant halo samples must then
be in [0,1]. Amount zero is exact identity for valid requests, even for NaNs and
signed zero, and one-shot calls need no working allocation. Threshold-suppressed
edits also preserve original bits and bypass clipping, after their active
original/Gaussian dependencies have been validated.

For luminance, set `mode=luminance`, `units=normalized`, `transfer=srgb` for
encoded straight sRGB or `linear` for linear straight RGB, and declare the
three distinct red/green/blue indices. Exactly those affected flags must be true.
Unsigned RGB normalizes by its maximum; float RGB must be finite [0,1]. color-d
supplies transfer conversion and XYZ-D65 Y. Sharpen normalized Y, clamp desired Y
to [0,1], rescale linear RGB by Y'/Y (black stays black), blend coverage in linear
RGB, clip gamut and re-encode. Chromaticity is preserved until gamut clipping.
Bias and explicit numeric clipping are unsupported in luminance mode.

Additional planes are copied and do not weight the luminance blur, including
any stored alpha. This is explicitly opacity-independent straight-RGB processing;
convert premultiplied input first. Hidden RGB can influence neighboring RGB.
A transparency-aware luma filter is not claimed. Neither type nor plane count
guesses association, spectral meaning, NoData or color transfer.

## Compose with UFCS

This standalone example creates supplied scalar pixels; consumers can use their
own retained source or an imageio-d decoded image. Check Results before extracting
owners for the next operation.

```d
import imagery.convolution;
import imagery.raster_ops : ImageOperationLimits;
import raster : RasterLease,Region2D;
void main()
{
    import core.stdc.stdlib : malloc;
    import std.exception : enforce;
    import raster : OwnedByteResource,PlaneByteLayout,tryAdoptMallocResource,tryImportOwnedRaster;
    auto memory=cast(ubyte*)malloc(3);enforce(memory !is null);memory[0..3]=[cast(ubyte)0,255,0];
    OwnedByteResource backing;enforce(tryAdoptMallocResource(memory,3,backing));
    PlaneByteLayout[1] layout=[PlaneByteLayout(0,3,1)];RasterLease!ubyte input;
    const roi=Region2D(0,0,3,1);enforce(tryImportOwnedRaster!ubyte(backing,layout[],roi,input).ok);
    bool[1] affected=[true];double[3] weights=[1,1,1];auto kernel=ConvolutionKernel(3,1,weights[]);kernel.normalization=KernelNormalization.sum;
    auto limits=ImageOperationLimits(4096,65536);
    auto smoothed=input.view.tryConvolveOwned(roi,affected[],kernel,SpatialFilterOptions.init,limits);
    enforce(smoothed.hasValue);auto output=smoothed.value();ubyte v;enforce(output.view.trySample(0,1,0,v)&&v==85);
    UnsharpOptions sharp;sharp.amount=1;
    auto sharpened=output.view.tryUnsharpMaskOwned(roi,affected[],UnsharpKernel(1,2),sharp,SpatialFilterOptions.init,limits);
    enforce(sharpened.hasValue);
}
```

## Ownership, budgets and preparation

`ConvolutionPlan` and `UnsharpPlan` are immutable GC-backed coefficient snapshots.
Copies share read-only storage; `.init` is invalid. No borrowed source, caller
weight array or cancellation callback is retained. Kernel arrays are copied
before cancellation queries, so callback mutation cannot change admission or
prepared coefficients. Preparation returns void Result and replaces the ref
plan only after success. Ordinary kernels require up to twice retained weights
during freezing. Gaussian construction additionally uses one temporary axis;
its peak is 2.5 times retained Gaussian coefficient payload.

`ConvolutionWorkspace` is noncopyable, mutable and single-active-call. Direct
filtering gathers a virtual source row plus output sums/constant tracking.
Separable filtering adds a bounded horizontal-row ring. Invalid horizontal cells
are cached as unavailable and rejected only if an active output needs them;
selection on another output row cannot poison or leave a stale cache cell.
Rows and cache identity reset between planes and calls. No full-frame intermediate
is allocated. All retained capacity counts, including old buffers after a smaller
call; growth admission includes reachable old/new replacement overlap.

`maxResultBytes` admits the complete new pixel payload, `maxWorkBytes` algorithm
scratch. Prepared calls treat their plan as existing input. One-shot calls admit
preparation and live plan plus scratch. Zero is a real zero-byte limit. Scratch
is admitted for active plane/plan geometry even if a selection later disables
all edits; no minimal-allocation promise is made. Metadata, GC/allocator overhead,
unreachable storage awaiting collection, inputs and unrelated owners are excluded.
These are logical-payload caps, not process RSS caps.

Owned calls publish no partial raster on returned failure; source stays unchanged.
Workspace capacity and partially computed scratch may change on failure.
Allocation Errors and cancellation-query exceptions propagate. Queries occur during
preparation, per gather/output row and before publication; one long row/tap loop
has no real-time cancellation bound. Keep all borrowed inputs/masks/options backing
stable and do not reenter active scratch. Existing views and owner-copy lifetime
rules are raster-d's; no second owner or universal rollback convention is added.

See [ADR 0033](../adr/0033-convolution-and-unsharp.md) and
[qualification](https://github.com/alex-1974/imagery-d/blob/develop/docs/qualification/convolution-2026-12-06.md)
for independent controls, accuracy and direct/separable cost/payload evidence.
The prior Gaussian adapter keeps its original float arithmetic and replicate
border; existing feature APIs and frame-rate claims are unchanged.
