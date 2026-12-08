# ADR 0039 — Deterministic marker-controlled image watershed

Accepted for #246, 2026-12-07; extends ADRs 0034 and 0036. The existing approximate
repeated-scan watershed in analysis.primitives keeps its documented contract.

Admit opt-in imagery.watershed on typed caller pixels and uint markers, separate
from the feature Engine. ThresholdInput defines raw/normalized or declared RGB
luminance elevation. Mask/availability is independent; alpha is not inferred.
The ROI is a complete domain with explicit four/eight-neighbor connectivity.
Supplied positive uint marker IDs are preserved, including adjacent equal or
different markers. Zero is unseeded. Invalid/inactive markers are rejected rather
than silently dropped. Nonfinite elevation follows explicit exclude/reject policy.

Flood by a bounded binary min-heap. Every valid marker starts protected, queued
in row-major source order with a unique insertion serial. Compare propagated
flood level first, then insertion serial. A new neighbor gets max(parent flood
level, its elevation). Visit offsets in row-major order (north, west, east,
south for four-connectivity). A pixel is queued once at first discovery. This
procedural FIFO-on-equal-level contract defines plateau competition; do not
claim a stronger unproved lexicographic metric or partition-independent tiling.
No automatic minimum finding, compactness or path-distance weighting is inferred.

Default no-line mode assigns membership at enqueue and floods every seeded
connected domain. Optional blockConflicts mode assigns on pop: an unprotected
candidate with an already assigned/protected neighbor of another positive label
becomes a zero-label ridge and does not propagate. Protected seeds always keep
their labels. The ridge plane is explicit; adjacent markers need not have an
inserted separator, line thickness/topology is not universally guaranteed, and
this policy is not asserted identical to scikit-image watershed_line. Unreached
valid components remain label zero with validity one and ridge zero. Unavailable
cells have three zeros. Output uint planes are label, validity0/1 and ridge0/1,
with local origin zero; caller retains earlier ROI/grid offsets externally.

Snapshots, one-entry-per-pixel queue and staged labels use checked linear work
payload; output reuses the existing mutable raster-d lease owner.
There is no second raster owner, generic error enum, geometry dependency or codec.
All failures publish no partial raster and leave inputs stable. Existing shared
ImageOperationLimits separates new result pixels from explicit dynamic work;
metadata/stack/allocator overhead/RSS are excluded. Cooperative cancellation
checks rows/heap blocks/publication; allocation/query exceptions propagate.

Qualification requires an independent ordered flood oracle (different queue
representation), matching-policy mature controls, permanent equal-level/marker/
missing/ROI/layout regressions, distance-to-markers touching-object example,
all compilers, scoped/negative APIs, actual source archives, unfamiliar-reader
review and normal-release runtime/memory costs. Mixed-domain endpoints/seed
priorities and classical line-policy differences must remain visible.
