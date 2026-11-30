# ADR 0028: one way to report errors

Date: 2026-11-29

Status: accepted in principle (use `Result` from error-d at the public boundary; all changes before 1.0.0)

## Problem

A caller cannot predict how a function reports a failure. The public API uses
six styles, and the status enums disagree on what the value `0` means.

| Style | Examples | What the caller sees on bad input |
| --- | --- | --- |
| Status enum returned (`try…`) | `tryLevelsOwned`, `tryColorSlic` | A named reason. |
| `bool try…` | `tryRgbPercentile`, `tryQualityWeights` | `false`, no reason. |
| `void`, silent | `sobel`, `gaussianBlur`, `dilate`, `floodFill`, `watershed` | Nothing. The output stays as it was. |
| Count | `connectedComponents` | `0`, the same value as "no regions found". |
| `ParallelRowsResult` (raster-d) | `cannyParallel`, `sobelParallel` | `callbackFailed`, also for invalid input. |
| Thrown `Exception` | `prepare`, `run`, `validate`, `labelComponents` | An exception. |

Checked on the current code:

* `sobel(src, 3, 3, gx, gy)` with two-element output arrays returns normally and leaves
  the arrays unchanged. `gaussianBlur` with `width * height != src.length` does the same.
* `connectedComponents` returns `0` for an empty mask and for a mask of the wrong size.
* `cannyPreview` returns `callbackFailed` for a negative threshold and for a wrong size.
  No callback was involved.

The 21 status enums use three numbering schemes for their first members:

| Scheme | Enums |
| --- | --- |
| `notAttempted = 0`, `none = 1` (13) | `ColorSlicError`, `ComponentError`, `FeatureWorkerError`, `RegionGraphError`, `RgbHistogramError`, `TileMosaicError`, `MosaicError`, `OverlapBlendError`, `ValidityPolicyError`, `LevelsError`, `LuminanceStretchError`, `OverviewSelectionError`, `SourceQualityError` |
| `none = 0` (6) | `RasterAdapterError`, `SourceOverError`, `BrightnessContrastError`, `ExposureCurvesError`, `ImageMaterializationError`, `RasterMaterializationError` |
| `notPrepared = 0`, `none = 1` (2) | `CannyWorkerError`, `PathSearchError` |

With `none = 0`, a forgotten or skipped call looks like success. With
`notAttempted = 0` it does not. The first scheme is the safer one, and 13 of 21
enums already use it.

## Decision

Use `Result!(T, E)` from error-d for the public functions that can fail on
input, and only there. Hot paths stay free of it (decision 5). The sibling library
color-d already uses `Result` at its boundary (`color.result`). The imagery-d
enums stay as the error domain `E`; they stop doubling as the carrier.

A probe on LDC 1.41 confirmed what this needs. `Result!(void, E)` works in a
`@safe nothrow @nogc pure` function and takes two bytes. `Result!(size_t, E)` takes
sixteen. A default-constructed `Result` is empty, never success. Calling a
function and discarding its `Result` does not compile (`@mustuse`).

### 1. One rule for choosing a style

| Situation | Style |
| --- | --- |
| A computation that writes your output buffers | `Result!(void, E)` |
| A computation that returns data and may fail | `Result!(T, E)` |
| Setup of an object (`prepare`, `reserve`, `validate`) | Throw an `Exception`. A failure here is a programming error, and the old state stays intact. |
| A question with one answer (`valid`, `usable`, `exhausted`, `contains`) | `bool` |
| A lookup that can miss (`tryRegion`, `tryResolveLabel`) | `bool` with an `out` value, or `Result!(T, E)` when the reason matters |

### 1a. One error enum per error domain

`Result!(T, E)` is the one carrier. The enum `E` follows the kind of failure,
not the module: a module boundary alone does not justify a new enum.

* **`ImageOpError` is shared by the image primitives.** Filters, edge detection,
  morphology and simple segmentation fail for the same four reasons: invalid size,
  output too short, invalid parameter, execution failure. Separate enums would
  repeat these reasons and make it harder to combine operations, because a
  pipeline of three operations would have three error types to unify.
