# Image orientation and geometric transforms — 2026-12-07

Issue #240 extends development baseline `be828ae` under ADR 0035. The first
implementation is `73cce88`; bounded axis-weight reuse and ordinary accumulation
are introduced by `210e439`. This is development qualification, not a release.
See the [consumer guide](../how-to/transforming.md).

## Admitted contracts and author review

`imagery.transform` admits exact orientation for u8/u16/f32/f64, forward
row-major pixel-center homographies, rotation construction, fixed/expanded
canvases, target-region rendering and independently owned raster-d output.
Exact orientation preserves every plane and floating bit pattern. General
reconstruction admits nearest/bilinear/Catmull–Rom/Lanczos3 and declared raw
numeric or straight sRGB/linear/premultiplied color policies from resize.
Area integration remains resize-only. Explicit source-space footprints widen
reconstruction support; they are not automatic projective EWA antialiasing.

Matrices act on full-source integer centers. Prepared geometry inverts the map;
output owners begin at zero and callers retain the external target grid origin.
Expanded bounds use source cell corners and reject a horizon across the closed
extent. Fixed canvases can represent undefined inverse positions as constant
fill. Source-region borders are replicate, two reflections, wrap or explicit
available fill, independently of NoData. Positive filters may renormalize
unavailable support; signed filters require strict availability.

The author reviewed signatures, `.init`, private validated construction, plan
copying, noncopyable scratch, borrowing, masks, exceptions, output failure and
budgets. Returned failures publish no partial owner and never modify source;
scratch may change. Allocation Errors and query exceptions propagate. All
borrowed backing remains stable during the synchronous call. No production
trust boundary, raster owner, codec, CRS engine or application scheduler is added.
The author audit and independent mathematical controls are not an independent
consumer readability review; #220 remains a separate acceptance task.

## Independent numerical and semantic controls

`tools/verify-transform.py` records **574 cases**, including five expected
invalid-support failures. It independently inverts matrices with NumPy and
evaluates Cartesian neighborhoods with `math.fsum`, separate coordinate
extension, transfer/color formulas and storage quantization. It does not import
production mapping, kernel, decode or sum helpers. All four types, six pixel
models, five borders, four reconstruction filters, fractional translations,
perspective mappings, expanded grids, sparse validity, widened support and
planar/interleaved/padded/negative-stride layouts are included.

| Metric | Worst across six compilers and x86-64-v3 | Gate |
| --- | ---: | ---: |
| Float32 error, input-scale normalized | 0 | 6e-8 |
| Float64 error, input-scale normalized | 5.88418203051333e-15 | 1e-14 |
| SciPy local-coordinate control, normalized | 3.037675177388184e-15 | 1e-14 for f64; 6e-8 for f32 |
| Integer storage differences | 18 samples, one quantum each | Only independently verified half-boundary cases |

The Float32 gate is approximately one storage quantum at unit magnitude. It was
tightened from the exploratory 3e-7 after observing exact final-corpus storage
on all supported compilers; the earlier scaled carrier had a 5.96e-8 maximum.
Zero observed error does not promise universal bitwise equality with every
reference/platform. Float64/SciPy gates have about 1.7×/3.3× headroom. Integer
differences must be within 5e-8 raw storage units of a mathematical half boundary;
all other differing integer samples fail. The corpus contains 44 SciPy controls.
Nearest controls select the integer index before SciPy extension because its
native continuous-mirror negative-half convention differs from this API.

Permanent external D laws additionally require exact orientation/inverse
composition and identical results under eight legal storage layouts, including
NaN payload and negative-zero bits. Exact orientation matrices must reproduce
the corresponding nearest warp. Every local filter/border and declared numeric/
sRGB/linear policy requires exact full-target/target-ROI crop equivalence.
Other cases cover singular matrices with preserved prepared plans, expansion,
projective horizons, outside fill versus unavailable data, zero-weight invalid
neighbors, empty support, extreme constants, payload rejection, final-publication
cancellation, thrown queries and owner lifetime after source/Result release.

The final optimization caches horizontal weights once per target pixel rather
than recomputing them for each vertical tap. Bounded unsigned/f32 and normalized
color use ordinary double accumulation with exact-constant tracking; raw double
retains the complete scaled sum. A numeric nearest path copies admitted finite
samples directly. No numerical gate or accepted domain was weakened.

