# ADR 0034 — Scalar thresholds, independent estimation and classification

Accepted for #242, 2026-12-06. Extends ADRs 0030 and 0033.

Admit opt-in `imagery.threshold`, using raster-d views/owners, RasterImageError,
ImageOperationLimits and the existing narrow Result owner constructor. Input
is u8/u16/f32/f64. A declared plane is raw or explicitly normalized; alternatively
three declared straight linear/sRGB channels produce color-d XYZ-D65 Y. There is
no alpha weighting, spectral interpretation, codec or new scheduler.

Fixed predicates specify >, >=, <, <= or inside/outside a finite interval with
independent inclusive endpoints. Produce a two-plane byte raster: plane zero is
binary 0/255; plane one is classification validity 0/255. Missing/nonfinite/domain-
invalid observations are excluded by default or rejected explicitly. Application
masks are binary 0/255, never fractional editing coverage: excluded applications
produce 0/0; valid background is 0/255. Inversion never turns missing data into
foreground. Output local coordinates start at zero and correspond to the ROI.

Otsu uses unweighted observation counts and an independent nonzero-membership
estimation mask. Uniform bins use explicit finite limits or observed extrema;
finite outliers under explicit limits are rejected, excluded or clamped explicitly.
There are 2..65536 bins. Histogram bins are left-closed/right-open, with the upper
endpoint included in the last bin. Return the winning bin center (quantization is
visible), first/lowest split on equal mathematical between-class scores. Constant
observations return their original value; a single occupied nonconstant bin
returns its center as a degenerate estimate. Empty estimation fails. A separate
histogram overload supports exact supplied counts. Counts/weighted bin-index sums
and ambiguous score comparisons use bounded integer arithmetic, with a conservative
floating filter before exact cross-products. No arbitrary-precision allocation is
hidden in the budget. A supplied-count overflow is an invalid request.

Adaptive mean/Gaussian use T=mean-offset. Sauvola uses
T=mean*(1+k*(populationDeviation/R-1))-offset with explicit positive R in the
selected sample units and finite nonnegative k. Radius is 0..128; Gaussian sigma
is finite, positive and at most 32. Reuse shared Gaussian coefficients, full-view
border mapping and WindowMoments; do not build a second feature engine. Existing
feature numerical contracts remain unchanged.

Full-source halos use replicate, half-symmetric reflect, whole-symmetric mirror,
wrap or scalar constant borders from ADR 0033. Estimation masks omit observations
without changing their availability. Unavailable observations are either omitted
with explicit mass/count renormalization or rejected when selected outputs need
them. Gaussian zero weights create no dependencies. An empty local support is an
invalid output observation under exclusion; rejecting mode fails it. A binary
mask additionally needs a valid center. The optional double threshold-field API
publishes local T and a separate 0/1 validity plane without requiring the center
to be available; callers may inspect/reuse local estimates independently.

Use source-anchored 256x256 statistics tiles for dense eligible unit-domain
mean/Sauvola requests, reusing evaluateWindows rather than duplicating its
running-statistics/rebase algorithm. Tile origin/extent depends on the complete
source view, never on requested ROI. Admitting a full tile even for a small ROI
trades bounded scratch for rolling O(1)-per-pixel work on well-conditioned
support, with scalar rebasing when cancellation makes the carrier uncertain. Eligibility checks
all expanded tile observations; unavailable/nonunit/underflow-prone carriers take
the complete scaled per-output row/ring fallback, without rejecting their domain.
Fixed scalar representability guards select an optimization, not a value policy.
The variance guard includes the complete window population divisor: normal
individual squared differences alone do not ensure normal population variance.
Fallback reductions use shared WindowMoments on centered/scaled bounded carriers.
Gaussian admits simple double positive dot products only for certified dense
bounded supports, preserving exact constant certificates; wider/masked supports
retain scaled weighted means. These numerical choices are independent of ROI
origins and must retain exact whole/crop equivalence for one stable source/policy.
All intermediate/result overflows remain explicit invalidSample failures.

This refines the initial ring-only design: measured rolling-statistics reuse is
much faster for ordinary dense data, at higher bounded working payload. A tile
may cover an entire small source; there is no unbounded full-frame staging.

One noncopyable workspace retains counts, source rows, coefficients and moment
rows/tiles, never sources/callbacks or unbounded full-frame staging. Admit retained capacity
and conservative replacement overlap before growth. New owners cannot alias
input; returned failures publish no partial raster and leave source unchanged,
while scratch may change. Allocation Errors and cancellation-query exceptions
propagate. Query per scan/gather/output row and before publication; one long row
has no real-time interruption bound. Payload caps exclude scalar stack/metadata,
inputs, allocator/GC overhead and unreachable blocks, and are not RSS limits.

Qualify exact supplied histograms/ties, independent Decimal/binning and scalar
neighborhood controls, SciPy/scikit-image where semantics match, HDR/sparse masks,
constant/empty cases, ROI/layout invariants, no false foreground for missing data,
output lifetime, budgets/cancellation, six compilers, actual source archives,
rendered/executable UFCS examples and representative normal-release costs.
The guide must connect thresholding to existing connected-component labeling.
No release assignment, new frame-rate claim, lazy DAG or generic raster ownership.

References: [scikit-image threshold APIs](https://scikit-image.org/docs/stable/api/skimage.filters.html),
[Sauvola and Pietikainen](https://doi.org/10.1016/S0031-3203(99)00055-2).
