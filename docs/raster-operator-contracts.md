# Raster operator contracts

This inventory and convention set resolves #238. Existing v0.5.0 contracts stay
valid; `imagery.raster_ops` is an additive development API. Source Ddoc remains
authoritative. The [calling-form matrix](public-calling-forms.md) separately
records imports, UFCS receivers, native members and range categories.

## Existing surface and admitted additions

| Family | Input and channel meaning | Destination / owned / working storage | ROI, domain and masks | Errors and failure state |
| --- | --- | --- | --- | --- |
| Scalar primitives: filters, edges, morphology, segmentation, indices | Concrete dense float or byte slices; dimensions supplied; labels use uint | Caller arrays; allocating conveniences and explicit prepared paths coexist | Array-local image boundary; per-operation borders and finite parameter domains; validity only in named variants | ImageOpError; ordinary validation preserves output; parallel execution failure can leave a prefix |
| Levels, brightness/contrast, exposure/curves | u8/u16/f32 raster views, one affected flag per plane; f64 deliberately unsupported | Independent float RasterLease; explicit payload limit | Source-relative ROI, output-local origin; unsigned normalization, float-domain rules per operation; graded byte editing coverage; unselected planes preserved in converted domain | Per-family Result errors; no partial owner; allocation exceptions may propagate |
| RGB histogram, cumulative/percentile/matching LUTs | Exactly three encoded sRGB8 planes, then typed histogram records | Value Result; owned luminance stretch returns float raster | Binary inclusion is distinct from graded editing; named validity entry point; no implicit alpha | RgbHistogramError / LuminanceStretchError; malformed/empty cases declared per operation |
| Raster-to-dense adapters | u8/u16/f32/f64, explicitly selected plane | Caller-provided same-type dense arrays | Full-source-relative ROI, layout-neutral; validity adapter canonicalizes nonzero to 1 | RasterAdapterError; preflight preserves output, sample failure can leave a prefix |
| Quality, tensor/Hessian and cost-path analysis | Explicit dense numeric planes; path costs are copied into f64 working storage | Scalar Result measurements, caller arrays and prepared search/tensor/Hessian workspaces | Array-local geometry and admitted scale/connectivity; feature validity/orientation validity and blocked costs are explicit | Existing family-specific Result, bool and exception contracts; no common publication/rollback rule is inferred |
| Engine, typed feature requests, prepared f32 workers | Declared Source/feature roles, f64 arithmetic by default; f32 storage and explicitly admitted f32 arithmetic separate | Prepared workspaces, sink callbacks, borrowed planes and explicit copies | Source identity/units/validity and halo descriptors; worker borrows invalidated by documented preparation/evaluation boundaries | Existing exception/status contracts; cancellation/budget/partial sink behavior belongs to each interface |
| Color SLIC, connected regions, region graphs | Explicit color/edge/label observations and full analysis extent | Caller transactions or independently owned graph snapshots | Connectivity, validity, label lineage and global scope explicit | Existing typed Results and transaction commit/abort contracts; no cropped-topology equivalence inferred |
| Compositing, registered mosaics, feature overviews | Explicit scalar versus color roles, registration, transfer and alpha association | Pixel outputs, owned rasters/frames, prepared display workspace, Source readers | Existing declared nearest/bilinear/area policies; validity versus alpha kept separate | Per-family errors, callback/transaction and ownership boundaries remain unchanged |
| Image I/O/materialization | Decoded/native layouts and admitted component specifications | Existing imageio/raster owners; no second codec or storage stack | Explicit color metadata and materialization policy; source geometry retained | Existing materialization/inspection Results and scoped callback restrictions |
| Ranges | u8/u16/f32/f64, one raw plane at a time | Read-only value traversal; callback borrows or retained raster-d lease | Source-relative coordinates; no color/alpha/validity inference; finite pointwise input collection | ImageRangeError; retained setup preserves old output; unknown-length copy can leave a prefix |
| **New owned Gaussian adapter** | u8/u16/f32 views, explicit affected flags; f64 is rejected at compile time | Independent f32 raster, explicit work/result payload budgets; existing float Gaussian kernel reused | Full-source halo, replicate at source edge; explicit raw/normalized domain; graded selection and strict byte validity | RasterImageError; source unchanged, no partial owner; allocation/query exceptions propagate |
| **New owned nearest adapter** | u8/u16/f32/f64 views; all planes, same output type | Independent same-type raster; zero algorithm scratch payload | ROI maps complete cell extent using exact center selection; raw values/alpha/auxiliary planes copied unchanged; optional sampled-source validity | RasterImageError; source unchanged, no partial owner; allocation/query exceptions propagate |

Types omitted from a row are unsupported, not implicit conversion requests.
The table does not promise every overload/type/feature combination; see each
entry point's Ddoc and [complete composition example](how-to/raster-operators.md).

`imagery.transform` additionally admits exact orientation and prepared affine/
projective grids for u8/u16/f32/f64. General reconstruction reuses resize's
declared numeric/color/alpha policies, explicit borders and caller-selected
source-space footprints. Its target ROI and grid origin are distinct from the
prepared source region; see [image transforms](how-to/transforming.md).

## Reusable conventions for #239–#246

