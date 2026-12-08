# imagery-d Roadmap

## Current state

The current source release is v0.5.0, published on 2026-12-04 with the
integrated analysis/feature Engine, color SLIC, region graphs, bounded execution,
consumer-facing documentation and Result-based fallible APIs. See the
[publication record](docs/release/RECORD-0.5.0.md) and
[migration guide](docs/how-to/migrate-0.5.md).

Development additions after that release qualify UFCS forms and add opt-in
read-only sample/row/tile ranges with scoped or retained lifetimes (#251/#252).
The [composition decision](docs/adr/0029-image-ranges-and-composition.md)
defers a custom lazy spatial pipeline (#253) while admitting Phobos pointwise
composition. The remaining general-purpose extensions are tracked by #237;
their release assignment is still open. #238 adds the shared raster contract
matrix and owned Gaussian/nearest adapters. #239 adds general antialiased resize,
explicit color/alpha policies, thumbnails and overview delivery; #264 qualifies
throughput improvements to that implementation. #241 adds direct/separable
convolution and Gaussian unsharp masking with explicit numeric/RGB-luminance
policies, full-source halos and bounded prepared execution. #242 adds scalar/range
masks, exact-tie global Otsu and adaptive mean/Gaussian/Sauvola classification
with independent estimation, application and validity. The other #237
extensions remain open.

#240 adds exact orientations and grid metadata, arbitrary rotation, affine/
projective geometry and bounded inverse sampling. Reconstruction reuses resize
color/alpha policies and explicit footprints, with source and target ROIs kept
distinct. The remaining direct core extensions are #243–#246.

v0.5.0 remains pre-1.0. The maintainer explicitly waived the independent
readability review for 0.x; #220 is deferred to v1.0.0. The technical API audit,
candidate API freeze and full exact-candidate release gates still apply.
Real Dunia/decoder integration #145/#146, reviewed multi-tool acceptance
#187, retained-subscriber research #74 and workspace rollout #16 remain
separate; their open status does not expand v0.5.0's claimed capabilities.

M1 — Image Semantic Core is complete and accepted by
`docs/adr/0002-image-semantic-core.md`.

M2 — Source / Cache / Pipeline Architecture is complete and accepted by
`docs/adr/0003-source-cache-pipeline-architecture.md`.

The M2 contract experiment passed under DMD 2.111.0 and LDC 1.41.0 against
the established `raster-d` ownership and ROI boundary.

M3 — First Production Vertical Slice is complete. It admitted scalar Levels
under ADR 0006 and RGB8 histogram, derived tone LUTs and luminance stretch
under ADRs 0007–0011. That source set was published as v0.2.0 using
raster-d v0.5.5 and color-d v0.3.0. This pre-1.0 completion does not freeze
the API or ABI.
imagery-d's own DUB registration is planned for v1.0.0 unless a concrete
consumer need makes earlier registration necessary.
The v0.2.0 release plan and completed publication record are in
`docs/release/PLAN-0.2.0.md` and `docs/release/RECORD-0.2.0.md`.

The generic raster foundation is supplied by `raster-d`.

**Scope boundary (2026-10-17):** The intended product is a general image
processing library for D, including GIMP/Photoshop-like photographic and
multichannel workflows, scientific images and GIS/remote-sensing images.
General operators take supplied image data and processing parameters. Input
provenance, STAC/sensor/product formalities, geographic/spectral interpretation
and scientific dataset correctness are a **consumer or optional adapter**
responsibility, not requirements for general `imagery-d` APIs. Computational
correctness, documented pixel/colour/alpha/mask and ROI semantics, safety,
ownership and numerical error policy remain the library's responsibility.
See [scope clarification](https://github.com/alex-1974/imagery-d-research/blob/master/docs/general-image-processing-scope-correction-2026-10-17.md).

## M0 — Repository and knowledge handover — COMPLETE

Goals:

- establish the independent repository;
- capture the pre-pivot imagery research;
- record the `imagery-d -> raster-d` boundary;
- preserve references to historical evidence in `raster-d`;
- establish benchmark/corpus policy.

Exit gate:

- repository structure committed;
- architecture and research documents reviewed;
- no generic raster responsibility duplicated.

Status: **complete**.

## M1 — Image Semantic Core — COMPLETE

Research and decide:

- image versus generic raster abstraction;
- pixel/channel semantics;
- pixel-format policy;
- alpha/mask/NoData semantics;
- colour metadata boundary;
- common-grid typed processing-view contract;
- heterogeneous product boundary.

Status: **complete**.

The semantic architecture is accepted by
`docs/adr/0002-image-semantic-core.md`.

The M1 contract experiment validated the provisional common-grid ImageView
lifetime and ROI composition under both DMD and LDC.

M1 did not itself admit a production package/API.

## M2 — Source / Cache / Pipeline Architecture — COMPLETE

Research and decide:

- Source, Resource, Locator and revision identity;
- product/source/access responsibility boundaries;
- native region materialization above `raster-d`;
- encoded, decoded and transformed cache boundaries;
- cache identity and retained-raster lifetime;
- shared in-flight production;
- subscriber cancellation;
- priority, generation and prefetch semantics;
- progressive immutable result stages;
- explicit Product-to-typed-ImageView materialization;
- semantic plan versus execution plan.

Status: **complete**.

The architecture is accepted by
`docs/adr/0003-source-cache-pipeline-architecture.md`.

The focused M2 contract experiment mechanically validated:

- semantic production-key boundaries;
- equal-key single-flight;
- subscriber cancellation/publication semantics;
- cache eviction independent from delivered `RasterLease` lifetime;
- covering logical coverage to exact resident ROI;
- semantic equivalence across different execution strategies.

M2 did not admit a speculative general source/cache/pipeline production API.

## M3 — First Production Vertical Slice — COMPLETE

M3 selects and proves the smallest concrete image-domain capability that
justifies the first production package surface.

The milestone begins with capability selection rather than framework
implementation.

A candidate must have a concrete consumer and be independently useful.

Possible classes of vertical slice include:

- one narrowly defined image-operation family over already-materialized
  common-grid images;
- one narrowly defined Source-to-native-grid-image materialization path;
- another image-domain capability that exercises the accepted M1/M2
  boundaries without requiring a speculative universal framework.

If an image-operation family is selected, candidates may include:

- colour/display transform;
- radiometric or exposure transform;
- normalization;
- finite-neighbourhood filtering;
- image-quality analysis.

If a source/materialization slice is selected, it must remain deliberately
narrow and must not expand into a general backend/cache framework before the
consumer evidence requires that surface.

### M3 selection gate

Before implementation, record:

1. concrete consumer requirement;
2. exact capability and non-goals;
3. input/source class;
4. semantic output contract;
5. relationship to `raster-d`;
6. source/resource/revision behavior where applicable;
7. region/residency behavior;
8. correctness oracle;
9. failure/cancellation behavior where applicable;
10. memory budget and residency accounting;
11. benchmark scene/workload;
12. DMD correctness matrix;
13. LDC optimized benchmark/codegen plan.

### M3 implementation rule

Only abstractions required by the selected vertical slice may be promoted into
production code.

Research type names from M1/M2 experiments do not become public API merely
because they already exist.

A general scheduler, public DAG or universal source/cache framework remains
out of scope unless concrete evidence independently requires one.

### M3 exit gate

M3 completes only when:

- one vertical capability has been explicitly selected;
- its semantic and memory contracts are documented;
- its correctness oracle exists;
- the required minimal production API has been identified;
- DMD correctness evidence passes;
- LDC optimized-performance evidence passes;
- benchmarks demonstrate the intended bounded-region behavior;
- an ADR explicitly accepts or rejects admission of that production surface.

**M3 result (completed 2026-10-30):** ADR 0005 accepts the
primary general-image scope; ADR 0004 selected scalar Levels for
qualification; ADR 0006 admits the minimally scoped owned-result API.
ADRs 0007–0011 add RGB8 analysis, derived maps and luminance stretch.
Independent DMD/LDC consumers, source archives, Decimal and byte oracles,
ROI ownership, bounded memory and LDC Release performance passed. v0.1.0
published Levels and v0.2.0 published the complete admitted RGB source set.

## M4 — Reproducible imagery corpus — COMPLETE

**Completion (2026-10-30):** The corpus retains its seven deterministic
synthetic fixtures and now pins three distinct NASA JPEG visualizations by
source record, download URL, dimensions, byte length and SHA-256. Optional
retrieval stores bytes under ignored `data/m4/`. Offline Pillow-to-P6 checks
verify exact RGB histograms over full, partitioned, non-origin and masked ROIs
and verify serial, four-worker and masked luminance stretch against the
independent scalar sRGB/XYZ-D65-Y oracle. The decoder and source bytes remain
outside imagery-d and its source package.

**M4 seed 1 (2026-10-20):** Manifest-driven offline synthetic RGB/ROI,
adjacent-tile seam, weighted-selection mask, u16 and f32 sample fixtures.
Generator/provenance/dimensions/byte order/SHA-256 are explicit;
verification uses Python's standard library only. The binary payloads
are generated on demand and remain untracked. This is corpus tooling,
not a new public image-processing API.
See [M4 seed contract](https://github.com/alex-1974/imagery-d-research/blob/master/docs/m4-corpus-seed-2026-10-20.md)
and [Issue #103](https://github.com/alex-1974/imagery-d/issues/103).

**M4 operator consumers:** Levels is checked through the P6 application
(#105). The follow-up histogram check (#109) uses the same SHA-pinned
RGB/ROI/tile fixtures, independent exact counts and binary mask semantics
for the admitted ADR 0007 API. The separately downloaded real-source
collection complements these synthetic boundary cases; neither class claims
decoder or scientific-source correctness.

**Histogram analysis follow-up:** Inclusive cumulative counts and integer
nearest-rank RGB8 percentiles derive from the accepted histogram record.
They retain its stored-byte and binary-selection semantics and do not add
another raster reduction or image-output operator.

**Contrast-map follow-up:** A per-channel percentile stretch LUT derives
from that record. The P6 consumer applies it to a new image and checks
exact bytes on the synthetic corpus. Masked histogram selection only
estimates thresholds; the consumer explicitly chooses where to apply the
mapping. This does not infer a colour space or add an owned image output API.

**Equalization follow-up:** A second fixed RGB8 LUT derives independent
per-channel maps from exact cumulative counts. The existing P6 consumer
checks output bytes against rational CDF arithmetic on the SHA-pinned M4
fixtures. Flat channels retain identity; a mask again estimates the map
but does not specify which pixels receive it.


M4's durable tooling covers:

- scene definitions;
- source definitions;
- retrieval parameters;
- provenance;
- hashes;
- local non-versioned data;
- boundary/mosaic/seam cases.

M3 may use minimal reproducible fixtures before M4.

M4 generalizes those needs into durable corpus infrastructure. New sources
and operator checks may be added incrementally without reopening the milestone.

**Post-M4 pointwise fusion qualification (2026-10-30):** Issue #114 compares
a prepared RGB8 percentile LUT followed by a full-size copy with direct LUT
application into the final ROI output. Exact output passed for interleaved and
planar layouts, positive and negative row strides and a non-origin ROI. The
direct consumer path removes one full-size RGB temporary and measured 1.59×
to 1.70× faster on the documented local LDC Release workloads. Existing public
histogram/LUT composition is sufficient; no graph, scheduler or new public
fusion API is admitted.

## M5 — Mosaics and multiresolution imagery — QUALIFICATION STARTED

Only after the earlier milestones provide stable primitives.

**First vertical slice (2026-10-30):** ADR 0012 admits explicit selection
among caller-described overview grids over one common logical extent. The
coarsest grid that meets both target dimensions is selected; unavoidable
undersampling is reported rather than disguised as final/native detail.
Malformed, empty or unordered level lists fail before publication. This pure
policy does not read pixels or add resampling, mosaics, sources, caches,
progressive delivery, a scheduler or a DAG. See
[Issue #132](https://github.com/alex-1974/imagery-d/issues/132).

**Decoded regular-tile qualification (2026-10-30):** A current-baseline
experiment reconstructs only the narrow, already-decoded RGBA8 regular-grid
mapping proven by historical draft PR #69. Across 144 complete outputs and
70,272 independent component checks, global pixel-origin nearest sampling is
exact across horizontal/vertical seams, layouts and signed strides. An owned
result with an exact payload budget provides complete returned-failure
rollback. Public API admission remains deferred: there is no concrete
non-test consumer for this exact CPU-owned RGBA result and nearest-only policy
does not define general resampling or mosaic semantics. See
[qualification report](https://github.com/alex-1974/imagery-d-research/blob/master/docs/m5-decoded-tile-mosaic-2026-10-30.md)
and [Issue #134](https://github.com/alex-1974/imagery-d/issues/134).

**Explicit overlap/seam qualification (2026-10-30):** Two aligned RGB8 sRGB
sources blend from a caller-supplied u8 weight field in linear light. The
0..255 black/white ramp proves the encoded midpoint is 188 rather than the
incorrect encoded-byte interpolation near 128. Across eight signed/planar
layout combinations, 43,008 independent oracle comparisons and 43,008 exact
whole-versus-partition comparisons pass. Source registration, quality ranking,
validity and weight construction remain outside the kernel; no automatic
quality inference is admitted. The two-source RGB8 API remains research-only
until a real consumer resolves alpha/validity and result-form needs. See the
[seam report](https://github.com/alex-1974/imagery-d-research/blob/master/docs/m5-overlap-seam-blend-2026-10-30.md) and
[Issue #136](https://github.com/alex-1974/imagery-d/issues/136).

Research:

- pyramid/overview semantics (selection slice admitted; generation and grid
  transform validation remain open);
- source-resolution selection;
- mosaics;
- blending;
- seam treatment;
- source-quality policy.

The #147 policy candidate now defines arbitrary-contributor factor
normalization with explicit alpha/NoData/provenance rules. Decimal references,
rescaling/permutation laws, failure rollback and cost receipts qualify the
mechanics; owned multiresolution mosaic integration remains #148.

The #148 candidate now connects these policies in an opt-in registered RGBA8
owned ROI operation: selected overviews, callback-scoped regular tiles,
center-nearest/bilinear/cell-area sampling, strict positive-tap validity and
transactional cancellation. Four tile slots and bounded 256-by-16 work blocks
avoid whole-dataset residency. Independent rational/color references, exact
partition/layout checks and ownership/budget failure probes qualify this
declared common-extent scope; see [ADR 0017](docs/adr/0017-bounded-registered-mosaic.md)
and the [contract](docs/multiresolution-mosaic.md). ADR 0021 qualifies an actual
PNG decoder/cache/viewport consumer and the named resident display target.
Arbitrary registration/warps and broader application acceptance remain open.

The #174/#175 follow-up hardens the actual imageio handoff with structured
metadata errors, declared source-center sampling, float-preserving component
interpolation and one transactional owned RGB buffer. A GDAL-generated #145
fixture preserves region/CRS/transform/GSD/band/NoData facts after releasing
decoder output. The released 0.1.1 RGB TIFF depth/stride blockers are repaired
separately in imageio-d PR #26; an isolated path override qualifies the full RGB
handoff on DMD/LDC without changing global package registrations. Dependency
integration/release and deployed consumer acceptance remain open. See
[ADR 0018](docs/adr/0018-validated-imageio-materialization.md) and its
[qualification receipt](docs/benchmarks/materialization-2026-11-22.md).

ADR 0013 records the first qualified regular decoded-tile mosaic and explicit
linear-light overlap-blend boundaries. ADR 0017 and the completed mosaic
milestone extend qualification to bounded registered assembly with explicit
quality/validity semantics and performance budgets. General registration and
reprojection remain outside that contract. v0.4.0 candidate API admission is
tracked by the release audit rather than inferred from a completed milestone.

## M3 follow-up — Editing semantics

Photoshop/GIMP-aligned editing requires a shared mask, alpha and NoData
contract before additional adjustments or compositing are admitted. ADR 0008
records the M3 qualification boundary: selection coverage is explicit and
graded, validity is separate, alpha association is declared, and owned results
publish transactionally. See [Issue #140](https://github.com/alex-1974/imagery-d/issues/140).

## M6 — Advanced image analysis — STARTED

Owner-authorized general-purpose kernel program (2026-11-21): benchmark and
typed-parameter foundations, static sampling, area reduction, RGB indices,
histogram matching, quality measurements, structure tensor and incremental
cost-path implementations are integrated into develop. General
demand for #197–204 is accepted. See ADR 0015 and the dated benchmark receipt
for implemented portions, numerical evidence and outstanding acceptance.
M6 completion remains gated by the integrated consumer work in #187.

The #196/#197 follow-up adds bounded separable masked population moments and
extrema for windows 3..63, plus sigma-normalized Hessian line responses with
three formula families and explicit polarity/scales. Independent naive,
scipy/NumPy and scikit-image probes, ROI checks and LDC measurements are
recorded in the same receipt; public/API freeze remains deferred.

Follow-ups qualify the specifically named parameter families, fractional and
maximum structure-tensor scales, incremental cost-path predecessor maps and
shared path-morphology DAGs. Exact ROI/reference comparisons and prepared
allocation gates are retained with local before/after performance receipts.

ADR 0016 adds an explicit prepared float32 SoA worker over raster-d's scoped
working planes. Float64 arithmetic and the existing Engine remain available;
separate validity/range masks make publication loss detectable. Repeated
evaluation is allocation-free. Local qualification records both heavier-kernel
gains and small-filter regressions; no universal speedup or API freeze follows.

The #193 follow-up includes complete Canny, repeated native/external timings at
1024²/4096² and machine-specific regression ceilings. Value-based qualification
also repairs old primitive NaN accumulation and Canny successor loss. Broader
cross-tile region qualification is extended by ADRs 0019/0020 below; application
acceptance and material performance gaps remain open.
ADR 0019 qualifies the fixed-domain caller/file-backed component contract,
canonical IDs, explicit connectivity/seeds, separate validity and region
measurements. Transactional staging, budget/cancellation and independent
partition/ROI references are documented in [the contract](docs/component-regions.md).
ADR 0020 implements and qualifies color-SLIC, categorical connected cleanup,
owned graph descriptors/edges/neighbors, merges and persistent label lineage.
ADR 0021 adds exact resident display specialization and scoped buffer reuse;
the measured 60-fps target applies to its named resident overview workloads.
See the [qualification receipt](docs/benchmarks/slic-graph-display-2026-11-22.md).
PR integration and reviewed Dunia application acceptance (#187) remain separate.

Typed parameters now also reach cooperative requests and mixed-family batched
views. Canonical identities coalesce default requests; large-halo scheduling
assembles one complete result before publication. FeatureViewParams combines
independent families with one shared moment window; combined work arrays are
budgeted before allocation. Broader catalog parameters remain further scope.

ADR 0022 implements #206–210 follow-ups: pooled Engine scratch/cache, explicit
planar float32 final delivery, shared row-oriented basic/structural kernels,
prepared global Canny and windowed/lazy epoch cost paths. Numerical, memory,
fixed performance targets and multicore identity are separate acceptance gates.
The benchmark guide generates their receipts in one command. Full float64
delivery remains the default; outstanding ratio targets remain visible rather
than being replaced by regression ceilings. Reviewed consumer acceptance #187
and upstream RGB TIFF release work #145 remain independent.

Deferred:

- stable feature-pipeline API freeze pending the remaining M6 gates;
- physical shadow restoration and application-specific interpretation of
  heuristic feature/evidence planes;
- ML-assisted interpretation.

ADR 0014 defines the qualification boundary for the existing deterministic
analysis primitives. Dataset-specific scientific interpretation and sensor
calibration remain consumer/adapter responsibilities. Additional general
operators need explicit mathematical contracts and independent oracles; ML
integration is outside the current owner-authorized kernel program.

These do not drive the initial library architecture without evidence.

The 2026-11-23 performance receipt qualifies pooled direct planar execution,
prepared row kernels and explicit Gaussian32, global Canny workspace, isolated
worker/scoped-allocation gates and windowed/lazy epoch paths (#195/#206–210).
Default Float64 arithmetic and full-precision dependencies remain. First
prepared 5x/4x ratios pass; Canny comparator admission and noisy path-opening
throughput remain explicitly limited. This is implementation qualification,
not a stable API freeze or reviewed Dunia application acceptance.

The #212–214 follow-up adds explicit Engine/phase budgets and paired evidence,
bounded path-row dynamic programming with an exact normalized-byte carrier,
and shifted Float64 running statistics with full-domain fallback. Optional
portable/v3/native experiments keep the ordinary CPU floor (ADR 0024). Fixed
performance admission and completed numerical implementation are recorded
separately; this work does not extend the resident display-only 60-fps claim to
all analysis operators or establish real consumer acceptance.

The [paired follow-up](docs/benchmarks/window-engine-followup-2026-11-23.md)
admits all path/statistics targets (opening/closing about 26–27x faster,
normalization about 3.4x faster than the retained baseline) and both aligned
Canny comparisons. The [Hessian row experiment](docs/benchmarks/hessian-rows-2026-11-23.md)
reduces prepared time by 36–43% at identical targets with exact output identity.
At that checkpoint, remaining #212 work was strict Engine/phase admission and
the separate overhead ambition; noisy or borderline rows were retained without
raised limits. The following receipt completes those fixed gates.

The [bounded Gaussian/Engine receipt](docs/benchmarks/engine-gaussian-2026-11-24.md)
completes #212, #216 and #217's first exact-arithmetic stage. Hessian/tensor
use shape-aware bounded carriers, preserving legacy reservation. Scoped scalar
source windows and transactional planar cache transfer remove staging work;
private spare buffers avoid redundant default fills before output initialization.
All fixed full-frame Engine/phase/Canny gates and the separate five-operator
5 ns/pixel planar view-only gates pass under the unchanged paired protocol.
The 325 ns/pixel first Hessian target passes at all three LDC targets. The
approximately 207 ns/pixel portable twofold stretch and tolerance-changing
variants remain separate future decisions. Reviewed multi-tool consumer
acceptance (#187), D1 handoff/consumer work and retained-subscriber accounting
(#74) are not established by these synthetic fixtures.

The develop implementation of #243 adds opt-in whole-domain byte-mask analysis:
anisotropic Euclidean distances with exact nearest-source classification,
Guo–Hall thinning, component/hole cleanup, binary reconstruction and explicit
footprints. Independent geometry/topology controls and archived consumers
qualify this surface separately from local-halo feature execution. No new raster
owner, implicit opacity interpretation or general frame-rate promise is added.

The develop implementation of #245 adds direct typed color correction, numeric
and cubic color lookup tables, and scalar/luminance pseudocolor. It reuses
color-d for RGB/OKLab conversions and existing measurement/owner/error boundaries.
Input profiles, automatic illuminant estimation, codec handling and application
metadata remain explicitly outside these point operations.


The develop implementation of #244 adds ordered binary/label pixel-cell rings,
scalar level curves and an optional published geo-d geometry adapter. Immutable
geometry records source coordinates, labels, holes and source hierarchy; explicit
whole-domain, budget and validity contracts avoid claiming preserved polygon
mesh topology after approximate simplification. See the contour guide/ADR 0037.


The develop implementation of #246 admits typed marker-controlled priority
flooding with deterministic row-order/FIFO ties and optional conflict barriers.
The existing approximate watershed remains unchanged. Explicit marker IDs,
validity/ridge planes, global-domain and resource/error contracts are documented
in ADR 0039 and the marker watershed guide.
