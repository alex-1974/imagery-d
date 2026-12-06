# Configurable kernels and unsharp masking — 2026-12-06

Issue #241 extends the #238 raster contracts on the post-v0.5.0 `develop`
baseline `26e9605b9a9c5d10637ae6bb255746152d7ca64a`. The implementation is
introduced by `fabedb6`, with additional regression coverage in `032a499`.
This is development qualification, not a release or a frame-rate extension.
See [ADR 0033](../adr/0033-convolution-and-unsharp.md) and the
[consumer guide](../how-to/convolution.md) for the admitted contracts.

## Admitted public surface and author review

Direct imports from `imagery.convolution` admit typed u8/u16/f32/f64 input and
same-type owned output: direct/separable correlation or convolution, explicit
anchors, normalization, five borders, bias and output clipping. Prepared plans
share immutable coefficient snapshots; noncopyable scratch retains row/ring
storage rather than full-frame intermediates. Gaussian unsharp admits explicit
sample/normalized thresholds and independent numeric channels or declared
straight-RGB luminance through color-d. There is no second owner, trust boundary,
codec, scheduler or implicit alpha/NoData/color meaning.

The author reviewed public signatures, `.init`, private plan construction,
copying, borrowed lifetimes, masks/halos, exceptions, failure output and budgets.
Unsuccessful preparation preserves the ref plan. Unsuccessful filtering returns
no partial owner and never modifies its source; scratch may change. Allocation
Errors and cancellation exceptions propagate. Payload admission is not RSS.
An author audit and independent mathematical controls are not an independent
consumer readability review; the maintainer's pre-1.0 waiver of #220 still applies.

Luminance processing is opacity-independent straight RGB: auxiliary/alpha planes
are copied and do not weight neighboring RGB. Premultiplied inputs require prior
conversion. This limitation is visible in Ddoc and the guide. Numeric floating
output preserves finite overshoot; unsigned output saturates/rounds half up.
Sum-normalized constant supports use an exact identity shortcut. Otherwise
ordinary ordered double products/sums define arithmetic, and nonrepresentable
computations fail even if another ordering could fit. Direct/separable and
external evaluation orders can differ near integer half boundaries.

## Numerical controls

`tools/verify-convolution.py` uses a direct Cartesian 2-D neighborhood oracle
with independent coordinate extension, `math.fsum`, Gaussian construction and
straight-RGB transfer/luminance formulas. It does not call production coefficient,
row-cache or coordinate helpers. NumPy 2.4.6 and SciPy 1.17.1 are test-only pins.
The 1,058 cases include all four types, singleton/tiny/ordinary images, asymmetric,
even/odd/derivative and separable kernels, explicit anchors and operations,
normalization, all borders, impulses/constants/checkers/signed samples, ROI/layout
variants, fractional selection, strict validity and zero-weight dependencies.
There are 34 expected invalid-sample cases.

| Metric | Worst observed across six compilers | Gate |
| --- | ---: | ---: |
| u8/u16 stored samples | 1 quantum | Exact except independently verified half-boundary cases |
| Float32 absolute error | 4.76837158203125e-7 | 2e-6 |
| Float64 absolute error, direct math | 1.7763568394002505e-15 | 2e-14 |
| Float64, 200 SciPy convolve/correlate controls | 3.552713678800501e-15 | 2e-14 |

The integer exception occurs in 27 cases; every differing sample must be within
1e-8 of a mathematical half boundary before storage. Other integer differences
fail the harness. Float32 permits accumulation and final-cast variation across
reference orders. The shared Float64 gate is about 5.6 times the worst independent
SciPy error, allowing compiler/transfer/order variation without loosening it to a
public full-domain absolute-error promise. The direct-math subcorpus alone has
about 11.3 times headroom; its common gate deliberately also covers the SciPy
subcorpus and color processing. All six portable builds have identical recorded
maxima. An additional LDC 1.43 x86-64-v3 optimized consumer/reference run
passes with those same maxima. Extreme finite overflow and exact constant support have separate
production regressions; ordinary corpus tolerances do not describe conditioning
of every arbitrary signed kernel.

