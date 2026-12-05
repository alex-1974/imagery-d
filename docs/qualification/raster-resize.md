# Raster resize, thumbnail and overview qualification

2026-12-05; numerical implementation and benchmark controls at
[`aad2286`](https://github.com/alex-1974/imagery-d/commit/aad2286), with the archive
link correction at `0627bc4` and overview snapshot fix
[`5263519`](https://github.com/alex-1974/imagery-d/commit/5263519). These are develop additions after v0.5.0, resolving
#239 under #237. This is not a release or a new frame-rate claim.

## Contracts and independent controls

[ADR 0032](../adr/0032-raster-resize-thumbnails-overviews.md) records the admitted
geometry, filter/border, numerical/color/alpha, validity, ownership, failure,
payload and cancellation contracts before implementation. The
[consumer guide](../how-to/resizing.md) and Ddoc contain executable UFCS examples.
The new module is opt-in; existing root exports and the raw zero-scratch nearest
entry point remain compatible.

`tools/verify-resize-reference.py` constructs direct Cartesian 2-D sums, using
Python Fraction for nearest/area/unwidened linear weights and independently
stated cubic/sinc and sRGB equations. It does not import the production plan,
row cache or color implementation. Fixed-seed cases cover all four sample types,
five filters, AA on/off, reduction/enlargement, anisotropic/odd ratios, impulses,
checkerboards, constants, declared color/association modes, hidden RGB at zero
alpha, source ROI, layouts, exclusion, strict availability and clipping.

The second implementation is Pillow **12.3.0**, pinned with NumPy 2.4.6 in
`tests/resize/requirements.txt`. Only scalar **F mode** with matching widened
reconstruction and edge truncation is compared directly. Pillow rounds its
intermediate to float32; imagery uses double and quantizes once at publication.
Pillow integer BOX/resample modes have different geometry/quantization contracts
and are not claimed bit-equivalent.

The final report contains 1,027 cases, 44,011 output sample comparisons and 80
expected errors. Double absolute error is at most 3.109e-15; Pillow-F maximum
absolute difference is 1.193e-7. Six integer cases differ by one output quantum,
only at independently checked half-boundaries within 1e-8 of a half integer.
Other integer results are exact. Partition/layout equality is exact within the
implementation, rather than relaxed by this cross-implementation tolerance.

The originally requested same-extent RGBA8 area case gives identical left/right
pixels:

| White center alpha; opaque black endpoints | Left | Right |
| --- | --- | --- |
| 255 | (156,156,156,255) | (156,156,156,255) |
| 128 | (124,124,124,213) | (124,124,124,213) |

A 64×64 unit checkerboard reduced to 9×7 additionally compares reconstruction
against the exact cell-area mean; the raw report records RMSE for every filter.
This tests antialias quality separately from timing. No natural-image subjective
quality ranking is inferred from that fixture.

## Consumer, ownership and safety coverage

`tests/resize/source/app.d` imports the public library as an ordinary no-io DUB
dependency. It exercises u8/u16/f32/f64, all filters, nonzero ROIs, planar and
interleaved padded storage, negative x/y strides, prepared/full/row/single-pixel
output partitions and exact grid equality. Thumbnail tests cover all anchors,
contain/pad/cover metadata, rejected upscaling, background canonicalization and
cover pixels against the corresponding full-grid crop. Overview outputs are
compared to independent direct-from-original calls, rather than chained through
quantized levels.

Failure tests cover `.init` plans, preserved plans/geometry on failure, exact
plan/result/work caps, already retained workspace capacity during nearest calls,
cancellation/query exceptions, numeric NaN and signed-zero raw copy, nonfinite
weighted samples, missing/empty support, unavailable zero-weight taps, rejected
signed-kernel exclusion, double extremes and balanced huge signed values.
Owners survive result/source release and copies/moves. Overview checks cover
aggregate admission before callbacks, frozen grid metadata, rejecting/throwing
sinks, delivered counts, mid-sequence cancellation and retained prefix lifetime.

Strict DIP1000 positive probes instantiate ordinary and UFCS forms for all four
types, including prepared resize, thumbnail and retained overview sinks.
Negative probes reject workspace copies and injected plan storage. Production
adds no `@trusted` block, owning composite Result or global compiler preview.
It reuses the already audited typed `rasterSuccess` and raster-d allocation,
views, owners and synchronous scoped affine-plane borrows.

The filtered `git archive` consumer lives outside the repository and depends on
the actual shipped manifest, including both new source modules. Its source is
copied from the consumer controls, while the package's tests/experiments are
confirmed absent. This validates shipping/lifetimes; the separate Python oracle
provides independent numerical evidence.

The qualified mosaic's shared exact axis helpers were factored without changing
formulas. Its independent reference still covers 19 rational/linear-sRGB cases,
14,950 pixels, exact partition/layout equality and 20 failure/ownership checks;
maximum byte difference remains one, restricted to quantizer half-boundaries.

## Snapshot/admission regression

Final review found that the original overview implementation admitted the
caller grid list, queried cancellation, then copied that list. A cancellation
query could change two 1×1 grids into two 2×1 grids: each new level fit a
three-byte per-call result cap, while their aggregate exceeded the admitted
budget. The list is now copied before any user callback, and both admission and
delivery use that immutable snapshot.

The permanent consumer control mutates the original list from the first
cancellation query and requires both delivered levels to retain the original
1×1 grid. It fails against the actual filtered archive at `45a74b2` with
`Cancellation changed frozen overview grid` and passes with `5263519`, including
baseline DMD debug and latest LDC release archive consumers. Six-compiler
unit/API/consumer/reference qualification was repeated after this correction.
No sampling coefficient, filtering or benchmark path changed.

## Reproduction

Run from the checkout with the declared dependencies and compiler wrappers:

```sh
bash tools/test-compiler-matrix.sh
# For each of dmd-2.111.0, dmd-2.112.1, dmd-2.113.0,
# ldc-1.41.0, ldc-1.42.0 and ldc-1.43.0:
DC=dmd-2.111.0 bash tools/verify-api-probes.sh
dub-dlang-baseline run --root=tests/resize --compiler=dmd-2.111.0 --build=debug
dub-dlang-baseline run --root=tests/resize --compiler=dmd-2.111.0 --build=optimized-checks
python3 tools/verify-resize-reference.py tests/resize/imagery-resize-consumer
DC=dmd-2.111.0 bash tools/verify-resize-archive.sh debug
DC=ldc-1.43.0 bash tools/verify-resize-archive.sh release
DC=dmd-2.111.0 bash tools/build-docs.sh
python3 tools/verify-doc-examples.py docs/how-to/resizing.md --compiler=dmd-2.111.0
python3 tools/check-release-package.py
dub-dlang-baseline build --root=tests/feature_program --compiler=ldc-1.43.0 --build=release
python3 tools/verify-mosaic.py tests/feature_program/feature-program-oracle
```

For benchmark/reference JSON:

```sh
python3 -m pip install -r tests/resize/requirements.txt
dub-dlang-baseline run --root=tests/resize --compiler=ldc-1.43.0 --build=release
python3 tools/verify-resize-reference.py tests/resize/imagery-resize-consumer --report /tmp/resize-reference.json
python3 tools/benchmark-resize.py tests/resize/imagery-resize-consumer --output /tmp/resize-benchmark.json
```

## Limits

The row ring bounds active scratch without a full-frame intermediate; its size
still grows with reconstruction support and requested target width. Admission
can reject extreme reductions or cover grids. Full-source stability, synchronous
callbacks and raster-d's non-atomic same-thread owner contract remain caller
obligations. Partial overview delivery is explicit and cannot roll back consumer
state. There is no output validity mask, NoData fill, arbitrary border mode,
CRS warp, image catalog, scheduler, exact retained accounting or new 60-fps claim.
These are boundaries of this feature, not claims that separate issues are done.

## Final gate receipt

- Twelve root unit cells: six declared compilers × no-io/default; 46/47 modules
  per configuration passed on the final production source.
- Six strict DIP1000 API/negative suites passed; twelve resize consumer cells
  (debug and optimized with checks) passed. Every optimized compiler executable
  also passed the full 1,027-case reference suite with identical reported bounds.
- DMD 2.111 debug and LDC 1.43 release actual-source-archive consumers passed.
- DMD 2.111 rendered Ddoc passed: 1,430 declarations, including 80 in the new
  module, zero missing-contract/page failures. The new guide compiled and ran
  outside the checkout. Package/archive metadata and local link checks passed.
- The existing independent mosaic oracle passed after shared-helper extraction.
- Hosted exact-head PR and develop push results are recorded in the integrating
  pull request, after this local receipt. No main/tag/publication change belongs
  to these gates.

## Performance and payload

Release build, LDC 1.43.0, portable target, Intel Core i7-9750H @ 2.60 GHz.
`tools/benchmark-resize.py` includes owned result allocation, filtering and final
conversion. The prepared timing excludes plan creation, fixture setup and JSON;
three warmups precede seven measured prepared rounds. One-shot uses two warmups
and five measured rounds. Raw inputs/results, checksums and environment are in
[the benchmark JSON](../benchmarks/resize-2026-12-05.json); independent quality
metrics are in [the reference JSON](../benchmarks/resize-reference-2026-12-05.json).

| Lanczos3 AA workload | Prepared median ms | One-shot ms | Output MPix/s | Peak active payload bytes* |
| --- | ---: | ---: | ---: | ---: |
| scalar-f32-down: 1024×768 → 256×192 | 33.0923 | 33.3151 | 1.485 | 484,952 |
| scalar-f32-up: 256×192 → 768×576 | 28.5060 | 28.8923 | 15.518 | 2,009,232 |
| numeric-rgba8-down: 1024×768 → 256×192 | 105.0331 | 104.6854 | 0.468 | 657,008 |
| srgb-rgba8-down: 1024×768 → 256×192 | 104.6894 | 105.2517 | 0.470 | 657,008 |

*Conservative maximum of twice-plan construction payload versus live plan +
workspace + new result pixels, for a fresh call at these dimensions. Source
pixels, scalar metadata, GC/allocator overhead and unreachable blocks awaiting
collection are excluded. This is a reachable logical-payload bound, not peak
RSS. Prepared scratch is 113,864 / 93,760 / 285,920 / 285,920 bytes respectively;
plan payload is 174,480 / 146,000 / 174,480 / 174,480 bytes. Steady prepared calls
allocate 50 GC bytes per scalar round and 146 per four-plane round, plus the
separate malloc-owned result pixels recorded in JSON. Reusing the same grid
avoids new coefficients/scratch; it does not promise a measurable latency win
for every workload or eliminate result allocation.

Pillow 12.3.0's aligned scalar F-mode medians are 3.7974 ms down and 2.5746 ms up.
The imagery/Pillow ratios are **8.71× and 11.07×**. Both allocate owned outputs,
use the same grids, widened Lanczos3 support and truncated/normalized borders.
The same fixture, process timing convention and ordinary CPU target are used;
Pillow's float32 intermediate differs from imagery's double intermediate and
finite-sample/validity admission. The numerical comparison quantifies that
precision difference. Integer Pillow and encoded RGBA timings are deliberately
not substituted for a linear-premultiplied/single-quantization contract.

The gap was investigated during implementation: plan preparation is under a
millisecond on these grids, so caching it cannot explain/remove the filtering
cost. Scalar loops traverse checked coefficient/availability arrays and gather
arbitrary strided sample planes; the bounded row ring saves a full-frame
intermediate. The implementation uses raster-d's once-validated scoped plane
borrow and ordinary double dot products for bounded unsigned/float32/color
samples. Scaled, constant-preserving accumulation remains for raw double
extremes. Those choices pass the same independent controls. Further vectorized,
full-support or layout-specialized loops are tracked in [#264](https://github.com/alex-1974/imagery-d/issues/264); this
receipt accepts the bounded generic implementation as the functional baseline,
not as throughput parity with Pillow. No claim is made that the precision or
ownership differences alone quantitatively explain the remaining ratio.

For quality, 64×64→9×7 checkerboard RMSE versus exact area is 0.501863 for nearest,
0.002490 for antialiased bilinear, 0.002405 for bicubic and 0.002361 for Lanczos3.
Area is the reference (zero error). This is a reproducible aliasing control,
not a universal quality metric. No 60-fps, RSS, photographic-quality or latency
service guarantee follows from these measurements.
