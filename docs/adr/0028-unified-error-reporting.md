# ADR 0028: one way to report errors

Date: 2026-11-29

Status: proposed (revised: use `Result` from error-d)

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

Use `Result!(T, E)` from error-d for every function that can fail on input. The
sibling library color-d already does this (`color.result`). The imagery-d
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

### 2. What replaces the numbering problem

`Result` has three states: empty, success, failure. Empty is "nothing was
attempted". Success is "no error". So `notAttempted` and `none` are no longer
members of `E`; `E` lists only the reasons for failure. The three numbering
schemes disappear with the sentinels. Until then, existing enums keep their
members, and no new enum may start with `none = 0`.

### 3. Which functions change

| Today | Becomes |
| --- | --- |
| `…Error tryX(…, out T value)` | `Result!(T, …Error)` |
| `…Error tryX(…)` writing to a buffer | `Result!(void, …Error)` |
| `…Result` structs with `status` and `ok` (for example `RgbMaterializationResult`) | `Result!(T, …Error)` |
| `bool tryX(…)` with several failure reasons (`tryRgbPercentile`, `tryRgbCumulativeCounts`, `tryRgbPercentileStretchLut`, `tryRgbEqualizationLut`, `tryRgbHistogramMatchingLut`, `tryExposure`, `tryRegionQuality`) | `Result!(T, …Error)` |
| `bool tryQualityWeights`, `bool tryCopyTo` (one failure reason) | stay `bool` |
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

## Migration

Return types are not overloadable, so a changed function either breaks its
callers or needs a new name.

| Release | Change | Breaks callers? |
| --- | --- | --- |
| 0.5.0 | Add `ImageOpError`. Change the silent `void` operators to return `Result!(void, ImageOpError)`. Add `tryConnectedComponents`. Deprecate `connectedComponents`. Document the rule in `ARCHITECTURE.md` and `error-model.md`. | Only code that takes the address of an operator. |
| 1.0.0 | Change the `try…` functions and `…Result` structs in the table above to `Result`. Remove the deprecated functions and the `notAttempted`/`none` members. | Yes. Callers compare `result.hasError` and `result.error()` instead of an enum value. |

## Tests

* One test per silent operator that passes a bad size and expects `invalidSize`, and
  one that passes a short output and expects `outputTooShort`. Today no test
  covers this.
* `cannyPreview` with a negative threshold reports `invalidParameter`, not
  `callbackFailed`.
* A default-constructed result of each public alias is `isEmpty`.
* `connectedComponents` and `tryConnectedComponents` agree on valid input.

## Open questions

* One shared `ImageOpError`, or one enum per module? One enum is simpler for callers.
  Separate enums let a module add members without affecting the others.
* Convert the `try…` functions at 1.0.0 (one breaking release), or earlier under new
  names such as `tryXResult`, which leaves two names for one operation?
* Does imagery-d re-export `Result` (as `color.result` does), so that a consumer
  imports one module?