The permanent external D consumer additionally requires exact whole-image/ROI
crop equivalence and exact planar/interleaved/padded/negative-stride equivalence,
including both luminance transfers with permuted RGB indices. It tests alpha/aux
preservation, unchanged quiet-NaN payload and signed-zero bits, amount-zero and
threshold-suppressed identities, malformed kernels and plan
snapshot mutation during callbacks, retained-work/result caps, lifetime after
source release, thrown cancellation and cancellation at final publication.
Sparse horizontal cache validity is independent of which outputs were selected
on an earlier row; zero direct/vertical supports impose no sample dependencies.

The shared double Gaussian coefficient construction was extracted from
`structure_tensor` without changing its expression or accumulation order.
The existing feature reference harness passes after extraction: 20 tensor
exact-stencil cases and 27 Hessian fixture/variant/polarity cases, among its
other production checks. Hessian exact-stencil response error remains
1.702197410802242e-17 and angle error zero. Its separate reference environment
uses NumPy 2.5.5, OpenCV 5.1.0, SciPy 1.18.1 and scikit-image 0.26.0.

## Compiler, documentation and package gates

DMD 2.111.0 / 2.112.1 / 2.113.0 and LDC 1.41.0 / 1.42.0 / 1.43.0 pass:

- root no-io and default unit suites: 48 and 49 modules respectively;
- strict DIP1000 ordinary/UFCS positive contracts for all four numeric types;
- rejection of mutable workspace copying, injected direct/Gaussian plans,
  unsupported sample types and returned borrows escaping local owners;
- the external consumer in debug and optimized builds retaining assertions and
  safe bounds checks;
- all 1,058 independent cases and 200 SciPy controls per compiler.

The final NaN-bit/final-cancellation regressions were rerun on all three DMDs;
the LDC 1.43 normal-release and x86-64-v3 consumers also include them. These are owning
convenience operations, so no allocation-free or nothrow claim is made.

The actual filtered `git archive` is used as the dependency of a separate DUB
consumer under DMD floor debug and LDC latest normal release. It includes the
new public module and internal Gaussian helper, contains no repository tests,
and runs the same consumer checks without importing checkout source. Package
metadata/filter preflight passes. The guide's real standalone program compiles
and runs on DMD floor and LDC latest. Rendered Ddoc audits 1,515 declarations
with zero failures, including attached public UFCS examples; the internal helper
has no published API page. Stylesheet and nested-page assets pass the existing
documentation gate.

The release-readiness floor workflow now runs the consumer, independent oracle
and actual archive consumer. Existing feature references also protect the reused
Gaussian helper. Hosted exact-head and integration results are recorded in the PR.

## Representative normal-release performance and memory

[Recorded measurements](../benchmarks/convolution-2026-12-06.json) retain each
round, compiler/platform/affinity, preparation, prepared/one-shot operation,
checksum, payload and allocation data. LDC 1.43.0 uses ordinary DUB release
optimization/inlining with bounds checks in safe code; no manual bounds override.
CPU: Intel i7-9750H, Linux x86-64, CPU 0 affinity, host frequency defaults.
There are three warm-ups and five timed rounds per case. Background system and
thermal/frequency movement are not controlled, so tiny relative differences are
not qualification claims.

Input is 256×192 padded interleaved Float32 RGB; coefficients/intermediates are
double. Convolution edits one plane and copies two; unsharp edits RGB with
sigma 1, amount 1.5 and threshold zero. Every result owns all three planes.
SciPy controls include input conversion, equivalent double direct/separable
passes, output copying/casting and, for luminance, NumPy transfer/gamut work.
Checksums agree before timing is accepted. SciPy does not provide our arbitrary
borrowed-layout, strict mask-dependency, cancellation, failure or budget contract.

