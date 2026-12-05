# Public calling forms and range categories

Audited against the v0.5.0 baseline plus the development additions for #251–#253.
The matrix covers every published module, with representative overload/type probes;
it does not claim that every possible template instantiation is supported.

UFCS is the alternate spelling of an imported free function using its first
argument as receiver. It does not duplicate that function, change its return
value, or imply deferred evaluation. Native stateful members remain members.

The source Ddoc includes executable UFCS examples on the operation or family
pages, including `gaussianBlur`, `tryLevelsOwned`, histogram helpers,
`runFeatureView` and the range factories. These examples appear in the generated
API reference; the compile probes below provide additional coverage.

| Module | Subject/calling family | Supported form and evidence |
| --- | --- | --- |
| `imagery.analysis.canny_worker` | Workspace member methods | Prepare/tryRun; existing `planar_positive` and forbidden-copy probe |
| `imagery.analysis.color_slic` | Source or request first | Source conversion/request segmentation; request UFCS in `ufcs_positive` |
| `imagery.analysis.colour_indices` | RGB triplet first | `rgb.rgbIndices(domain)`; raw fixed triplet is not itself a traversal |
| `imagery.analysis.cost_path` | Search member methods | Prepare/reset/advance/distanceTo/pathTo; existing path/planar consumer controls |
| `imagery.analysis.edges` | Dense source slice first | Facade forwarding edge operations; gradient arrays/output masks explicit |
| `imagery.analysis.execution` | ROI/plane or callback first | ROI expand/contains and callback-first tile traversal UFCS; validated copy uses plane first. Preserve this deliberate exception |
| `imagery.analysis.feature_components` | Extent first | Transactional labeling and line tracing use extent as subject; input/store callbacks explicit |
| `imagery.analysis.feature_contracts` | Feature/metadata types and helpers | Metadata queries follow their declared subject; no pixel traversal |
| `imagery.analysis.feature_evidence` | First band or region-statistics record first | `first.spectralRegions`; `region.regionEvidence`; `ufcs_positive` |
| `imagery.analysis.feature_overviews` | Level slice or Source first | `levels.selectFeatureOverview`; `source.resampleFeatureSource`; `ufcs_positive` |
| `imagery.analysis.feature_parameters` | Settings member methods | Validation/settings construction; ordinary members protected by parameter probes |
| `imagery.analysis.feature_regions` | Engine first; Source/result types | `engine.runFeatureView`; engine native methods and sink delivery are not image ranges |
| `imagery.analysis.feature_requests` | Queue member methods | Submit/advance/cancel keep queue as subject; existing queue parameter probes |
| `imagery.analysis.feature_segmentation` | Source first | `source.imageComponents/cannyComponents`; callbacks and global labels remain explicit |
| `imagery.analysis.feature_worker32` | Worker member methods; borrowed output slices | Prepare/evaluate/copy; channel arrays are ranges until next successful evaluate/prepare |
| `imagery.analysis.filters` | Dense source slice first | Facade forwarding Gaussian/median/bilateral/guided; follows primitive signature |
| `imagery.analysis.hessian_lines` | Scalar slice or sigma slice first | `input.hessianLineResponse`; halo query is scale-first; explicit workspace |
| `imagery.analysis.indices` | First band slice first | Facade forwarding normalized-difference operations |
| `imagery.analysis.lazy_cost_path` | Search member methods | Lazy costs mean demand-driven lookup, not a Phobos image range; prepared path controls |
| `imagery.analysis.morphology` | Mask slice first | Facade forwarding dilate/erode/opening/closing |
| `imagery.analysis.planar_cache` | Metrics record | No independently callable image pipeline or range |
| `imagery.analysis.primitives` | Dense source slice first | Basic/staged/parallel free functions; outputs explicit. Curated basics tested in `ufcs_positive`; no arbitrary InputRange |
| `imagery.analysis.quality` | Scalar slice first | `input.tryRegionQuality`; explicit scratch; nothrow/nogc contract retained |
| `imagery.analysis.raster_adapters` | Raster view first | `view.tryReadPlane/Validity`; explicit dense destination; `ufcs_positive` |
| `imagery.analysis.region_graph` | Request or graph first; native queries | Build/merge UFCS; graph query members return range-compatible const slices |
| `imagery.analysis.rgb_histogram` | RGB raster or histogram first | Raster, selection/validity and cumulative/percentile/matching LUT families; `ufcs_positive` |
| `imagery.analysis.segmentation` | Source/mask slice first | Facade forwarding flood/labels/basic SLIC/approximate watershed |
| `imagery.analysis.structure_tensor` | Scalar slice first; workspace members | `input.structureTensor`; preparation stays on workspace |
| `imagery.compositing.source_over` | Source pixel/raster first | Scalar/source-over and owned raster overloads; bool versus Result remains explicit |
| `imagery.io` | Location/resource/image first | `location.openImage/Best`; image materialization/inspection UFCS in `materialization_positive`; forwarded writers retain imageio contracts |
| `imagery.materialization` | Policy/specification types | Types and templates, not a pixel operation or range |
| `imagery.mosaic.decoded_tile_mosaic` | Tile slice first | `tiles.tryMapNearestRgbaTilesOwned`; explicit grid/alpha/ROI |
| `imagery.mosaic.multiresolution` | Source slice first; workspace members | `sources.tryAssembleMosaicOwned`; `workspace.tryVisit` is a member, not extra UFCS API |
| `imagery.mosaic.overlap_blend` | First source raster first | `sourceA.tryBlendLinearSrgbOverlapOwned`; other source/weights stay explicit |
| `imagery.mosaic.validity_policy` | Contributor slice or bool first | Weights UFCS; scalar validity policy is not naturally image-first |
| `imagery` | Curated free-function facade | Array/raster first; families below; `ufcs_positive` |
| `imagery.presentation.brightness_contrast` | Raster or scalar first | Owned raster UFCS; scalar mapper has explicit output; `ufcs_positive` |
| `imagery.presentation.exposure_curves` | Raster or scalar first | Owned/masked/template UFCS plus pure scalar out-value calls; `ufcs_positive` |
| `imagery.presentation.levels` | Raster first | `pixels.tryLevelsOwned`; inferred/explicit T and mask overloads in `ufcs_positive` |
| `imagery.presentation.luminance_stretch` | RGB raster first | Clipped/unclipped and selected overloads in `ufcs_positive`; strict DIP1000 bundle regression |
| `imagery.pyramid.overview_selection` | Overview slice first | `levels.trySelectOverviewLevel`; scoped const slices |
| `imagery.pyramid.source_quality` | Candidate slice first | `candidates.trySelectSourceQuality`; result is an index |
| `imagery.raster_ops` | Raster view first | Owned Gaussian and exact nearest UFCS; explicit ROI/channels/domain/budgets; `raster_ops_positive` and external composition consumer |
| `imagery.ranges` | View/lease/input range first | Borrow callbacks, retained factories and finite input copy; `ranges_positive` plus runtime consumer |
| `imagery.result` | Result/type aliases | Member checks `hasValue/hasError/value/error`; no image-range promise |

