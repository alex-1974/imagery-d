# Global and adaptive thresholds — 2026-12-07

Issue #242 extends the #237/#238 raster contracts on development baseline
`36fd80d3b3cb67e70f1acedcc8ce7b427f0a59ad`. ADR 0034 precedes implementation;
`4bc7792` introduces the operators and `8b20b56` corrects a tiny population-
variance carrier guard. This is development qualification, not a release or
a frame-rate extension. See [ADR 0034](../adr/0034-threshold-masks-and-estimation.md)
and the [consumer guide](../how-to/thresholding.md).

## Public contracts and author review

Direct imports from `imagery.threshold` admit u8/u16/f32/f64 raster-d views:
fixed cutoff/range predicates, global Otsu estimation from a source or supplied
counts, adaptive mean/Gaussian/Sauvola masks, and local threshold fields.
Ordinary calls and UFCS share contracts. Source channels are explicit raw or
normalized numeric planes, or declared straight linear/sRGB luminance through
color-d XYZ-D65 Y. Alpha does not weight observations; premultiplied inputs
require conversion. No codec, CRS, product metadata or feature Engine is needed.

Binary output owns two byte planes: value 0/255 and classification validity
0/255. Valid background is `(0,255)`; unclassified is `(0,0)`. Local fields own
double threshold/validity planes, with validity 0/1. Estimation membership,
application membership and input availability are separate masks. Estimation
is unweighted nonzero membership; application accepts only binary 0/255 within
the output ROI. Missing observations are excluded or rejected explicitly.
Missing data never becomes foreground through predicate inversion. A local
field may be available even when its center cannot be classified.

Otsu declares uniform bins/range, finite outlier treatment and rounded edge
membership. The lowest mathematically maximizing split wins, using bounded
exact integer cross-products for ambiguous floating comparisons. The cutoff is
the winning bin center. A constant eligible source returns its actual value
without allocating a histogram; empty support fails. Supplied counts cannot
recover an original constant and must sum to at most `ulong.max`.

The author reviewed signatures, defaults, private construction, noncopyable
scratch, borrowed lifetimes, masks/halos, exceptions, failure output and budgets.
An unsuccessful operation publishes no partial owner and never changes source
backing; reusable scratch may change. Allocation Errors and callback exceptions
propagate. Keep source/mask backing stable during the synchronous call.
Payload admission covers result/retained working arrays and conservative growth
overlap, not stack, metadata, allocator overhead, unreachable GC blocks or RSS.
No new production `@trusted` boundary, owner or execution engine is introduced.
The author audit and independent mathematical controls are not an independent
consumer readability review; the maintainer's pre-1.0 waiver of #220 applies.

## Independent numerical controls

`tools/verify-threshold.py` uses exact Fraction histogram scores and a direct
Cartesian neighborhood oracle with 1,200-digit Decimal arithmetic, independent
coordinate extension and straight-RGB conversion. It does not call production
histogram, mapping or window helpers. NumPy 2.5.5, SciPy 1.18.1 and scikit-image
0.26.0 are test-only pins. The final corpus has **1,099 cases**, including 46
expected failures and 169 successful source/supplied-histogram Otsu cases.

Coverage includes all four sample types, all borders and local methods,
constants/bimodal/ties, counts near `ulong.max`, 65,536 bins, sparse validity,
independent masks, nonfinite observations, signed/extreme finite data, large
offsets, tiny deviations, 1e-280..1e280 scales, and radius 128. Separate external
controls include 86 scikit-image histogram cases, 8 scikit-image Sauvola cases
and 138 SciPy local-filter cases.

| Metric | Worst observed across six compilers | Gate |
| --- | ---: | ---: |
| Otsu cutoff, scaled | 1.1102230246251568e-16 | 4e-16 |
| Local field vs Decimal, scaled | 6.167905692361981e-16 | 3e-15 |
| Local field vs SciPy, scaled | 2.0970879354030735e-15 | 5e-15 |
| Binary classification differences | 0 | Exact, except independently verified near-cutoff cases |

