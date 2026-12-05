# ADR 0029 — Read-only image ranges and explicit spatial composition

Date: 2026-12-05

Status: accepted for #251/#252; custom lazy image pipeline deferred in #253.

## Consumer problem and baseline

D consumers can already call many free functions through UFCS and traverse
graph/worker array slices with Phobos. That does not make an image owner or
Source an InputRange, nor turn a status-returning blur into a lazy image value.
Neighborhood algorithms require 2D coordinates, halos and appropriate access;
single-pass iteration alone cannot express those requirements.

## Decision

1. Keep the existing eager scalar/raster/workspace interfaces. Publish their
   [calling-form matrix](../public-calling-forms.md) and qualify representative
   root/direct-import UFCS, templates, qualifiers and lifetime boundaries.
   Stateful searches/workspaces stay ordinary members. Callback-first tile
   traversal is an intentional exception to image-first parameter order.
2. Admit opt-in `imagery.ranges`: read-only sample, row and rectangular tile
   ranges for one explicitly selected raw channel. The three types model sized
   random-access ranges. Coordinates remain source-view-relative, with the
   original ROI retained after cursor changes/slicing. Rows/tiles yield sample
   ranges describing their own rectangles. No RGB/alpha/validity is inferred.
3. Make lifetime a semantic template policy. Borrowed ranges exist only in
   synchronous `withImage*` callbacks; saves and nested elements share that
   borrow. Strict DIP1000 controls reject escapes. Retained variants keep a
   raster-d lease and can outlive the original variable. Copies retain existing
   backing without copying pixels; they grant neither exclusivity nor atomic
   ownership. No raw pointer, descriptor construction or new trusted boundary
   is introduced in the adapters.
4. Retained setup returns `Result!(void,ImageRangeError)` and replaces a `ref`
   traversal only on success. This is a deliberate setup boundary, rather than
   another owning Result payload: it preserves existing output on invalid
   input and avoids expanding the known Result/SumType owner-construction and
   projection workarounds. The range itself is an independently retained value.
5. Reuse Phobos map/filter/fold for pointwise and reduction composition.
   `tryCopyImageSamples` accepts finite matching-type InputRanges into explicit
   caller storage. Known insufficient size fails before writes; unknown-length
   input can leave a bounded written prefix. Traversal exceptions propagate.
   Spatial filters keep explicit geometry and dense/prepared inputs.
6. Defer a general lazy spatial/image pipeline. No new scheduler, universal DAG,
   writable range or general owning-Result combinator is admitted. A future
   proposal must demonstrate benefit over existing prepared Engine/row kernels
   on a concrete workload, with explicit caching, errors, budgets and lifetimes.

The traversal implementation uses checked raster-d accessors. It adds semantic
iteration over existing storage, not another raster owner or execution layout.
Prepared plane loops remain the preferred hot path. Generic storage improvements
would require an independently justified raster-d change.

## Alternatives and measured evidence

The [retained JSON receipt](https://github.com/alex-1974/imagery-d/blob/ef59be13ea66a1d346976810dcae3ab040c64385/docs/benchmarks/image-ranges-2026-12-05.json) includes
source SHA-256 values, build/run commands, compiler/LLVM/DUB identity, CPU model
and affinity, raw rotated-order rounds, minima/medians/maxima, allocation counts
and numerical checks. The [runner](https://github.com/alex-1974/imagery-d/blob/ef59be13ea66a1d346976810dcae3ab040c64385/tools/benchmark-image-ranges.py) and
[consumer/prototypes](https://github.com/alex-1974/imagery-d/blob/ef59be13ea66a1d346976810dcae3ab040c64385/tests/ranges/source/bench.d) reproduce it.
These links pin the measured candidate; benchmark evidence and test sources are
intentionally excluded from consumer source archives.

On the recorded LDC 1.43.0 / i7-9750H / CPU-0 host, five warmups and 21 measured
rounds compare Gaussian sigma=1 -> normalized tone -> fixed 2x scalar area
reduction. The bounded reducer is checked against public `resampleFeatureSource`
outside timing; it is not the general resize feature in #239. All four outputs
match exactly in this run, with an independent public-area gate of 1e-6.

| Variant | 256×192 median ms | 512×384 median ms | Active payload at 512×384 |
| --- | ---: | ---: | ---: |
| Explicit eager stages | 0.9391 | 4.1262 | 2,555,932 bytes |
| Checked eager stage helper | 0.9149 | 3.9951 | 2,555,932 bytes |
| Phobos pointwise laziness after eager blur | 0.9364 | 4.2012 | 1,769,500 bytes |
| Uncached per-sample spatial laziness | 2.1943 | 9.0291 | 196,636 bytes |

The helper variant has no demonstrated semantic or architectural advantage; the
small timing difference is not a general speedup claim. Pointwise laziness saves
one full tone buffer. The uncached spatial prototype saves more intermediates
but recomputes horizontal stencils and costs about 2.2 times the eager path on
this workload. More capable bounded/tile caching could change that tradeoff;
this experiment does not reject all possible lazy implementations.

The memory column is active logical pixel/scratch payload, excluding common
input, harness comparison buffers and allocator/GC metadata, not RSS. Eager
Gaussian's existing kernel/temporary allocations remain: 790,560 measured GC
bytes per 512×384 call for the first three variants; the uncached prototype
allocates zero during evaluation. This does not change Gaussian's public
allocation contract or claim that all retained memory is observable (#74).

For a 512² interleaved channel with negative sample stride, exact sum controls
give 0.2660 ms for prepared plane access, 0.9497 ms for borrowed traversal,
1.4684 ms for retained traversal and 1.3157 ms for explicit validity zip/filter.
All four traversals allocate zero GC bytes during evaluation. The masked result
has its own exact reference. These are convenience-versus-prepared-access costs,
not evidence of a universal speed or frame-rate target.

## Correctness, lifetime and failure gates

- The external debug and optimized-with-assertions consumers check four types and eight padded/planar/
  interleaved/signed-stride combinations, cursor/save/slice laws, ROI coordinates,
  row/tile coverage, empty/invalid requests, retained survival, nonfinite raw
  values, one-pass input and ordinary/UFCS output parity.
- Compile-positive tests protect supported range categories, attributes and
  owned returns. Compile-negative controls reject escaped samples, rows and
  tiles (including an array-container escape), unsupported lazy spatial input
  and accidental status chaining.
- UFCS probes exposed two existing integration gaps: Luminance Stretch's local
  scoped static view bundle could not be sliced in strict DIP1000 consumers;
  owned exposure/curves omitted the existing typed Result constructor. The fixes
  preserve mathematical behavior and reuse existing safe boundaries.
- DMD's separately compiled dependency-template emission can also be exposed by
  instantiating retained ushort traits inside a documented unittest without
  exercising the dependency's implementation. Type/category checks live in
  compile probes and actual four-type behavior lives in the external consumer;
  documented examples use float. No dependency/cache sources are patched.
- Callback exceptions and external callback effects stay explicit. Retained
  failed setup preserves the prior cursor; unknown-length collection failures
  can leave a prefix. A new pipeline may not hide these distinctions.

This is author-run technical qualification. It does not complete the independent
readability review #220, real Dunia acceptance #187 or upstream Result fixes.

## Revisit condition

Reconsider custom lazy spatial composition when a repeatable consumer workload
shows that explicit stages plus prepared execution and Phobos adapters cannot
meet a stated memory/latency target. Compare with the preserved eager baseline,
and record an ownership/error/budget contract before admitting another API.
