# ADR 0036 — Binary mask topology on an explicit whole domain

Accepted for #243, 2026-12-07. Extends ADRs 0030 and 0034.

Admit opt-in imagery.mask_topology for an explicitly selected byte mask plane.
Zero is background, nonzero is foreground, independently of opacity. An optional
declared validity plane and separate full-source availability mask exclude
unavailable samples, allowing threshold owners to compose without copying. An explicit source
ROI is the complete analysis domain; global topology/distance must not claim
that fixed-halo tiling is equivalent. Crop completed results for viewports.

Binary results own value/validity planes (0/255); unavailable centers are 0/0.
Reconstruction treats unavailable cells as closed barriers. Complementary
connectivity is explicit for object and hole cleanup. Guo–Hall thinning uses
8-connected foreground/4-connected background, simultaneous subiterations and
false outside support. It is a topological skeleton, not a Euclidean medial axis.
The two-subiteration Guo–Hall rule preserves a foreground representative of a
2×2 block; an unrestricted simultaneous Zhang–Suen deletion was rejected after
checking that minimal component. External controls use scikit-image `thin`.

Euclidean distance accepts finite positive pixel spacing and returns distance,
nearest-background full-source x/y and validity as four double planes. Ties use
lowest row-major background coordinate. Background has distance zero and points
to itself. Unavailable cells are not seeds; they have invalid output. Straight
Euclidean distance is not a geodesic path around NoData. Empty seed sets produce
invalid foreground results, not a false zero distance. The default domain border
is not an extra background seed. Optional outside background is represented by
the immediate one-cell exterior shell, with signed full-source seed coordinates.

Ordinary distance uses horizontal nearest-seed sweeps and a separable lower
envelope of parabolas. Spacings are normalized by their maximum before squaring;
extreme spacing ratios use a complete scaled scalar seed comparison when a
squared ratio is not representable. This fallback preserves the admitted domain
at a documented higher cost. Result overflow fails rather than becoming zero.

Hole/component cleanup reuses canonical connected-component labeling where its
callback/storage contract is applicable. Queue flood is shared by reconstruction
and bounded component collection, not a new general graph engine. Footprints
declare integer offsets and operation/reflection conventions. Outside values,
NoData barriers, connectivity, canonical empty/full behavior and cancellation
must be documented per operation; no alpha interpretation is inferred.

All outputs reuse raster-d ownership and ImageOperationLimits/ RasterImageError.
Work budgets include every explicit live scratch array; result budgets count
owned pixels, not metadata/stack/allocator/RSS. Returned failures publish no
partial owner; input remains stable and unchanged. Allocation and cancellation
callback exceptions propagate. Independent geometric/reference cases, topology
laws, external consumers, DMD/LDC, archives and normal-release costs are required.