Errors scale with the declared measurement/threshold magnitude, with a 1e-300
floor rather than a hidden absolute unit tolerance. Gate headroom is about
3.6×, 4.9× and 2.4× respectively. The harness permits a binary difference only
when its observation is independently within the field tolerance of the exact
cutoff; none occurred. Raw-square C-library Sauvola controls omit extreme,
underflow-prone and near-flat data where their weaker arithmetic is unsuitable;
Decimal still checks those cases. These observations are not a universal
bitwise or full-domain relative-error promise.

The final tiny-variance case exposed a real defect in the first optimized
carrier guard: normal squared differences need not yield a normal population
variance after division by window population. The archived `4bc7792` LDC release
has scaled error **5.250671874764944e-14**, above the 3e-15 gate; `8b20b56` matches
the Decimal-rounded cutoff on that case. The guard now accounts for population
before choosing the raw unit-domain carrier; other data uses the complete scaled
path. A permanent analytic one-ULP regression fails against the old actual
archive and passes against the corrected archive. See the
[before/after measurement](../benchmarks/threshold-carrier-2026-12-07.json).

The external D consumer additionally requires exact whole-image/ROI equivalence
for planar/interleaved/padded/negative-stride sources, including sparse masks
and both luminance transfers. A 273×39 source crosses the internal 256-column
tile boundary; both eligible shared tiles and complete scaled fallbacks are
checked. Source-anchored tiles select the same arithmetic independently of
requested ROI. Radius-zero identities and tiny-sigma zero-weight dependencies
are checked for all four types. Failure cases cover malformed/fractional masks,
missing center versus field support, empty support, work/result admission,
overflow, cancellation at final publication, callback exceptions and owner
lifetime after releasing the source.

## Compiler, documentation and package gates

DMD 2.111.0 / 2.112.1 / 2.113.0 and LDC 1.41.0 / 1.42.0 / 1.43.0 pass the root
no-io/default unit suites (50/51 modules), strict positive ordinary/UFCS API
probes, compile-negative workspace-copy/unsupported-type/escaping-borrow probes,
and debug plus optimized external consumers. After the final carrier correction,
all six optimized consumers and all **1,099** independent cases are rerun.
An additional LDC 1.43 x86-64-v3 optimized consumer/reference run passes.
This matrix is local Linux qualification; hosted platform checks are recorded
on the exact PR head and integration commit.

Existing feature reference checks pass after exposing the shared internal
window kernel: 33,480 local-statistics samples (mean absolute error
0.000122070312, deviation error 8.8817842e-16), 20 tensor cases and 27 Hessian
fixture/variant/polarity cases among the wider harness. Hessian exact-stencil
response error remains 1.702197410802242e-17 and angle error zero. Only package
visibility changes in the reused kernel and border mapper; their math is unchanged.

The real filtered `git archive` is the dependency of a separate DUB consumer:
DMD floor debug and LDC latest normal release pass, as does a final corrected
DMD floor normal-release archive. The archive includes both threshold modules
and excludes tests; no checkout-source import substitutes for package testing.
Package metadata/filter preflight passes. The guide's standalone
Otsu → binary mask → connected-components program runs on DMD floor and LDC
latest. Rendered Ddoc audits **1,592 declarations with zero failures**, including
77 threshold declarations and five attached public examples. The internal
histogram helper has no published API page. The floor release-readiness workflow
now runs the consumer, independent reference and actual archive checks.

## Representative normal-release performance and memory

