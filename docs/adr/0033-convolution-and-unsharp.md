# Convolution and unsharp masking

Status: accepted for #241, 2026-12-06. Extends ADRs 0030/0032.

Use opt-in `imagery.convolution`, checked raster-d views/owners, the existing
RasterImageError/Result and ImageOperationLimits. Input/output retains u8/u16/
f32/f64. Numeric kernels do not infer color/alpha from plane count. Callers use
floating rasters for signed scientific output; unsigned output saturates and
rounds half up. Weighted participating values and computations must be finite;
nonrepresentable double intermediates or output casts return invalidSample.
No new trusted transition, owner, scheduler or generic operator registry.

Immutable ConvolutionPlan snapshots a direct row-major or explicit separable
kernel before any user callback. Preparation is a void Result + ref plan;
.init is invalid and private construction prevents injected storage. Coefficients
are finite; normalization is none, algebraic sum, or finite nonzero divisor.
Sum normalization rejects zero/nonfinite axis sums, normalizes each separable
axis independently and preserves constant support exactly. None/divisor kernels
retain ordinary ordered double dot products; direct/separable evaluation can
have different rounding/intermediate overflow. Failure preserves the plan.
Preparation admits at most twice retained coefficient payload. Unsharp Gaussian
preparation additionally admits its temporary coefficient array.

Correlation samples (x+kx-anchorX,y+ky-anchorY); convolution samples
(x+anchorX-kx,y+anchorY-ky). Default anchor is floor(extent/2), including even
kernels. User anchors may name any kernel cell. Positive image/kernel axes are
bounded to 2^30 for checked signed coordinate arithmetic. Source-view-relative
ROIs name output pixels; full-source halos and borders apply at view boundaries,
not ROI boundaries. Outputs have local origin zero. Replicate, half-symmetric
reflect, whole-symmetric mirror, wrap and constant borders are explicit. Constant
values are raw working units, default zero, not missing data.

Selected numeric planes are explicit flags. A byte selection is output editing
coverage, independent of byte availability and extra opacity/auxiliary planes.
Zero coverage and unselected planes copy original bits, bypassing clipping and
numeric/availability requirements. Positive coverage requires every nonzero
kernel dependency to be available/finite; fractional coverage additionally needs
the original pixel. Strict availability only: arbitrary signed kernels do not
implicitly renormalize missing data. Bias follows filtering; coverage blends
unclipped values; numeric clipping/storage conversion occurs once at the end.

Direct filtering gathers a virtual source row plus an output row. Separable
filtering caches horizontally filtered rows in a bounded ring, never a full
frame. Cache validity is independent of output selection: invalid horizontal
cells are rejected only when a positive-coverage output actually needs them.
This prevents sparse/changing selections and zero coefficients from creating
false dependencies. Reusable noncopyable scratch resets row identity per call;
retained capacity and replacement overlap are admitted through explicit caps.
Owned calls publish no partial raster on failure. Allocation Errors and callback
exceptions propagate; callbacks must leave borrowed backing stable. Cancellation
is checked during preparation, per output/gather row and before publication.
Payload caps exclude inputs, scalar metadata, allocator overhead and unreachable
GC storage; they are not RSS limits.

Unsharp uses an immutable Gaussian plan, explicit sigma in (0,32], radius
(default ceil(3*sigma), explicit 0..128), nonnegative amount and threshold.
Extract the already qualified double Gaussian coefficient construction from
structure_tensor into an internal helper, retaining its original arithmetic.
Channels mode computes original + amount*(original-blur) in sample units.
Normalized thresholds multiply unsigned maxima and require floating halo values
in [0,1]. Luminance mode requires normalized thresholds and three explicit RGB
indices, declared linear/straight-sRGB transfer, and exactly those affected flags.
Use color-d transfer and XYZ-D65 Y, sharpen Y and rescale linear RGB by Y'/Y;
clip final RGB to [0,1] before re-encoding. Chromaticity is preserved until gamut
clipping. Additional planes, including alpha, are copied and do not weight the
blur: this is explicitly opacity-independent straight-RGB processing, not a
transparency-aware color blur. Premultiplied/encoded-premultiplied input is not
admitted in luminance mode. Numeric channels can explicitly select alpha/auxiliary.

Amount zero and threshold-suppressed edits are exact identity (valid requests
still required); clipping is bypassed for these no-edit pixels. Constants remain
constant with sum-normalized smoothing and applicable borders. Unsharp itself
uses no convolution bias. Gaussian plan creation and filtering account for their
live coefficients and scratch separately. No owning composite Result is added.

Qualify independent direct math and SciPy float64 controls for asymmetric/even/
odd kernels, anchors, all borders, impulses, constants, signed values, masks,
layouts/ROI partitions, Gaussian thresholds/roles, identities and failure states.
Include executable UFCS examples, archive consumers, strict six-compiler API
probes, rendered Ddoc and paired direct/separable cost/payload measurements.
No new 60-fps, clipping-free HDR color, alpha-aware luma or release claim.

References: [SciPy convolution](https://docs.scipy.org/doc/scipy/reference/generated/scipy.ndimage.convolve.html),
[Pillow unsharp API](https://pillow.readthedocs.io/en/stable/reference/ImageFilter.html),
existing structure-tensor Gaussian reference and color-d XYZ-D65 contracts.
