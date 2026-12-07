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

Distance uses horizontal nearest-seed sweeps and a lower envelope of vertical
parabolas. Each crossing is classified on integer output rows. An analytic
estimate is accepted only after exact comparison confirms both neighboring
integer decisions; otherwise binary search locates the first strictly winning
row. Ties keep the earlier row. Normal floating comparisons use a conservative
rounding filter; ambiguous and underflow-prone comparisons use fixed 4480-bit
dyadic sums. This preserves even tiny orthogonal contributions when rounded
hypot values agree. Ordinary verified crossings are constant work, with
O(pixels log height) worst-case work and linear dynamic storage. Returned physical
distances use scaled hypot; a nonrepresentable result fails.

The initial f72f43e carrier compared rounded hypot values for extreme spacing
ratios. An exact-Fraction oracle and a 5x3 two-seed regression show that this can
return the wrong background coordinates despite an unchanged rounded distance.
The corrected classifier and integer envelope are required before integration.
The fixed scalar arithmetic carriers use bounded stack storage, excluded from
dynamic payload admission (not an RSS promise).

Reference: [Felzenszwalb and Huttenlocher, Distance Transforms of Sampled Functions](https://cs.brown.edu/people/pfelzens/papers/dt-final.pdf).

Hole/component cleanup reuses canonical connected-component labeling where its
callback/storage contract is applicable. Reconstruction uses a bounded queue flood, not a new general graph engine. Footprints
declare integer offsets and operation/reflection conventions. Outside values,
NoData barriers, connectivity, canonical empty/full behavior and cancellation
must be documented per operation; no alpha interpretation is inferred.

All outputs reuse raster-d ownership and ImageOperationLimits/ RasterImageError.
Work budgets include every explicit live scratch array; result budgets count
owned pixels, not metadata/stack/allocator/RSS. Returned failures publish no
partial owner; input remains stable and unchanged. Allocation and cancellation
callback exceptions propagate. Independent geometric/reference cases, topology
laws, external consumers, DMD/LDC, archives and normal-release costs are required.

Normal-release qualification exposed material cleanup cost from reserving a
complete component-statistics node for every pixel. Each candidate horizontal
run can introduce at most one provisional label because later pixels always
have a matching left neighbor. Count those runs before each pass and pass that
bound to the unchanged component engine; recount holes after object removal.
This preserves canonical labels/statistics and removes unjustified per-pixel
node initialization for solid masks. Checkerboards still admit their full run
count. No heuristic label cap or incomplete fallback is introduced.

The frontend-2.111 tiny-hypot defect uses the shared TC-0004 self-expiring gate;
frontend 2.112 and newer use native hypot. Numeric distance and exact nearest
classification remain distinct, independently tested contracts.