[Recorded measurements](../benchmarks/threshold-2026-12-07.json) retain all rounds,
compiler/platform/affinity, checksums, payload and allocation data: **80 D timing
cases and 128 C-library controls**, three warm-ups and five measured rounds.
LDC 1.43 uses ordinary DUB release optimization/inlining, retaining bounds checks
in safe code, without a manual bounds override. Intel i7-9750H, Linux x86-64,
CPU 0 affinity, host frequency defaults; background/thermal movement is not
controlled. Source SHA-256 is recorded and matches the `8b20b56` archive build.

Input is 256×192 padded interleaved Float32 RGB, with double working precision.
Plane-zero controls include conversion; luminance controls include straight-sRGB
transfer/Y conversion. Masked cases omit roughly 1/29 observations. Separate
scientific Float64 cases use `1e210 + 1e200*(n/255)`, with declared offset and R.
Every C control constructs equivalent complete value/validity output. Fixture
generation and output-checksum scans are outside operation timing. Checksums
must agree before accepting measurements. C controls omit general borrowed
layouts, exact constant certificates, strict missing dependencies, cancellation
and admission. Their running O(1) and separable O(window width) methods are
reported separately. The centered/scaled global HDR C control is suitable for
this gentle fixture, not a replacement for full-domain local scaling.

| Family / radius | Reused ms | Retained scratch bytes | Imagery / C control |
| --- | ---: | ---: | ---: |
| fixed / 1 | 0.945 | 0 | 5.81× native |
| Otsu / 1 | 3.601 | 2,048 | 4.15× native |
| mean / 7 | 4.248 | 3,286,158 | 6.57× running; 3.12× separable |
| Gaussian / 7 | 13.709 | 309,870 | 10.83× native |
| Sauvola / 7 | 3.718 | 3,286,158 | 2.88× running; 1.16× separable |
| Sauvola field / 7 | 3.318 | 3,286,158 | 2.58× running; 1.02× separable |
| masked mean / 7 | 24.809 | 3,286,158 | 14.76× running; 8.69× separable |
| masked Sauvola / 15 | 81.031 | 3,873,822 | 19.40× running; 9.39× separable |
| scientific mean / 15 | 46.151 | 3,873,822 | 58.87× running; 17.67× separable |
| scientific Gaussian / 15 | 47.676 | 637,950 | 24.05× native |
| scientific Sauvola / 15 | 91.666 | 3,873,822 | 35.51× running; 14.61× separable |
| luminance fixed / 1 | 4.144 | 0 | 0.67× native |
| luminance Otsu / 1 | 11.195 | 2,048 | 1.90× native |
| luminance Gaussian / 7 | 22.118 | 314,190 | 2.97× native |
| luminance Sauvola / 7 | 8.754 | 3,290,478 | 1.19× running; 1.02× separable |

Reuse avoids repeated working allocation; each owned mask still allocates its
98,304-byte pixel payload and about 64 measured thread-GC metadata bytes.
Fields have 786,432 pixel bytes. Reused Otsu has zero measured GC allocation.
One-shot/reused latency differences are not uniformly directional; no amortized
latency break-even or allocation-free owner claim is made. Retained capacity
is not RSS. Complete fallbacks can retain an admitted shared tile allocated
before eligibility is known; this is included in reported workspace bytes.

The material C-library gap was investigated during implementation. Ordinary
eligible mean/Sauvola data reuses the already qualified source-anchored rolling
window kernel, with rebasing when required. Gaussian uses a bounded horizontal
row cache. Missing, scientific or underflow-prone supports use centered/scaled
local records and exact-constant tracking rather than weaker raw moments. Their
record/state traffic and multiple checked passes explain substantial remaining
cost; Gaussian and the complete fallback also scale with support width.
Luminance Otsu makes two source/Y scans rather than allocating a complete
projection. These are explicit bounded-memory/numeric tradeoffs, not measured
algorithmic parity with dense C loops. The initial prototype was uncommitted,
so no revision-backed speedup is claimed for its optimization. The recorded
fallback costs do not support a general 60-fps claim or an interactive latency
guarantee; future acceleration must preserve the admitted numeric domain.