## Type and lifetime boundaries

- Dense scalar filters accept their documented slices, dimensions and explicit
  destinations. A status-returning filter cannot be the pixel receiver of the
  next filter. Invalid-size and ordinary/UFCS result parity are runtime-tested.
- Owned tone operations admit ubyte/ushort/float rasters as documented. Explicit
  and inferred template arguments, selected-channel/mask overloads and named
  ordinary calls are compile-tested. This does not admit unsupported double
  tone-operation instantiations or claim generic owner-Result composition.
- Existing graph descriptor/edge/neighbor slices are Phobos random-access
  ranges. Worker channel slices are borrowed arrays with the worker's existing
  invalidation boundary; they are not independently retained outputs.
- New `ImageSamples`, `ImageRows` and `ImageTiles` are sized random-access ranges
  of raw values or rectangular sample ranges. Pixels are read-only value
  copies. Cursor `save` and slicing preserve geometry and lifetime policy.
- Borrowed adapter values and their saved/derived ranges expire with the
  synchronous callback. Strict DIP1000 negative probes reject retaining them.
  Retained variants copy a raster-d lease, keep the backing alive independently,
  allocate no pixel buffers, and do not provide exclusive or atomic ownership.
- `tryCopyImageSamples` accepts finite matching-type InputRanges, including
  lazy map/filter results. It has a documented partial-prefix failure contract
  for unknown-length input. Spatial kernels still require their explicit 2D
  access/halo contract. No universal InputRange overload or writable range is
  advertised.

## Reproduction

Run `DC=dmd-2.111.0 API_PROBE_CONFIG=no-io bash tools/verify-api-probes.sh`
and repeat with the supported DMD/LDC commands and default configuration.
The script keeps strict DMD deprecations and rejects LDC safety deprecations;
it does not suppress unrelated dependency diagnostics.

`tests/api_contract/ufcs_positive.d`, `ranges_positive.d`, the existing stateful
API probes and the default-only `materialization_positive.d` cover the matrix's
calling families. The negative fixtures reject escaped sample/row/tile borrows,
unsupported lazy spatial input and accidental status chaining.

`DC=ldc-1.43.0 bash tools/verify-image-ranges.sh` runs the external debug consumer
with assertions active: four numeric types, eight padded/planar/interleaved/
signed-stride combinations, ROI coordinates, cursor laws, retained lifetime,
failed setup, lazy/one-pass input and GC-allocation controls. Repeat with
`RANGE_BUILD=optimized-checks` to exercise inlining/optimization with assertions
active; the consumer refuses to report success if assertions are disabled.

See the [complete guide](how-to/ufcs-and-ranges.md), the
[composition ADR](adr/0029-image-ranges-and-composition.md), and
[retained Result limits](result-ownership.md). This is author qualification;
it does not replace the independent readability review in #220.