## Compiler, documentation and archive checks

DMD 2.111.0 / 2.112.1 / 2.113.0 and LDC 1.41.0 / 1.42.0 / 1.43.0 pass the initial
root no-io/default suites (51/52 modules), strict positive ordinary/UFCS probes,
negative workspace-copy/plan-injection/unsupported-type probes, optimized
external consumers and independent numerical references. After the arithmetic/
weight optimization, all six consumers and references are rerun, including the
tighter Float32 gate. An explicit LDC wrapper adding `-mcpu=x86-64-v3` to every
invocation passes the same 574 cases. [Retained numeric receipts](../benchmarks/transform-reference-2026-12-07.json)
record the maxima and gates.

Actual filtered `git archive` dependencies pass as separate ordinary-release
DUB consumers under DMD floor and LDC latest. Tests are excluded from the archive;
both transform and shared resize source are present, without importing checkout
source. Package preflight passes. The real guide program runs on DMD floor and
LDC latest. Rendered Ddoc audits **1,633 public declarations with zero failures**,
including 41 transform declarations and five attached executable examples.
The documentation gate checks that UFCS calls appear in rendered family pages.
Hosted exact-head and integration receipts are recorded in the PR.

## Representative normal-release performance and memory

[Measurements](../benchmarks/transform-2026-12-07.json) retain each round, checksum,
compiler/platform/affinity, preparation, result/work payload and GC data.
LDC 1.43 uses ordinary DUB release optimization/inlining with safe bounds checks
and no manual override. Intel i7-9750H, Linux x86-64, CPU 0 affinity, host frequency
defaults; background and thermal movement are not controlled. There are three
warm-ups and five timed rounds per case, ten D timings and six C controls.

The fixture is 256×192 padded interleaved Float32 RGB with three independent raw
planes, a fixed projective map, replicate border and unit footprint. Output owns
all three planes. Exact clockwise orientation copies the same source. SciPy
controls use native Float32 input/output and include inverse/coordinate-array
construction and complete interleaved output. They omit arbitrary borrowed
layouts, validity, exact constants, admission and cancellation. C scratch is
full-frame; D scratch is per-channel plus one horizontal coefficient span.
Checksums agree. Native spline order 3 is not Catmull–Rom, so it is not presented
as a cubic or Lanczos control. These measurements do not benchmark every color,
scientific-double or footprint policy.

| Family | Reused ms | One-shot ms | Retained scratch bytes | D / C control |
| --- | ---: | ---: | ---: | ---: |
| exact orientation | 0.563 | 0.505 | 0 | 2.20× |
| nearest | 2.012 | 2.570 | 176 | 0.65× |
| bilinear | 9.246 | 8.979 | 192 | 1.83× |
| Catmull–Rom | 33.144 | 33.142 | 208 | Different C kernel; no parity claim |
| Lanczos3 | 71.152 | 69.274 | 224 | Different C kernel; no parity claim |

Result pixels occupy 589,824 bytes. Reused calls still allocate about 96 thread-GC
metadata bytes plus their independent pixel owner; one-shot working arrays bring
measured GC allocation to 336–384 bytes. Geometry preparation is scalar and about
0.3–0.7 microseconds in this receipt, too small/noisy to claim a useful latency
break-even count. Reuse primarily avoids repeated working allocation; latency
differences are not uniformly directional. Payload caps exclude scalar stack,
metadata, allocator overhead, inputs, unreachable GC blocks and independent
previous outputs. They are not RSS limits.

Material costs were investigated by removing repeated horizontal coefficient
evaluation and unnecessary scaled arithmetic on bounded data. The remaining
bilinear gap accompanies checked support access and per-channel exact-constant
tracking. Wider kernels still perform Cartesian checked reads; Lanczos also
evaluates source-position-dependent sinc weights. Future acceleration must keep
these sample, constant, color, availability and bounded-memory contracts.
No before/after speedup is claimed from the exploratory runs: unrelated exact
orientation also moved substantially, indicating common measurement drift.
No general 60-fps, total-frame latency or full-domain C-library parity is claimed.