* **Independent error domains keep their own enum.** Region graphs, mosaics and
  materialization need to tell the caller more: which budget was exceeded, that a
  run was cancelled, which source failed. These reasons belong to the domain and
  stay out of `ImageOpError`.
* **`ImageOpError` does not grow into the error list of the library.** A new member
  needs a reason that every primitive can meet. A reason that only one domain can
  meet goes into that domain's enum.

### 2. What replaces the numbering problem

`Result` has three states: empty, success, failure. Empty is "nothing was
attempted". Success is "no error". So `notAttempted` and `none` are no longer
members of `E`; `E` lists only the reasons for failure. The three numbering
schemes disappear with the sentinels. In 0.5.0 every imagery-d status enum lost
`notAttempted`, `none` and the `notPrepared = 0` start, so the first member of
each enum is now a real failure reason. `MosaicTileStatus.notAttempted` stays:
it is the value a user-supplied tile reader returns, not an error enum, and its
default must never read as `ready`. `ImageOpenResult` keeps imageio-d's
`TiffDecodeError`, which this library does not own.

### 3. Which functions change

| Today | Becomes |
| --- | --- |
| `…Error tryX(…, out T value)` | `Result!(T, …Error)` |
| `…Error tryX(…)` writing to a buffer | `Result!(void, …Error)` |
| `…Result` structs with `status` and `ok` (for example `RgbMaterializationResult`) | `Result!(T, …Error)` |
| `bool tryX(…)` with several failure reasons (`tryRgbPercentile`, `tryRgbCumulativeCounts`, `tryRgbPercentileStretchLut`, `tryRgbEqualizationLut`, `tryRgbHistogramMatchingLut`, `tryRegionQuality`) | `Result!(T, …Error)` |
| `bool tryQualityWeights`, `bool tryCopyTo` (one failure reason) | stay `bool` |
| `bool tryExposure` (one value per call, runs once per sample) | stays `bool`: a hot path |
| silent `void` operators in `primitives.d` | `Result!(void, ImageOpError)` |
| `connectedComponents` (count) | `Result!(size_t, ImageOpError)` as `tryConnectedComponents`; the old name is deprecated |
| `*Parallel` functions returning `ParallelRowsResult` | `Result!(void, ImageOpError)` |

The silent operators need one new shared enum, because they have no error type
today:

```d
enum ImageOpError : ubyte
{
    invalidSize,      // zero size, or width * height does not match the array
    outputTooShort,   // an output array is shorter than required
    invalidParameter, // a radius, sigma, threshold or seed outside its range
    executionFailed,  // a worker thread could not run or finish
}
```

The `*Parallel` functions already check their input before they call raster-d.
They report `invalidSize` or `invalidParameter` themselves. The row callbacks
in `primitives.d` always return `true`, so there raster-d's `callbackFailed` can
only mean that a thread failed. It maps to `executionFailed`. This needs no
change in raster-d. Two places differ: the callbacks in `luminance_stretch.d`
can return `false` and already report through `LuminanceStretchError`, and a
callback that a caller passes to `parallelTiles` may return `false`. In both
cases `callbackFailed` keeps its meaning and also maps to `executionFailed`.

### 4. Dependency

imagery-d declares `dependency "error-d" version="~>0.4.1"`. color-d already
requires it, so consumers of imagery-d already build it. error-d is not in the DUB
registry; consumers who use dub need it as a path or git dependency, as for
color-d today.

`imagery.result` re-exports `Result`, as `color.result` does, so a consumer imports
one module (`import imagery;` is enough).

### 5. Hot paths do not use `Result`

`Result` belongs on functions that a caller invokes once per image, tile or
operation. Per-row, per-tile and per-pixel code does not return it. That covers
the row kernels, window kernels, the callbacks passed to `parallelRows`, and
small helpers such as `valid`, `validWindow`, `tryOffset` and `isUsable`. They
keep `bool`, a plain enum or no failure path at all. A public function checks its
input once, runs the kernels, and builds the `Result` at the end.

A micro-benchmark (LDC 1.41, `-O3 -release`, 400 million non-inlined calls)
shows why the rule is worth stating:

| Return type | Time per call |
| --- | --- |
| `bool` | 1.2 ns |
| `Result!(size_t, E)` | 1.3 to 1.8 ns |
| `Result!(void, E)` | 7.9 to 8.2 ns |

`Result!(void, E)` costs about 7 ns more than `bool`. For a call that processes
an image this is invisible. In a per-row loop over a large raster it adds up, and
in a per-pixel loop it dominates. The numbers come from a loop that calls a
trivial function, so they bound the cost of the call itself and say nothing
about a real kernel. Before the change, measure the public entry points with the
existing benchmarks (`benchmark/`) and keep the result in `docs/performance/`.

Which function counts as hot is decided during the change, one module at a time.
A function that is called from a loop inside another imagery-d function is hot.
A function that only a consumer calls is public.

## Progress

Done in the 0.5.0 work: `imagery.result` (`ImageOpError`, `ImageOpResult`,
`ImageOpValue`), the error-d dependency, and every operation in
`imagery.analysis.primitives`, including the `*Parallel` forms and
`tryConnectedComponents`. A first measurement is in
[docs/performance/result-boundary-2026-11-29.md](../performance/result-boundary-2026-11-29.md).
The `bool try…` functions with several failure reasons are converted:
`tryRgbCumulativeCounts`, `tryRgbPercentile`, `tryRgbPercentileStretchLut`,
`tryRgbEqualizationLut` and `tryRgbHistogramMatchingLut` return
`Result!(T, RgbHistogramError)` (new members `invalidHistogram` and
`invalidPercentile`; the derived values belong to the histogram domain, so they
share its enum). `tryRegionQuality` returns
`Result!(RegionQuality, RegionQualityError)`; `noUsableSamples` is a reason a caller
acts on, so it gets its own enum. `tryExposure` stays `bool`: the exposure
functions call it once per sample.
The status enums are converted. Every function that returned a status or filled a
`ref` output now returns `Result`: the pyramid, adapter, presentation (Levels,
exposure curves, brightness/contrast, luminance stretch), compositing,
analysis (paths, regions, components, SLIC, float32 worker, Canny worker, RGB
histogram), materialization, mosaic and overlap-blend modules. The `…Result`
structs became aliases of `Result!(T, E)`; `RgbMaterializationResult!T` now wraps
the payload `RgbMaterialization!T`.

These functions keep `bool` or a plain value because they run once per pixel or
sample: `tryResolveValidity`, `trySourceOver`, `tryBlendSourceOver`,
`tryValidityAwareSourceOver`, `tryCurve`, `tryMapNormalized`, `tryExposure`. The
mosaic sampler (`tap`, `resample`) returns `bool` and writes the reason into a
`ref MosaicError`, so the cached-tap path does not build a `Result`.

## Migration

All of it happens before 1.0.0. In the 0.x series a breaking change is allowed.
Because return types cannot be overloaded, the old signatures are replaced, not
kept next to the new ones.

| Release | Change |
| --- | --- |
| 0.5.0 | Add `ImageOpError` and the `error-d` dependency. Change every public function in the table of decision 3 to return `Result`. Replace `connectedComponents` by `tryConnectedComponents`; keep the old name one release as `deprecated`. Remove the `notAttempted` and `none` members and the three numbering schemes. Document the rule and the hot-path exception in `ARCHITECTURE.md` and `error-model.md`. |
| 0.5.x | Remove the deprecated functions. Measure the public entry points against the 0.4.0 baseline. |

Callers change `status == none` to `result.hasValue` and read the reason with
`result.error()`. The changelog lists every function with its old and new
signature.

## Tests

* One test per silent operator that passes a bad size and expects `invalidSize`, and
  one that passes a short output and expects `outputTooShort`. Today no test
  covers this.
* `cannyPreview` with a negative threshold reports `invalidParameter`, not
  `callbackFailed`.
* A default-constructed result of each public alias is `isEmpty`.
* `connectedComponents` and `tryConnectedComponents` agree on valid input.

## Open questions

* Does `Result!(void, E)` need a cheaper form? The 7 ns suggests the two-byte
  struct is returned through memory. If a benchmark shows a cost at a public entry
  point, `Result!(bool, E)` or a status enum behind a thin wrapper can replace it
  there. A report to error-d is also possible.
