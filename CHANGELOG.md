# Changelog

## [Unreleased]

### Added

- Add `imagery.contours`: ordered mask/label rings and typed scalar isolines,
  immutable geometry, exact cell metrics, explicit closure/topology/availability,
  and optional published geo-d simplification with individual-ring validation.

- Add `imagery.watershed`: marker-controlled typed elevation flooding with
  protected uint IDs, explicit plateau/line policy, separate availability/ridges,
  bounded storage and cooperative cancellation.

- Add `imagery.mask_topology`: typed byte masks with separate availability,
  anisotropic Euclidean distances and exact nearest-seed ties, Guo–Hall thinning,
  component/hole cleanup, marker reconstruction and sparse binary footprints.

- Add `imagery.color_ops`: caller-chosen linear RGB gains/mixing and OKLab
  hue/chroma correction, immutable numeric/3D LUTs and scalar pseudocolor with
  separate validity; alpha and unrelated planes retain their exact storage.
- Add `imagery.transform`: exact image orientations and metadata geometry,
  explicit affine/projective canvases, rotation, target-region rendering and
  bounded reconstruction with shared resize color/alpha policies (#240).

- Add `imagery.threshold`: explicit scalar/range masks with separate validity,
  exact-tie Otsu estimation, adaptive mean/Gaussian/Sauvola masks and threshold
  fields, independent estimation/application membership and bounded scratch (#242).

- Add `imagery.convolution`: prepared direct/separable correlation/convolution,
  explicit anchors, five full-source border modes, coverage/strict availability,
  and Gaussian channel/straight-RGB luminance unsharp for u8/u16/f32/f64 (#241).

- Add `imagery.resize`: reusable nearest/bilinear/area/bicubic/Lanczos3 resizing,
  explicit linear-premultiplied color filtering, bounded reusable row scratch,
  aspect/crop/pad thumbnails and caller-controlled owned overview delivery (#239).

- Add immutable reusable SIFT descriptor snapshots, bounded exact mutual/ratio
  matching and robust positive-scale/translation crop localization. An opt-in
  `opencv` configuration reuses native SIFT; default/no-io keep descriptor import
  and matching without a native dependency. Include executable UFCS examples,
  corpus/reference tooling and an original-retrieval consumer. No semantic,
  arbitrary-transform, universal recovery or 60-fps guarantee is implied.

- Define the raster operator contract matrix and add owned typed/strided Gaussian
  and exact nearest adapters with explicit channels, masks, domains and budgets.
  Qualify a plain blur–Levels–resize consumer without changing existing APIs.

- Show UFCS calling forms in executable Ddoc examples across the public API,
  including explicit outputs, owned results and borrowed/retained image ranges.
- Add opt-in read-only sample, row and tile ranges, with callback-scoped borrows
  or retained raster-d ownership. Support Phobos traversal and finite lazy
  sample input copied into caller storage without implicit pixel conversion.
- Qualify intended UFCS calling forms across root and direct-import families,
  with calling/range documentation and positive/negative lifetime consumers.
  Record the bounded lazy-composition decision and reproducible cost evidence.

### Changed

- Improve general resize throughput with bounded row reuse, consecutive-tap
  channel kernels and direct sRGB8 decoding. Preserve numerical/partition,
  validity and ownership contracts; qualify paired baseline/Pillow controls
  and explicit working-payload changes (#264).

### Fixed

- Keep Luminance Stretch's source-view bundle inside its scoped executor call
  so strict DIP1000 consumers compile. Preserve the existing filtering policy.
- Use the existing typed retained-raster Result constructor for owned exposure
  and curves as well, avoiding unsafe-inference deprecations on newer frontends.

## [0.5.0] - 2026-12-04

### Fixed

- Keep full composite Result copies separate from smaller raster returns to
  avoid stack corruption in the older supported DMD versions. Qualify float
  and byte materialization convenience wrappers explicitly, including owner
  retention after Result destruction.

- Restore the complete Ddoc gate after the Result migration and reattach the
  `RegionQuality` example to its type. Align installation, examples and
  tutorials with the v0.5.0 Result API; link v0.4.0 instructions
  separately.
- Qualify retained-owner Result construction through narrowly typed storage
  bridges. Public operations remain `@safe`; strict API probes reject safety
  deprecations and an upstream canary requires requalification when the bridge
  becomes unnecessary. See [owner storage](docs/result-ownership.md).

- Include DDox styles, scripts and symbol icons in rendered documentation.
  Restore the missing assets on stable and historical Pages and check local
  HTML/CSS resource references before publication.
  ([#230](https://github.com/alex-1974/imagery-d/issues/230))

### Changed

- Group the generated API homepage by module namespace, with jump links to
  each group and the original module descriptions and function links retained.

- **Migration:** the image operations in `imagery.analysis.primitives`
  (filters, gradients, Canny steps, morphology, flood fill, watershed, SLIC,
  normalized difference and their `*Parallel` forms) now return
  `Result!(void, ImageOpError)` from error-d instead of `void` or
  `ParallelRowsResult`. A wrong size, a short output array or a parameter out of
  range, or one that is not a finite number, is reported before anything is
  written, so the output stays unchanged; before, nothing was reported. Only
  `executionFailed`, from a `*Parallel` function whose worker thread fails, can
  leave the output partly written. Check `result.hasValue`, or read the reason with `result.error()`.
  `imagery` re-exports `ImageOpError`, `ImageOpResult` and `ImageOpValue`.
  imagery-d now depends on error-d directly. See
  [ADR 0028](docs/adr/0028-unified-error-reporting.md).
- **Migration:** `connectedComponents` is deprecated. Use
  `tryConnectedComponents`, which returns `Result!(size_t, ImageOpError)`, so
  that an empty or mismatched mask is no longer reported as zero regions.
- **Migration:** the RGB histogram helpers return a value instead of filling a
  `ref` argument, as `Result!(T, RgbHistogramError)`. Old call:
  `tryRgbPercentile(h, 50, values)` returned `bool`. New call:
  `const r = tryRgbPercentile(h, 50);`, then `r.value()` on success. The same
  holds for `tryRgbCumulativeCounts`, `tryRgbPercentileStretchLut`,
  `tryRgbEqualizationLut` and `tryRgbHistogramMatchingLut`. A failure now says
  why: `invalidHistogram` for an empty or inconsistent histogram,
  `invalidPercentile` for a percentile above 100 or a lower percentile that is not
  below the upper one.
- **Migration:** `tryRegionQuality` returns
  `Result!(RegionQuality, RegionQualityError)` and no longer takes the output as
  an argument. The reasons are `invalidSize`, `scratchTooShort` and
  `noUsableSamples`.
- **Migration:** every remaining status enum lost its `notAttempted` and `none`
  members, and every function that returned one now returns `Result`. Where a
  function filled a `ref` or `out` output, the output is now the value:

  | Before | After |
  | --- | --- |
  | `tryLevelsOwned(…, budget, ref published)` | `Result!(RasterLease!float, LevelsError)`, no `published` |
  | `tryRgbLuminanceStretchOwned(…, ref published, workers)` | `Result!(RasterLease!float, LuminanceStretchError)` |
  | `tryBrightnessContrastOwned`, `tryExposureOwned`, `tryCurvesOwned`, `tryRgbaSourceOverOwned…` | `Result!(RasterLease!T, …Error)` |
  | `tryRgbHistogram256`, `…WithValidity` | `Result!(RgbHistogram256, RgbHistogramError)` |
  | `trySelectOverviewLevel`, `trySelectSourceQuality` | `Result!(OverviewSelection, OverviewSelectionError)`, `Result!(size_t, SourceQualityError)` |
  | `tryReadPlane`, `tryReadValidity` | `Result!(…, RasterAdapterError)` |
  | `tryBuildRegionGraph`, `tryMergeRegionGraph` | `Result!(RegionGraph, RegionGraphError)` |
  | `tryColorSlic(…, ref published)` | `Result!(ColorSlicSegmentation, ColorSlicError)`; the metrics stay an `out` argument |
  | `Float32FeatureWorker.tryEvaluate`, `CannyWorker.tryRun`, `LazyCostPath.reset` | `Result!(void, …Error)` |
  | `tryAssembleMosaicOwned(…, ref published, out metrics)` | `Result!(MosaicFrame, MosaicError)`; `tryVisit` returns `Result!(void, MosaicError)` |
  | `tryMapNearestRgbaTilesOwned`, `tryBlendLinearSrgbOverlapOwned` | `Result!(RasterLease!ubyte, …Error)` |
  | `tryMaterializeRgbOwned!Spec(image, budget, ref published)` | `Result!(OwnedRgbMaterialization!T, ImageMaterializationError)` |
  | `visitNativePlanes` | `Result!(void, ImageMaterializationError)` |
  | `materialize`, `materializeRgb`, `materializeUbyte`, `materializeUshort`, `materializeRgbFloatRaster` | `Result!(…, …Error)`; the `…Result` names are aliases |
  | `materializeRgbUbyteRaster` | `Result!(RasterLease!ubyte, ImageMaterializationError)`; the `sourceError` field is gone, the failure carries the detailed reason |

  A failed call no longer touches a previously published result, because there
  is nothing to publish into: keep your old value until the new call succeeds.
  Replace `status == X.none` by `result.hasValue`, read the reason with
  `result.error()`, and the value with `result.value()`. `LazyCostPath.error()`
  is now `status()`, and the metrics fields of `tryColorSlic` are called
  `componentStatus` and `graphStatus`.
- The per-pixel and per-sample helpers `tryResolveValidity`, `trySourceOver`,
  `tryBlendSourceOver`, `tryValidityAwareSourceOver`, `tryCurve` and
  `tryMapNormalized` return `bool`, like `tryExposure`. Invalid alpha and invalid
  colour components in the compositing helpers now give one `false`, without a
  reason.
- `tryExposure` keeps returning `bool`. It runs once per sample inside the exposure
  functions, so it follows the hot-path rule of ADR 0028.
- `gradientMagnitude` now rejects a size that does not match `src`; before, it
  wrote a plane of zeros.

- Rewrite the README and module introductions around caller tasks. Document
  public fields individually and add installation, Levels and feature guides,
  concepts and a glossary. Compile the programs printed in those guides in CI.
  ([#228](https://github.com/alex-1974/imagery-d/issues/228))
- Keep benchmark and qualification evidence in the repository; ship the
  consumer guides and reference with the source package.
  ([#228](https://github.com/alex-1974/imagery-d/issues/228))

## [0.4.0] - 2026-11-24

### Changed

- **Migration:** replace the uninstantiable raw-pointer `copyRoi` spelling with
  the safe validated-window overload. The raw-pointer overload is deprecated
  and disabled. ([#225](https://github.com/alex-1974/imagery-d/pull/225))
- Clarify units, default states, ownership and failure behavior across the
  public API, including direct imports, members and enum values.
  ([#224](https://github.com/alex-1974/imagery-d/pull/224))

### Added

- Reusable feature requests with typed local, path, ridge, line, Gabor, shadow
  and CLAHE settings; bounded tile work; prepared workers; float32 delivery
  with separate validity masks; and revision-aware caching.
- Scale-normalized Hessian lines, structure tensors, geometric cost paths,
  cross-tile components and line runs, RGB indices and histogram matching.
- Mask-aware Lab D50 color SLIC and immutable region graphs with moments,
  shapes, adjacency, boundary evidence, merges and persistent label lineage.
  ([#205](https://github.com/alex-1974/imagery-d/pull/205))
- Registered RGBA8 mosaic assembly with overview selection, explicit filtering,
  linear-light blending, source quality, separate validity, cancellation and
  owned ROI publication. The qualified 60 fps target covers resident 512 × 512
  CPU display sampling; decoding and general fractional filtering have separate
  budgets. ([#218](https://github.com/alex-1974/imagery-d/pull/218))
- Image component/RGB materialization with explicit roles, source geometry,
  color metadata, owned output and memory budgets.
  ([#215](https://github.com/alex-1974/imagery-d/pull/215))

### Fixed

- Preserve unselected and zero-mask float samples during brightness/contrast
  adjustments. ([#225](https://github.com/alex-1974/imagery-d/pull/225))
- Correct scalar SLIC centroid accumulation and Canny frontier handling.
  Bound feature scratch and retain scalar fallbacks for exceptional numerical
  ranges. See the [release notes](https://github.com/alex-1974/imagery-d/blob/v0.4.0/docs/release/NOTES-0.4.0.md)
  for qualification details and limits.

## [0.3.3] - 2026-11-09

### Added

- Expose typed TIFF, PNG and JPEG writers through `imagery.io` and the default
  facade, using `imageio-d ~>0.1.1`, with structured errors, metadata policy
  and atomic TIFF publication.
  ([#179](https://github.com/alex-1974/imagery-d/pull/179))

## [0.3.2] - 2026-11-09

### Fixed

- Resolve default imageio-d and transport-d dependencies from published version
  ranges when using a source archive, without sibling checkouts.
  ([#178](https://github.com/alex-1974/imagery-d/pull/178))

## [0.3.1] - 2026-11-09

### Added

- Read files and URLs through imageio-d and transport-d; select `no-io` when
  the application supplies decoded pixels.
- Add materialization policies, source-quality selection, regular RGBA8 tile
  mosaics, linear-light overlap blending and separate alpha/NoData validity.
  ([release](https://github.com/alex-1974/imagery-d/releases/tag/v0.3.1))

## [0.3.0] - 2026-11-01

### Changed

- **Migration:** use conventional names from `import imagery;`: `medianBlur`,
  `laplacian`, `opening` and `closing`. Import modules directly for advanced
  and partitioned kernels and compatibility aliases.

### Added

- Select overview levels over a common logical extent and report when the
  finest available grid still undersamples the target.
  ([release](https://github.com/alex-1974/imagery-d/releases/tag/v0.3.0))

## [0.2.0] - 2026-10-29

### Added

- RGB8 histograms and ROI statistics, inclusive cumulative counts, integer
  nearest-rank percentiles, contrast-stretch and equalization LUTs. Estimation
  masks select samples; they do not select edit targets.
- Owned RGB8 percentile luminance stretch with color-d sRGB transfer,
  XYZ-D65-Y bounds, clipping policy and an explicit float pixel-payload budget.
  ([#129](https://github.com/alex-1974/imagery-d/pull/129))

### Changed

- Require `raster-d ~>0.5.5` and `color-d ~>0.3.0`; preserve the v0.1.0 Levels
  source contract. ([#129](https://github.com/alex-1974/imagery-d/pull/129))

## [0.1.0] - 2026-10-20

### Added

- Scalar Levels on decoded channels, returning an owned normalized float
  raster with an explicit pixel-payload budget and retained output on returned
  failure. `LevelsError.notAttempted` is the default error state.
- Linux x86-64 source release. macOS and Windows are best effort; pre-1.0 minor
  versions may change source compatibility and have no stable ABI.
  ([release](https://github.com/alex-1974/imagery-d/releases/tag/v0.1.0))
