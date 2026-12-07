# ADR 0035 — Explicit image grids and backward sampling

Accepted for #240, 2026-12-07, extending ADRs 0030 and 0032.

Lossless orientation copies integer samples directly from raster-d views into
independent raster-d owners. It preserves all planes and floating bit patterns;
no interpolation, color conversion, alpha or validity inference is involved.
No second raster owner or borrowed-view lifetime wrapper is introduced.

General transforms declare a forward row-major homogeneous 3×3 matrix on
full-source integer pixel-center coordinates. Matrix composition applies the
right operand first. Preparation inverts the finite nonsingular matrix and
stores immutable geometry. Rendering maps target centers backward, using a
declared output-grid origin and an optional target-grid ROI. Owners start at
zero; callers carry origin/grid metadata separately. CRS conversion and matrix
estimation remain outside imagery-d.

An expanded canvas transforms source pixel-cell corners, rejects a projective
horizon through the closed extent, and rounds outwards onto the integer-center
grid. Fixed canvases are caller-declared and may contain a projective horizon;
an undefined inverse location receives the declared constant outside fill, or
fails for nonconstant borders. No unbounded target allocation is inferred.

Nearest, bilinear, Catmull–Rom and Lanczos3 reuse resize kernels and explicit
numeric/color/alpha/clipping policies. Pixel-cell area integration remains a
resize-only operation, not a misleading arbitrary-warp option. Antialiasing uses
a caller-declared finite source-space footprint per axis, widening positive or
signed separable kernels; this is a reconstruction footprint, not an automatic
Jacobian/EWA guarantee for a projective minification. Nearest has unit footprint.
Source support uses explicit replicate, reflect, mirror, wrap or constant border.
Outside fill is finite in output sample units and is available by definition;
it is independent of the full-source validity mask. Missing support either
rejects or renormalizes positive filters, following the resize contract.

Work/result payload and cooperative cancellation use ImageOperationLimits.
Allocation and callback exceptions propagate. A returned failure publishes no
partial owner; scratch may change, and source backing remains unchanged. Shared
resize decode/store/kernel helpers gain package visibility without math changes.

Qualification must include exact orientation composition/layout/bit-pattern
laws, independent projective coordinate and interpolation references, fractional
translation, expansion/horizon/singularity cases, explicit colors/alpha/masks,
ROI partition equivalence, budgets/cancellation, DMD/LDC, real archives, rendered
UFCS documentation and representative normal-release costs.
