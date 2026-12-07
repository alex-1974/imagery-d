# Binary topology qualification — 2026-12-07

Issue #243; direct module `imagery.mask_topology`. Production implementation
`ce49e91`, documentation/example refinement `2c5fb21`, based on `f567b25` develop.
An explicit LDC x86-64-v3 compiler wrapper also passes the full consumer and
2665-case reference (the invocation log proves the flag was actually supplied).
This is optional qualification; portable code generation remains the default.

All five families reuse raster-d owners and the shared error/payload conventions.
Whole-domain ROI, byte membership versus availability, local result origins,
nearest-coordinate provenance, NoData, failure and cancellation are explicit in
source Ddoc and the [consumer guide](../how-to/mask-topology.md).

## Correctness and support

DMD 2.111.0/2.112.1/2.113.0 and LDC 1.41.0/1.42.0/1.43.0 pass the optimized-checks
external consumer and 2665 independent cases each: distance 552, Guo–Hall thinning
545, cleanup 544, footprints 512, reconstruction 512. The references use exact
Fraction squared physical metrics and Python hypot, SciPy labels/EDT, scikit-image
thin/reconstruction and independent footprint/flood rules. 519 SciPy distance
controls and 1090 component/hole topology laws pass. Binary output, availability
and canonical nearest coordinates are exact. One invalid-spacing request checks
returned failure. Nearest point classification remains exact when rounded
physical distances coincide; the [before/after regression](../benchmarks/mask-nearest-2026-12-07.json)
exposes the earlier flaw rather than widening its metric gate.

Worst physical-distance error divided by the characteristic measurement scale
(maximum spacing/expected field distance) is 1.6276493091441567e-16, gate 5e-16.
Worst nonzero-cell relative error is 2.1529241455880097e-16, gate 1e-15; zero
references remain exactly zero. The second gate also protects tiny-axis distances
under extreme anisotropy. Tolerances admit a few binary64 rounding steps, not
changes to nearest identity. Frontend 2.111 uses the self-expiring workspace
TC-0004 hypot workaround; newer frontends use native hypot. Negative/reversed and
padded/interleaved layouts, nonzero ROIs, full/empty domains, borders, ties,
bridges/loops, unknown support and rescaled physical units are covered.

Before the run-bound refinement, all six root suites pass (52 no-io/53 default
modules), plus strict DIP1000 positive/negative API probes. The refinement
changes only cleanup's admitted provisional-node capacity: each horizontal
candidate run can introduce at most one label. It recounts holes after object
removal. All six complete consumer/reference corpora pass again; floor DMD and
latest LDC root no-io suites pass after refinement. Every compiler sees the same
public surface. This avoids repeating unrelated codec tests after a private
label-cap refinement while preserving final semantic qualification.

Filtered `git archive` consumer gates pass on floor DMD/latest LDC ordinary
release. The actual guide compiles/runs on both. The rendered Ddoc gate covers
1671 public declarations, including all 38 new mask declarations and the shared
successful five-operation UFCS example on MaskInput. Independent unfamiliar-reader
review identified and corrected local output-origin/import/release-boundary gaps;
this is agent review under the same operator, not human or independent-operator
real-scene acceptance. General source/reference review remains distinct from
actual Dunia scene acceptance in #187.

## Normal-release cost and admitted tradeoff

[Measurement record](../benchmarks/mask-topology-2026-12-07.json): ordinary LDC
1.43.0 release with bounds checks at safe boundaries, CPU 0 affinity on an
i7-9750H, 3 warmups/5 rounds. The 128x96 annulus/sparse-pixel input has padded
interleaved value/validity planes, all available. C-backed SciPy/scikit-image
controls include conversion and corresponding output-plane materialization.
The report retains each round, checksums, GC bytes, separate malloc pixel bytes
and exact admitted work caps discovered outside timing. Frequency/thermal/background
movement is uncontrolled. These small-image observations imply no 60-fps guarantee.

| Family | D median ms | Reference median ms | D/reference | Work payload bytes |
| --- | ---: | ---: | ---: | ---: |
| Distance + nearest | 1.2167 | 0.671675 | 1.81 | 124424 |
| Guo–Hall thinning | 1.5974 | 7.613866 | 0.21 | 36864 |
| Component/hole cleanup | 1.3050 | 0.376194 | 3.47 | 183097 |
| Marker reconstruction | 0.4320 | 2.309448 | 0.19 | 147456 |
| Cross opening | 0.4026 | 0.250709 | 1.61 | 36904 |

Initial cleanup reserved a statistics record per pixel: admitted work 4639577
bytes and GC allocation 9154800 bytes per call. A mathematically sufficient run
bound reduces those observations to 183097 and 237808 bytes. Existing per-pixel
snapshot/label/decision buffers stay bounded; checkerboards retain their full
run bound. The earlier cleanup D median was 2.1957 ms, but independent control
timings also moved; no precise portable speedup is inferred from two unpaired
runs. Payload/allocation reduction establishes the specific mechanism.

Remaining cleanup cost (3.47 times this specialized C label/count control) is an
accepted reuse tradeoff: imagery's canonical engine performs validated callback
row access, canonical labeling, perimeters/moments/region-statistics and generic
policy work that count-only cleanup does not need. This avoids introducing a
second component engine solely for cleanup. Distance also pays declared
availability and exact anisotropic seed/tie classification absent from the
SciPy native nearest tie contract; arbitrary-footprint raster reads have checked
view/availability overhead. These comparisons do not establish full-domain C
parity. Thinning/reconstruction comparisons use matching connectivity/Guo–Hall
semantics and complete result materialization, not a different algorithm variant.

Budgets count explicit live payload; repeated cleanup passes can leave unreachable
GC blocks until collection. Metadata, scalar stack, allocator overhead, inputs,
old independent owners and RSS are excluded. There is no allocation-free promise,
threading/real-time guarantee, implicit CRS or Euclidean medial-axis API.
