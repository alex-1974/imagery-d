# Cost of returning `Result` from the image operations

Date: 2026-11-29. Context: [ADR 0028](../adr/0028-unified-error-reporting.md).

## Question

The operations in `imagery.analysis.primitives` changed from `void` or
`ParallelRowsResult` to `Result!(void, ImageOpError)`. Does the new return type
slow them down?

## Method

The same program called six operations on a random float or byte plane. It was
built twice with LDC 1.41.0 (`-O3 -release`): once against the 0.4.0 sources
and once against the changed sources. It reports the median of 101 runs (15 at
1024 by 1024), in microseconds, and ran twice per build.

## Result

At 64 by 64, 256 by 256 and 1024 by 1024 the new build is not slower in any
operation beyond the spread between two runs of the same build. Examples at
1024 by 1024, second run: `gaussianBlur` 22.3 ms before and 19.6 ms after,
`sobel` 9.5 and 6.2 ms, `canny` 26.5 and 23.9 ms, `dilate` 11.6 and 11.7 ms.

## Limits

The machine was a shared cloud container. Two runs of the same build differed by
up to 40 percent in single entries (`sobel` at 1024 by 1024: 6.5 and 9.5 ms in
the old build). The test shows that no large slowdown exists. It cannot show a
difference of a few percent. The row and pixel kernels were not touched, so none
is expected. Repeat it with the project's benchmark protocol (`benchmark/`) on
the reference machine before the 0.5.0 release.
