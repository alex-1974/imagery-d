# Marker watershed qualification — 2026-12-08

Scope: #246, ADR 0039, direct imagery.watershed. Caller-supplied typed elevation,
explicit uint markers, separate availability and bounded whole-domain priority
flooding. Existing approximate feature watershed is unchanged. No new raster
owner, generic error enum, automatic minimum selection or scheduler is admitted.

## Independent controls and ownership

All six supported compilers pass root no-io unittests (56 modules), strict
positive/negative API/lifetime probes and optimized-check external consumers:
DMD 2.111.0/2.112.1/2.113.0, LDC 1.41.0/1.42.0/1.43.0 with DUB 1.40. The explicit
logged latest LDC x86-64-v3 wrapper additionally passes the independent oracle.
[Seven reference records](../benchmarks/watershed-reference-2026-12-08.json).

Each compiler passes 1,482 full three-plane comparisons against an independent
ordered-list flood interpreter, using linear next-entry selection rather than
the production binary heap. Controls cover analytical plateaus, 2x2 elevation/
marker combinations, both connectivity/line policies, four storage types/eight
layouts, ROI/NoData/borders/unseeded domains and finite extremes. Label IDs,
availability and ridge bits compare exactly.

No-line mature comparisons retain 737 exact scikit-image matches and nine
seed-tie differences. Those nine runs are two witness geometries (one minimal
geometry across eight layouts), not nine unrelated discoveries. scikit-image
0.26 initially gives seeds the same age; its heap may reorder equal-height seeds.
This API deliberately gives each seed a unique source row-order serial. The
minimal isolated-low-seed case and its full expected/native rasters are retained;
no blanket equivalence is asserted. blockConflicts is explicitly a different
line procedure from scikit-image watershed_line. References: NumPy 2.5.5,
SciPy 1.18.1, scikit-image 0.26.0 and their published primary source.

An [independent core reviewer](watershed-core-review-2026-12-08.md) separately
executes 88,948 cases per floor DMD/latest LDC: exhaustive elevation/marker/mask/
policy combinations, 6,000 generated typed/strided/ROI cases and extremes.
Expected inactive-marker failures are included in that count, not advertised as
successful image partitions. Its own append-only/linear-selection interpreter
imports neither the author oracle nor its expected outputs. Hand-derived
priority/protected-marker cases, all observed cancel points, exact small payload
boundaries, huge logical broadcast domains and post-input/Result owner lifetime
pass. Four intentional mutations (FIFO reversal, lost flood maximum, ignored
protected conflicts, undersized heap) are detected; they are test controls,
not findings in the qualified implementation.

The existing narrow Result constructor admits uint POD label storage. The
trusted body remains the same fresh success constructor. Independent strict
pack/negative probes verify uint copy/move/destruction, value extraction and
re-retain, without claiming general owner-Result copying/composition. Current
float+uint removal canaries are actually instantiated; inverted uint-only
controls fail under DMD floor/current and latest LDC. This extends the existing
TC-0020 proof to one exact raster-d POD sample type, not arbitrary owner hooks.

Public regressions cover result/work caps exactly and one byte below, every
query point in a small request, query exception propagation, nonfinite reject/
exclude, inactive positive markers, protected uint.max and retained output after
input/Result reset and GC. Scoped compile-negatives reject output-view escape
and unsupported uint elevation. Raw test fixtures are isolated; no new trusted
pixel kernel or global safety suppression is added.

## Reader, guide, package and documentation

A separate [unfamiliar reader](watershed-reader-2026-12-08.md) reviews all 13
new public declarations and the complete guide with six questions. Its own
public consumer passes normal floor DMD/latest LDC debug, 604 assertions each;
these include repeated plane accesses, not 604 independent algorithm cases.
Isolated consumer/template DIP1000 checks also pass. Global-preview whole-package
builds fail in existing feature/window kernels and are explicitly not called a
whole-package DIP1000 success. These independent consumers do not use author
or core-review expected arrays.

Two reference gaps are corrected and reader-confirmed: concrete error mapping
and a public resource formula naming qualified Linux x86-64/compilers rather
than an inaccessible private type. The guide's read-failure wording is aligned
with elevation missing policy. Reviewer programs, manifests, targeted closure,
strict canaries and mutation evidence are retained. Both reviewers are agents
under the maintainer's operator, not human or independent-organization approval.

The executable distance-to-negative-elevation/two-explicit-markers guide passes
floor DMD/latest LDC. Both compilers pass an ordinary-release consumer against
actual filtered git archives. Package preflight passes. Rendered Ddoc passes
1,801 public declarations, including successful UFCS on the function page;
no new public module is hidden. Existing compiler/DDox workarounds remain scoped.

## Normal-release cost

[Recorded measurements](../benchmarks/watershed-2026-12-08.json): LDC 1.43.0
ordinary DUB release, default portable ISA/bounds, CPU 0/i7-9750H, one BLAS/OMP
thread, three warmups/five rounds. Thermal/frequency/background state was not
locked. The 128x96 padded double field has sixteen uint seeds with unique initial
heights, full byte availability and four-neighbor connectivity.

| Policy | D ms | Mature provider ms | Interpretation |
| --- | ---: | ---: | --- |
| No lines | 1.4554 | 1.905553 | Exact benchmark labels verified; D also emits validity/ridge planes and admits work/result/cancel |
| blockConflicts | 1.5588 | 3.793471 | Different from mature watershed_line; context timing only, output identities differ |

Native input is dense float64/int64 and returns one label plane; it does not
provide arbitrary raster layout, explicit memory caps or cancellation. The
line-policy timing cannot establish a speedup for equivalent work. No universal
throughput/parity or expanded 60-fps claim follows from either fixture.

Explicit working payload is double observations, uint labels, byte flags and
one n-entry fixed-capacity heap: 37*n bytes on qualified Linux x86-64 (24-byte
entry). Pixel output is separately 12*n. GC deltas include scratch and raster
metadata; malloc output/source pixels, allocator overhead, old owners and process
RSS are separate. One discovery bit never clears, proving at most n total pushes;
no hidden resizing queue is used. Work is O(n log n), cancellation cooperative
per row/256 pops/publication, not a hard deadline. Other ABIs are not qualified
by the numeric 37 coefficient.

## Remaining limits

The complete ROI is global; independent fixed-halo viewport partitions may
change competition. Labels are source IDs, not inferred semantic membership.
Nonfinite/domain-invalid elevation follows explicit missing policy; a positive
marker on excluded support fails. Default flood fills seeded components; valid
unseeded cells remain (0,1,0). Conflict barriers retain (0,1,1), preserve adjacent
markers and may produce pockets/variable thickness. No universal one-pixel ridge,
compactness, geographic interpretation or topology guarantee is asserted.
This qualifies a development feature, not a release or manual Dunia scene gate.