| Family / support | Prepared ms | One-shot ms | Retained scratch bytes | Imagery / SciPy prepared |
| --- | ---: | ---: | ---: | ---: |
| direct / 3 | 4.775 | 4.850 | 6,930 | 7.28× |
| direct / 7 | 17.258 | 17.342 | 6,966 | 7.64× |
| direct / 15 | 67.316 | 67.725 | 7,038 | 5.87× |
| separable / 3 | 3.221 | 3.231 | 13,866 | 2.57× |
| separable / 7 | 5.232 | 5.236 | 23,150 | 3.84× |
| separable / 15 | 9.321 | 9.344 | 41,718 | 5.44× |
| unsharp-channels / 3 | 9.620 | 9.688 | 13,866 | 3.28× |
| unsharp-channels / 7 | 15.344 | 15.220 | 23,150 | 5.05× |
| unsharp-channels / 15 | 27.924 | 27.828 | 41,718 | 7.08× |
| unsharp-luminance / 3 | 13.895 | 13.699 | 17,994 | 1.35× |
| unsharp-luminance / 7 | 15.824 | 15.990 | 27,342 | 1.52× |
| unsharp-luminance / 15 | 20.788 | 20.877 | 46,038 | 1.92× |

Separable 15×15 filtering is about 7.2 times faster than direct filtering on this
workload, at a larger bounded row-ring payload. Reusing scratch reduces measured
thread-GC allocation from roughly 13.7–55.2 KB to 96 bytes per owned result
(metadata); this is not a zero-allocation API. Result pixels alone are 589,824
bytes in each case. Plans range from 72–1,800 direct bytes or 48–240 separable/
Gaussian bytes. Preparation is about 0.4–3.5 microseconds here: immaterial beside
milliseconds of filtering, and too small/noisy to claim a useful latency
break-even count. Reuse primarily reduces repeated working allocation; the
one-shot/prepared latency differences are not uniformly directional.

The material remaining C-library gap was investigated, not interpreted as
algorithmic parity. The direct path checks nonzero dependencies and exact
constant support in tap/output loops; the separable path uses a row ring with
per-cell dependency state and constant tracking, followed by checked publication.
Scipy's C loops operate on admitted dense arrays and omit these contracts.
An explicit-already-normalized-weight control disables exact sum-constant
tracking while retaining the same weights on this nonconstant fixture. Its
recorded prepared medians are 4.45/15.47/59.28 ms direct and 3.01/4.84/8.74 ms
separable, versus 4.78/17.26/67.32 and 3.22/5.23/9.32 ms with the stronger
constant contract. This explains part of the overhead, not the entire gap.
A raw amount-zero owned-copy control costs about 0.65 ms versus 0.024 ms NumPy
copy: generic checked per-sample copy/publication also has visible overhead.
Luminance additionally runs color-d transfer operations on scoped raster data,
where the Python control uses vectorized bulk arrays.

The accepted implementation is a portable checked scalar baseline for supplied
kernels. It preserves full numeric/layout/failure semantics instead of claiming
C throughput parity; further layout-specialized dispatch remains a possible
optimization. The 2.6–7.6× numeric and 1.35–1.92× luminance reference gaps are
explicit limitations of these workloads. There is no new 60-fps, SIMD, zero-GC,
full-frame-RSS or transparency-aware color claim.

## Reproduction

```sh
bash tools/test-compiler-matrix.sh
# Repeat per supported compiler:
DC=dmd-2.111.0 bash tools/verify-api-probes.sh
dub run --root=tests/convolution --compiler=dmd-2.111.0 --build=debug --force
dub run --root=tests/convolution --compiler=dmd-2.111.0 --build=optimized-checks --force
python3 tools/verify-convolution.py tests/convolution/imagery-convolution-consumer
DC=dmd-2.111.0 bash tools/verify-convolution-archive.sh debug
DC=ldc-1.43.0 bash tools/verify-convolution-archive.sh release
DC=dmd-2.111.0 bash tools/build-docs.sh
python3 tools/verify-doc-examples.py docs/how-to/convolution.md --compiler=ldc-1.43.0
dub run --root=tests/convolution --compiler=ldc-1.43.0 --build=release --force
python3 tools/benchmark-convolution.py tests/convolution/imagery-convolution-consumer \
  --output /tmp/convolution-measurement.json
```

Install the pinned test-only requirements before the numerical controls. For
same-core measurements, run the final Python driver under the recorded CPU
affinity; it passes that affinity to the D child. A source-archive check must run
after committing the tested sources, because it deliberately archives `HEAD`.
