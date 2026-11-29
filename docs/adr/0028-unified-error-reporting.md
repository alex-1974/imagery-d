# ADR 0028: one way to report errors

Date: 2026-11-29

Status: proposed (for decision before 1.0)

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

### 1. One rule for choosing a style

| Situation | Style |
| --- | --- |
| A computation that reads your input and writes your output buffers | Return a status enum. |
| A computation that produces data and may fail | Return a `…Result` struct with `status` and `ok`. |
| Setup of an object (`prepare`, `reserve`, `validate`) | Throw an `Exception`. A failure here is a programming error, and the old state stays intact. |
| A question with one possible answer (`valid`, `usable`, `exhausted`, `contains`) | Return `bool`. |
| A lookup that can miss (`tryRegion`, `tryResolveLabel`) | Return `bool` and an `out` value. |

A `bool try…` function that can fail for more than one reason becomes a status
enum. Candidates: `tryRgbCumulativeCounts`, `tryRgbPercentile`,
`tryRgbPercentileStretchLut`, `tryRgbEqualizationLut`, `tryRgbHistogramMatchingLut`
(the module already has `RgbHistogramError`), `tryExposure`, `tryRegionQuality`.
`tryQualityWeights` and `tryCopyTo` have one failure mode and may stay `bool`.

### 2. One numbering

Every status enum starts with `notAttempted = 0` and `none = 1`. Other states
follow. `notPrepared` moves behind `none`. A compile-time test checks it for
every enum whose name ends in `Error`.

### 3. A shared error type for the image operators

The `void` operators in `primitives.d` and their parallel forms return a new
`ImageOpError`:

```d
enum ImageOpError : ubyte
{
    notAttempted, none,
    invalidSize,      // zero size, or width * height does not match the array
    outputTooShort,   // an output array is shorter than required
    invalidParameter, // a radius, sigma, threshold or seed outside its range
    callbackFailed,   // only where a user callback failed
}
```

Changing `void` to a return type does not break existing calls, because D allows a
call statement to ignore a result. It does break function pointers and delegates
to these operators, which is why it belongs before 1.0. The `*Parallel` functions
map raster-d's `completed` to `none` and `callbackFailed` to `callbackFailed`.
They check their input first and report `invalidSize` or `invalidParameter`
themselves. If raster-d later adds a separate member for invalid arguments, the
mapping becomes trivial.

### 4. `connectedComponents`

A count cannot say "failed". Add `tryConnectedComponents(…, out size_t count)`
returning `ImageOpError`. Keep `connectedComponents` for one release, mark it
`deprecated`, and document that `0` means "none found or invalid input".

## Migration

| Release | Change | Breaks callers? |
| --- | --- | --- |
| 0.5.0 | Add `ImageOpError`. Change the `void` operators to return it. Add `tryConnectedComponents`. Deprecate `connectedComponents`. Add the `bool` to enum conversions as new `try…` overloads, if the old name must stay. Document the rule in `ARCHITECTURE.md` and `error-model.md`. | Only code that takes the address of an operator. |
| 1.0.0 | Renumber the 8 enums that start with `none` or `notPrepared`. Remove the deprecated functions. | Code that stores or compares raw enum values. |

## Tests

* A `static foreach` over all `…Error` enums asserts `member[0] == notAttempted` and
  `member[1] == none`.
* One test per `void` operator that passes a bad size and expects `invalidSize`, and
  one that passes a short output and expects `outputTooShort`. They replace the
  current silent behavior, which no test covers.
* A test that `cannyPreview` with a negative threshold reports `invalidParameter`,
  not `callbackFailed`.

## Open questions

* Is `ImageOpError` one shared enum, or should each module keep its own, as the
  other modules do? One shared enum is simpler for callers. Separate enums let a
  module add its own members without affecting the others.
* Does raster-d change `ParallelRowsResult`, or does imagery-d map it?
* Is 1.0 the right time for the renumbering, or should it happen in 0.5.0 while
  there are few external consumers?