- Use raster-d RasterView/Region2D for borrowed inputs and RasterLease for owned
  outputs. Do not invent another raster descriptor, pixel owner or universal DAG.
  Preserve scalar and caller-buffer/prepared paths where they already exist.
- Choose input/working/output sample types explicitly. Unsigned normalization
  and float narrowing are separate decisions. Never guess sRGB, linear-light,
  spectral units, gray/RGB, alpha association or NoData from plane count/type.
- Affected flags name numeric planes. Callers declare their color/alpha/auxiliary
  roles and normally leave alpha/auxiliary flags false. `false` preserves values
  in the operation's declared output domain, not necessarily original byte encoding.
- A selection mask is editing coverage (byte/255), validity is availability
  (nonzero/zero), alpha is a separately declared image channel. State whether an
  operation rejects, excludes or propagates unavailable samples. This is not a
  new universal missing-data policy for the older operations.
- Name every ROI coordinate system. For new source-based neighborhood adapters,
  read the necessary full-source halo and apply borders at source boundaries;
  for geometry changes specify centers/cells and output origins. A full-source
  halo must yield the same pixels as cropping a whole operation under its stated
  tolerance. Legacy array-local borders remain unchanged.
- Return typed errors for invalid requests. Separate default/empty Result from
  success and from numeric validity. Declare the output state for each failure
  class; never invent a global rollback/no-throw promise for sink/Into APIs.
- Owned convenience operations publish only complete results. New allocation
  prevents source/output overlap; support existing nonexclusive source leases
  as synchronous read-only borrows. Keep backing alive/stable during execution.
  Do not hide raw writes, unsafe view upgrades or retained callback borrows.
- Bound owned pixel payload and algorithm scratch explicitly. Exclude metadata,
  allocator/GC overhead, unreclaimed GC blocks, inputs and other independently
  live results visibly; a payload budget is not peak RSS or retained accounting.
  Query cancellation at documented checkpoints and state whether query exceptions
  escape. New Gaussian cannot interrupt one legacy primitive invocation.

Only replicate borders are admitted by the new Gaussian adapter. No general
border-mode enum is introduced before another implemented kernel needs one;
reflection, wrapping and constant-border choices belong to their admitting
operation. ADR 0033 and `imagery.convolution` admit those five explicit boundary
modes for supplied kernels and unsharp masking (#241).

## Explicit boundaries

Nearest is the minimal raster-to-raster resize baseline needed for composition.
ADR 0032 and `imagery.resize` extend this baseline with antialiased filters,
explicit linear-premultiplied color, thumbnails and overview delivery (#239).
See [resizing](how-to/resizing.md) for those separately stated contracts. No blanket
interpolating RGBA/alpha or f64 Gaussian/tone contract is admitted here.
[Convolution and unsharp masking](how-to/convolution.md) have separate contracts
for supplied kernels, linear luminance, thresholding and intermediate precision.
[Thresholding](how-to/thresholding.md) adds declared scalar/luminance measurement,
independent estimation/application/input masks and separate classification validity.
The remaining #240–#246 extensions keep their own numerical/topology/color contracts.
Custom lazy spatial pipelines remain deferred by ADR 0029. #74 retained-memory
accounting, #145/#146 Dunia integration, #187 real scene acceptance and #220
independent readability review are separate.

## Whole-domain byte masks

`imagery.mask_topology` adds distances/nearest provenance, topological thinning,
component/hole cleanup, marker reconstruction and explicit offset footprints.
Inputs select value and optional availability planes; zero is valid background.
Binary owners have separate 0/255 value/validity planes. Distance owners have
four double planes; valid zero distance is distinct from an absent seed.
The declared ROI is a complete global domain. Crop completed output for viewport
use; fixed-halo tiling cannot preserve arbitrary distances or topology. Physical
spacing is explicit and orthogonal, with no CRS inference. See the
[consumer guide](how-to/mask-topology.md) for failure, lifetime and work admission.

## Explicit color mapping

`imagery.color_ops` separates straight-RGB correction/color LUTs from numeric
plane tables and scalar display palettes. RGB roles and sRGB/linear transfer
are declared, alpha is preserved, edit coverage differs from availability,
and palettes interpolate in linear-premultiplied light with separate output
validity. Immutable copied plans carry their own admission limits; point
applications need no dynamic pixel scratch. See [the complete color guide](how-to/color-operations.md).


## Ordered contour geometry

`imagery.contours` accepts byte masks, uint labels and typed scalar measurements.
It returns copied immutable vertices/path records rather than another raster
owner. Pixel-cell rings and center-grid isolines declare different geometry;
labels, holes, domain/unknown contacts and source hierarchy remain explicit.
Optional `imagery.contour_geometry` uses published geo-d through configuration
`geometry`, with bounded provider buffers and individual-ring validity. The
[guide](how-to/contours.md) states simplification/topology/cancellation limits.


## Marker-controlled watershed

`imagery.watershed` returns a raster-d uint lease with label/validity/ridge
planes. Elevation uses the shared typed measurement boundary; uint marker IDs
are protected and availability stays independent. Row-order/FIFO queue ties,
optional procedural barriers and full-domain dependencies are explicit. See the
[guide](how-to/watershed.md) for missing, ownership, failure and work admission.
