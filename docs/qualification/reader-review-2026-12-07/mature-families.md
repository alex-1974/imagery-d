# imagery-d #220 unfamiliar-reader documentation review

Date: 2026-12-07. Reviewer: independent unfamiliar-reader documentation review agent, explicitly authorized by the user. No further delegation.

## Outcome and reviewed states

All five originally reported defects (F1–F5) are confirmed fixed in the regenerated documentation of the isolated `imagery-doc-review` working tree. This is targeted documentation confirmation, not approval of every change in that tree, human acceptance, independent operator acceptance, or a release gate decision.

The requested coverage extension considered all six questions for 49 public families spanning 48 rendered modules. The baseline had documentation coverage gaps beyond the original five findings. Four additional findings F6–F9 remain visible in the confirmation tree. No P1 defect was identified in this documentation review.

Two distinct states are recorded:

* **Baseline:** `/home/alexander/Dokumente/ChatGPT/imagery-open-issues`, commit `6e3f85688de8aa70d8ef92fe4785893ada554b8b`; rendered site `build/ddox/site`. Original probes and expanded family review apply to this state.
* **Targeted confirmation:** `/home/alexander/Dokumente/ChatGPT/imagery-doc-review`, HEAD `f567b2562e49eee19079b42ae11cc98fe03b7ad7` **plus an uncommitted patch**; rendered site `build/ddox/site`. The target is not represented by HEAD alone. Tracked diff SHA-256 at inspection: `e311c7e8049639671f31b010df63d7ab7c79a0cffa052e40d47c2a4c5cf118c4`. `targeted-confirmation.json` records per-page hashes, extracted text and resolved navigation links.

The user reported a successful regenerated 1,633-declaration documentation build. I inspected the supplied generated pages but did not rerun the documentation build/audit or independently certify that declaration count.

## Method and evidence limits

Read `AGENTS.md` and `docs/DDOC-STYLE.md` before the original review, and read the target tree's copies before confirmation. Approach was README/how-to/rendered API first. Source references below identify Ddoc or documented-example locations; no implementation review was performed. Raw following-declaration text accidentally included in rendered examples was treated as a documentation defect, not as implementation evidence.

The workspace QUALITY_GATES evidence tiers mean **Tier 1 consumer package** and **Tier 2 repository/user documentation**; they are not public API maturity labels. This report therefore records distribution/consumer scope separately from family coverage. The public calling-form matrix was used as an inventory aid, not accepted as independent test evidence.

All filesystem writes by this reviewer were under `/tmp/imagery-220-reader`. Existing worktrees, pre-existing untracked files, Git state and GitHub were not written. No commits or messages to other parties were made.

Rendered HTML text, declaration signatures, examples, symbol links and local target files were inspected. There was no browser/CSS visual-theme assessment. The six-question results are family-level judgments based on representative public contracts, not an exhaustive audit of every declaration, overload, enum member or template instantiation. The mechanically exported `*.rendered.txt` files and `rendered-inventory.json` are navigation aids, not proof that every exported symbol page was individually reviewed.

## Original findings and targeted confirmation

### F1 [P2] Published histogram example called a private helper

The final two assertions in the published histogram-matching example called fractionLess, which a public-module consumer cannot resolve. Both compilers rejected the isolated consumer call.

Baseline evidence: [baseline documented assertions](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/source/imagery/analysis/rgb_histogram.d:136).

FIXED. The regenerated example contains only public histogram operations; fractionLess is absent. The actual rendered example was extracted, wrapped in a main function with the documented public import, then compiled and run on DMD floor and LDC latest. Both succeeded.

Confirmation evidence: [corrected example](/home/alexander/Dokumente/ChatGPT/imagery-doc-review/build/ddox/site/imagery/analysis/rgb_histogram/tryRgbHistogramMatchingLut.html:351).

### F2 [P2] Contacts parameter described lengths rather than per-side label-pair events

The parameter said the callback received how long borders were. The public callback receives two labels for each shared horizontal/vertical pixel side; repeated pairs must be aggregated. The baseline probe observed three (1,2) events for a three-side boundary.

Baseline evidence: [baseline parameter text](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/source/imagery/analysis/feature_components.d:396).

FIXED. The rendered parameter now states two nonzero label IDs, one event per shared side, repeated events, aggregation to a pixel-side length and external physical spacing. Existing passing contact probe was not rerun.

Confirmation evidence: [corrected contacts parameter](/home/alexander/Dokumente/ChatGPT/imagery-doc-review/build/ddox/site/imagery/analysis/feature_components/labelComponents.html:367).

### F3 [P2] Package and filter facade pages had no content links to their contracts

The rendered imagery and imagery.analysis.filters pages named operations but contained zero content hyperlinks and no re-export listing. A reader could not follow the named examples from these entry pages.

Baseline evidence: [baseline navigation prose](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/source/imagery/package.d:11); [baseline filter facade](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/source/imagery/analysis/filters.d:2).

FIXED for the reported two pages. imagery has 15 explicit content links and filters has four canonical filter links. All 19 resolve to existing local HTML targets. This does not claim that every thin facade in the package was relinked.

Confirmation evidence: [imagery](/home/alexander/Dokumente/ChatGPT/imagery-doc-review/build/ddox/site/imagery.html); [imagery.analysis.filters](/home/alexander/Dokumente/ChatGPT/imagery-doc-review/build/ddox/site/imagery/analysis/filters.html).

### F4 [P2] Component orientation omitted its angle convention

The contract stated radians and orientationValid but omitted zero axis, rotation direction, canonical interval and undirected-axis meaning. Baseline diagonal probes returned pi/4 and 3pi/4.

Baseline evidence: [baseline orientation Ddoc](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/source/imagery/analysis/feature_components.d:164).

FIXED. The rendered field now specifies [0,pi), positive x at zero, positive rotation toward positive y, clockwise on a downward-y image, and pi-equivalent undirected axes. Existing passing orientation probe was not rerun.

Confirmation evidence: [corrected orientation contract](/home/alexander/Dokumente/ChatGPT/imagery-doc-review/build/ddox/site/imagery/analysis/feature_components/ComponentStatistics.orientation.html:324).

### F5 [P2] I/O how-to omitted whole-image domain of overview target dimensions

The guide recommended openImageBest for a target size without saying those dimensions cover the entire image extent. ROI viewport dimensions passed directly can request an excessively coarse overview; the reference already distinguished this.

Baseline evidence: [baseline guide](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/docs/how-to/image-io.md:4); [reference parameter domain](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/source/imagery/io.d:1102).

FIXED. The guide now explicitly says whole-image extent, supplies a consistent 10000x8000 / 1000x800 ROI / 500x400 display / 5000x4000 whole-image-target example, warns about direct viewport dimensions, and keeps ROI coordinates full-resolution. No new overview or I/O runtime probe was required.

Confirmation evidence: [corrected guide](/home/alexander/Dokumente/ChatGPT/imagery-doc-review/docs/how-to/image-io.md:8).

## Additional findings from completing six-question coverage

These were not part of the five fixes requested for confirmation. They were found in baseline rendered/API documentation and checked for presence in the regenerated confirmation tree. They do not reopen F1–F5. No behavior changes are requested by this documentation report.

### F6 [P2] Rendered opening and SLIC examples contain following-declaration text — OPEN

The opening Example continues through a closing brace, a raw Ddoc block and a closing function declaration/body. The SLIC Example similarly continues into dilate. These are not clean consumer snippets; the latter also exposes an internal helper call through the leaked declaration. Correct example extraction/attachment and regenerate, checking that each Example ends at its intended boundary. No implementation was reviewed and no new compiler probe was run for these malformed snippets.

Evidence: [opening raw Ddoc leak](/home/alexander/Dokumente/ChatGPT/imagery-doc-review/build/ddox/site/imagery/analysis/primitives/opening.html:364); [SLIC raw Ddoc leak](/home/alexander/Dokumente/ChatGPT/imagery-doc-review/build/ddox/site/imagery/analysis/primitives/slic.html:367).

### F7 [P2] Validity copy contract conflicts between the matrix and API reference — OPEN

The contract matrix says tryReadValidity canonicalizes nonzero to 1. Its rendered reference says the array keeps those bytes as they are. Values such as 128 or 255 make these distinct contracts, especially when masks are composed with graded editing operations. Reconcile the guide and authoritative API description against existing behavior. This is a confirmed documentation contradiction, not an independently established claim about which behavior the implementation has.

Evidence: [canonicalization claim](/home/alexander/Dokumente/ChatGPT/imagery-doc-review/docs/raster-operator-contracts.md:15); [preserved-byte claim](/home/alexander/Dokumente/ChatGPT/imagery-doc-review/build/ddox/site/imagery/analysis/raster_adapters/tryReadValidity.html:325).

### F8 [P3] Distribution directs readers to an unlisted fitted-profile API name — OPEN

Distribution recommends fitLuminanceProfile, but the reviewed published module index and callable page expose fitLuminance. There is no fitLuminanceProfile page in that published family. Use the actual public entry-point name and link it; this finding is about discoverability, not a compiler or implementation claim.

Evidence: [Distribution reference](/home/alexander/Dokumente/ChatGPT/imagery-doc-review/build/ddox/site/imagery/analysis/feature_regions/Distribution.html:333); [fitLuminance](/home/alexander/Dokumente/ChatGPT/imagery-doc-review/build/ddox/site/imagery/analysis/feature_regions/fitLuminance.html).

### F9 [P2] Multi-output float derivative contracts omit overlap requirements — OPEN

sobel describes src, gx and gy lengths but does not state whether source/output or gx/gy overlap is supported. gradientMagnitude likewise omits the pairwise relationship of its two output planes. No module-level blanket rule was found on the reviewed primitive page. State the required storage separation or explicitly describe supported overlap. This is a missing caller precondition, not a finding that a particular aliased invocation was executed or produced wrong values.

Evidence: [Sobel parameter table](/home/alexander/Dokumente/ChatGPT/imagery-doc-review/build/ddox/site/imagery/analysis/primitives/sobel.html:342); [gradientMagnitude](/home/alexander/Dokumente/ChatGPT/imagery-doc-review/build/ddox/site/imagery/analysis/primitives/gradientMagnitude.html); [baseline Sobel Ddoc](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/source/imagery/analysis/primitives.d:198).

## Exact scoped module list

All modules below received family-level six-question consideration in this review. A module may participate in several families. New geometric transform, general resize, convolution and threshold APIs were excluded as listed later. The table links baseline rendered module pages; targeted confirmation was deliberately narrower than this baseline coverage.

| Module | Family IDs |
| --- | --- |
| [imagery](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery.html) | R01 |
| [imagery.analysis.canny_worker](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/canny_worker.html) | R04 |
| [imagery.analysis.color_slic](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/color_slic.html) | R12 |
| [imagery.analysis.colour_indices](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/colour_indices.html) | R17 |
| [imagery.analysis.cost_path](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/cost_path.html) | R25 |
| [imagery.analysis.edges](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/edges.html) | R01 |
| [imagery.analysis.execution](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/execution.html) | R27 |
| [imagery.analysis.feature_components](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_components.html) | R10 |
| [imagery.analysis.feature_contracts](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_contracts.html) | R14 |
| [imagery.analysis.feature_evidence](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_evidence.html) | R17 |
| [imagery.analysis.feature_overviews](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_overviews.html) | R18 |
| [imagery.analysis.feature_parameters](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_parameters.html) | R15 |
| [imagery.analysis.feature_regions](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_regions.html) | R14, R16 |
| [imagery.analysis.feature_requests](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_requests.html) | R19 |
| [imagery.analysis.feature_segmentation](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_segmentation.html) | R13 |
| [imagery.analysis.feature_worker32](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_worker32.html) | R20 |
| [imagery.analysis.filters](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/filters.html) | R01 |
| [imagery.analysis.hessian_lines](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/hessian_lines.html) | R23 |
| [imagery.analysis.indices](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/indices.html) | R01 |
| [imagery.analysis.lazy_cost_path](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/lazy_cost_path.html) | R26 |
| [imagery.analysis.morphology](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/morphology.html) | R01 |
| [imagery.analysis.planar_cache](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/planar_cache.html) | R14 |
| [imagery.analysis.primitives](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/primitives.html) | R02, R03, R05, R06, R07 |
| [imagery.analysis.quality](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/quality.html) | R24 |
| [imagery.analysis.raster_adapters](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/raster_adapters.html) | R08 |
| [imagery.analysis.region_graph](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/region_graph.html) | R11 |
| [imagery.analysis.rgb_histogram](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/rgb_histogram.html) | R21 |
| [imagery.analysis.segmentation](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/segmentation.html) | R01 |
| [imagery.analysis.structure_tensor](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/structure_tensor.html) | R22 |
| [imagery.compositing.source_over](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/compositing/source_over.html) | R42 |
| [imagery.io](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/io.html) | R33, R34, R35, R36 |
| [imagery.matching.features](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/matching/features.html) | R28 |
| [imagery.matching.pair](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/matching/pair.html) | R30 |
| [imagery.matching.sift](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/matching/sift.html) | R29 |
| [imagery.materialization](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/materialization.html) | R37 |
| [imagery.mosaic.decoded_tile_mosaic](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/mosaic/decoded_tile_mosaic.html) | R43 |
| [imagery.mosaic.multiresolution](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/mosaic/multiresolution.html) | R45, R46 |
| [imagery.mosaic.overlap_blend](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/mosaic/overlap_blend.html) | R44 |
| [imagery.mosaic.validity_policy](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/mosaic/validity_policy.html) | R47 |
| [imagery.presentation.brightness_contrast](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/presentation/brightness_contrast.html) | R39 |
| [imagery.presentation.exposure_curves](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/presentation/exposure_curves.html) | R40 |
| [imagery.presentation.levels](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/presentation/levels.html) | R38 |
| [imagery.presentation.luminance_stretch](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/presentation/luminance_stretch.html) | R41 |
| [imagery.pyramid.overview_selection](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/pyramid/overview_selection.html) | R48 |
| [imagery.pyramid.source_quality](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/pyramid/source_quality.html) | R49 |
| [imagery.ranges](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/ranges.html) | R31 |
| [imagery.raster_ops](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/raster_ops.html) | R09 |
| [imagery.result](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/result.html) | R32 |

## Six-question checklist for each public family

Questions are reproduced from `docs/DDOC-STYLE.md`:

1. Is its purpose and intended use clear?
2. Are inputs, units, ranges and source encoding explained?
3. Are outputs, validity and failure states explicit?
4. Are ownership, aliasing, lifetime and allocation constraints clear?
5. Are numerical details separated from implementation history?
6. Can a caller use it from its documented import without reading private code?

**A** = adequately answered by reviewed representative documentation. **G** = documented gap/finding. **L** = qualified/limited answer; the limitation is explicit in the cell. All six questions have been considered for every row, including limited/delegated families. An A is not implementation verification or a blanket claim about every overload. Baseline results remain baseline judgments; only F1–F5 were re-reviewed for fixes in the target tree.

### R01 — Package navigation and curated facades

Modules: `imagery`, `imagery.analysis.filters`, `imagery.analysis.edges`, `imagery.analysis.morphology`, `imagery.analysis.segmentation`, `imagery.analysis.indices`.

Representative rendered evidence: [imagery](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery.html); [imagery.analysis.filters](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/filters.html); [imagery.analysis.primitives](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/primitives.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Common processing versus specialized direct imports is explained. |
| Q2 | A: Detailed domains are delegated to canonical operator contracts; the facade is not a second numerical contract. |
| Q3 | A: Status is distinguished from the output image; callers are told to inspect it. |
| Q4 | A: Explicit destinations and stateful workspaces are distinguished; the individual operation owns the storage contract. |
| Q5 | A: The introduction is task-oriented and free of implementation history. |
| Q6 | G at baseline, fixed for the two reported pages in confirmation: F3. Other thin facades were surveyed, not exhaustively repaired or reconfirmed. |

### R02 — Dense smoothing: Gaussian, median, bilateral, guided and DoG

Modules: `imagery.analysis.primitives`.

Representative rendered evidence: [gaussianBlur](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/primitives/gaussianBlur.html); [medianBlur](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/primitives/medianBlur.html); [bilateralFilter](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/primitives/bilateralFilter.html); [guidedFilter](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/primitives/guidedFilter.html); [differenceOfGaussians](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/primitives/differenceOfGaussians.html); [gaussianBlurParallel](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/primitives/gaussianBlurParallel.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Each filter explains its intended effect; guided filtering explicitly describes its one-pass approximation. |
| Q2 | A: Dense shapes, sigma/radius units, range-sigma units and replicated borders are stated. No color/NoData inference is offered. |
| Q3 | A: Size/capacity/parameter failures preserve outputs; parallel execution failure may leave partial writes. |
| Q4 | L: Borrowed input and preallocated destinations are clear, and several allocations are named; allocation/exception details are uneven across convenience overloads. |
| Q5 | A: Support radii and approximation details are caller-facing numerical facts. |
| Q6 | A: Canonical Gaussian/median examples show usable ordinary and UFCS forms; no implementation reading was needed. |

### R03 — Dense derivatives, complete/staged Canny and parallel/preview forms

Modules: `imagery.analysis.primitives`.

Representative rendered evidence: [sobel](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/primitives/sobel.html); [gradientMagnitude](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/primitives/gradientMagnitude.html); [canny](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/primitives/canny.html); [cannyFromGradient](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/primitives/cannyFromGradient.html); [cannyFrontierFromState](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/primitives/cannyFrontierFromState.html); [cannyParallel](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/primitives/cannyParallel.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Derivative, magnitude, thinning, hysteresis and preview roles are distinguished. |
| Q2 | A: Sobel scale/sign, angle units, thresholds and complete-domain connectivity are stated; the no-implicit-blur rule is visible. |
| Q3 | A: Edge-byte values, validation failures and partial parallel failure are described. |
| Q4 | G: Multi-output float edge contracts omit an explicit source/output and output/output overlap rule: F9. Frontier temporary storage is separately described. |
| Q5 | A: Global connectivity is explained as a numerical requirement, not merely an implementation choice. |
| Q6 | A: Canonical derivative example and staged names support documented direct imports; no new execution probe was run. |

### R04 — Prepared complete Canny

Modules: `imagery.analysis.canny_worker`.

Representative rendered evidence: [CannyWorkspace](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/canny_worker/CannyWorkspace.html); [CannyWorkspace.tryRun](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/canny_worker/CannyWorkspace.tryRun.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Prepare once, then run complete-image Canny repeatedly. |
| Q2 | A: Finite f32 inputs, dimensions, thresholds, replicated borders and absence of implicit Gaussian smoothing are stated. |
| Q3 | A: Destination prefix is published only on success; cancellation and errors preserve it. |
| Q4 | A: Noncopyable serial workspace, 14-byte logical payload and allocation-free/nothrow run signature are visible; not independently re-probed. |
| Q5 | A: NMS and global hysteresis requirements are distinct from storage details. |
| Q6 | A: The workspace example shows preparation, success, failure and cancellation through public methods. |

### R05 — Dense byte morphology and compatibility aliases

Modules: `imagery.analysis.primitives`.

Representative rendered evidence: [dilate](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/primitives/dilate.html); [erode](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/primitives/erode.html); [opening](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/primitives/opening.html); [closing](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/primitives/closing.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Min/max morphology and paired opening/closing purposes are clear. |
| Q2 | A: Byte inputs may be grayscale or binary; square radius, replicated edges and zero-radius copying are stated on the primitive family. |
| Q3 | A: Dimensions/capacity and ordinary returned-failure preservation are described. |
| Q4 | L: Base min/max calls require disjoint storage; opening/closing explicitly allocate a temporary plane but do not repeat every overlap/throw detail. |
| Q5 | A: Square-element semantics are separated from implementation history. |
| Q6 | G: The rendered opening example includes the following declaration and raw Ddoc: F6. |

### R06 — Dense scalar segmentation and deprecated component counter

Modules: `imagery.analysis.primitives`.

Representative rendered evidence: [floodFill](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/primitives/floodFill.html); [tryConnectedComponents](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/primitives/tryConnectedComponents.html); [connectedComponents](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/primitives/connectedComponents.html); [slic](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/primitives/slic.html); [watershed](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/primitives/watershed.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Seed fill, four-connected labeling, scalar SLIC and approximate watershed are distinguished. |
| Q2 | A: Seed coordinates/tolerance, nonzero mask membership, spacing and scalar-normalization responsibility are stated. |
| Q3 | A: Background/unresolved labels, zero component count, deprecated ambiguity and status errors are explicit. |
| Q4 | L: Caller destinations are clear; allocation and alias requirements are less complete than in the owned raster contracts. |
| Q5 | L: Main prose states approximation limits; the SLIC example still contains regression-history commentary. |
| Q6 | G: The rendered SLIC example spills into another declaration: F6. Its intended public call is otherwise clear. |

### R07 — Dense normalized-difference and validity-aware band comparison

Modules: `imagery.analysis.primitives`.

Representative rendered evidence: [normalizedDifference](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/primitives/normalizedDifference.html); [normalizedDifferenceValid](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/primitives/normalizedDifferenceValid.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Pixelwise band comparison and the NDVI-style use are explained. |
| Q2 | A: Equal lengths, epsilon, nonnegative-input range qualification, optional validity and alpha-byte meanings are stated. |
| Q3 | A: Zero denominator and invalid-mask NaN are separate conventions; returned validation failure preserves output. |
| Q4 | A: Explicit destination and disjoint-storage requirement are stated; optional arrays are read only. |
| Q5 | A: The formula and validity conventions are described independently of implementation history. |
| Q6 | A: The documented example uses direct public calls and checks the distinct validity behavior. |

### R08 — Raster-to-dense and validity adapters

Modules: `imagery.analysis.raster_adapters`.

Representative rendered evidence: [tryReadPlane](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/raster_adapters/tryReadPlane.html); [tryReadValidity](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/raster_adapters/tryReadValidity.html); [RasterAdapterError](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/raster_adapters/RasterAdapterError.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Hand raster samples to dense-array operators. |
| Q2 | G: The reference says validity bytes are preserved; the contract matrix says nonzero is canonicalized to 1: F7. |
| Q3 | A: Preflight preserves output; tryReadPlane explicitly permits a prefix after sampleFailure, and validity refers to its failure reasons. |
| Q4 | A: Source borrow, caller-owned capacity and no resize are clear; exact arbitrary overlap behavior is not independently qualified. |
| Q5 | A: No development history obscures the layout-neutral task. |
| Q6 | A: A public raster-d setup and UFCS copy example are present; the contradiction needs resolution before callers rely on exact mask bytes. |

### R09 — Owned Gaussian and exact nearest raster adapters

Modules: `imagery.raster_ops`.

Representative rendered evidence: [tryGaussianBlurOwned](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/raster_ops/tryGaussianBlurOwned.html); [tryResizeNearestOwned](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/raster_ops/tryResizeNearestOwned.html); [ImageOperationLimits](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/raster_ops/ImageOperationLimits.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Numeric channel filtering and exact nearest sample selection are clearly separated. |
| Q2 | A: Admitted scalar types, unsigned normalization, ROI origins, radius, center ties, selection versus validity and complete halos are explained. |
| Q3 | A: Independent ROI-local results, no partial owner and named error/cancellation paths are explicit. |
| Q4 | A: Stable synchronous borrows, fresh storage, payload/scratch budgets and escaping allocation/query exceptions are visible. |
| Q5 | A: Mathematical support and sampling rules are separate from implementation history. |
| Q6 | A: Public UFCS composition with named Result owners is documented and independently probed at baseline. |

### R10 — Connected regions, transactions, side contacts and line tracing

Modules: `imagery.analysis.feature_components`.

Representative rendered evidence: [labelComponents](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_components/labelComponents.html); [tryLabelComponentsTransactional](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_components/tryLabelComponentsTransactional.html); [ComponentTransaction](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_components/ComponentTransaction.html); [ComponentStatistics](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_components/ComponentStatistics.html); [traceLabelLines](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_components/traceLabelLines.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Whole-domain labeling, seeded retention, transactional publication and grid line tracing have distinct entry points. |
| Q2 | G at baseline, fixed in confirmation: contact IDs/events and component angle convention, F2/F4. Connectivity, extent and color policy were already explicit. |
| Q3 | A: Canonical IDs, zero exclusion, independent observation validity, partial nontransactional writes and commit/abort behavior are described. |
| Q4 | A: Caller stores/sinks, staging isolation, synchronous borrows, nonthrowing commit/abort and working budget are clear. |
| Q5 | A: Single-link color comparison and fixed-extent identity are explained without development history. |
| Q6 | A: Transactional public example is usable; baseline probes confirmed rollback, repeated contacts and diagonal axis observations. |

### R11 — Owned region graph and merge/query families

Modules: `imagery.analysis.region_graph`.

Representative rendered evidence: [RegionGraph](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/region_graph/RegionGraph.html); [RegionGraphRequest](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/region_graph/RegionGraphRequest.html); [tryBuildRegionGraph](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/region_graph/tryBuildRegionGraph.html); [tryMergeRegionGraph](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/region_graph/tryMergeRegionGraph.html); [RegionDescriptor](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/region_graph/RegionDescriptor.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Build adjacency from finalized labels, then merge and resolve original label lineage. |
| Q2 | A: Connected label requirement, finite observations, matching provenance, pixel-center coordinates and bounds are stated. |
| Q3 | A: Completed versus empty graph, callbackFailure, Error propagation and out-query reset behavior are explicit. |
| Q4 | A: Immutable GC-backed arrays own measurements and do not retain labels or pixels; build/merge budgets exclude provider storage. |
| Q5 | L: Numerical moment/merge rules are clear; some stale wording still mentions a nonexistent published parameter, without changing the visible Result signature. |
| Q6 | A: A substantial public build/query/merge example is present; baseline probe verified an owned graph survives label-buffer changes. |

### R12 — Color SLIC and transactional region graph publication

Modules: `imagery.analysis.color_slic`.

Representative rendered evidence: [tryColorSlic](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/color_slic/tryColorSlic.html); [ColorSlicRequest](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/color_slic/ColorSlicRequest.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Color superpixels, connected cleanup and small-region merging are explained. |
| Q2 | A: Lab D50, finite color bounds, mask exclusion, spacing/compactness and explicit capacities are stated. |
| Q3 | A: Labels/graph publish together on success; abort preserves prior publication; out metrics may change on failure. |
| Q4 | A: Independent scratch/staging stores, stable readers, synchronous transaction and work/result budgets are visible. |
| Q5 | A: Clustering/cleanup/tie policy is described as mathematical behavior. |
| Q6 | A: Direct imports and request-first invocation are discoverable; this review did not execute color SLIC. |

### R13 — Source-to-component and Canny-component adapters

Modules: `imagery.analysis.feature_segmentation`.

Representative rendered evidence: [imageComponents](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_segmentation/imageComponents.html); [cannyComponents](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_segmentation/cannyComponents.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Produce readers for general labeling rather than an already-published segmentation. |
| Q2 | A: Scalar versus OKLab observations and eight-connected seeded Canny policy are stated; thresholds require 0 < low <= high. |
| Q3 | A: Returned reader/state meanings are explained and validation throws are named for Canny. |
| Q4 | L: Returned callbacks necessarily depend on Source/provider lifetime; the Source contract supplies that obligation, but adapter pages could repeat it. |
| Q5 | A: Color-distance and Canny semantics are separated from implementation history. |
| Q6 | A: The scalar adapter has a small public example; Canny composition is described in prose. |

### R14 — Feature engine, descriptors, source identity and cache metrics

Modules: `imagery.analysis.feature_regions`, `imagery.analysis.feature_contracts`, `imagery.analysis.planar_cache`.

Representative rendered evidence: [Source](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_regions/Source.html); [Engine](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_regions/Engine.html); [Value](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_regions/Value.html); [FeatureDescriptor](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_regions/FeatureDescriptor.html); [FeatureChannel](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_contracts/FeatureChannel.html); [PlanarCacheMetrics](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/planar_cache/PlanarCacheMetrics.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Reuse prepared source reads and local feature tiles; descriptor queries select appropriate access/output forms. |
| Q2 | A: RGB8 versus scalar encoding, source revision/grid/band/unit/level, parameters, halo and per-channel descriptor units are visible. |
| Q3 | A: Numeric validity, orientation validity and f32 range failure are distinct; delivered tiles remain delivered after later exceptions. |
| Q4 | A: Source provider lifetime, callback-only engine borrows, cache budgets and allocation counters are explained; deep DIP1000 nonescape is not promised. |
| Q5 | A: Cache identity and precision requirements are caller-facing facts rather than project history. |
| Q6 | A: The guide and Source example support direct imports; baseline engine probe exercised scalar validity. Strict direct-source scope diagnostics remain a separate limit. |

### R15 — Feature parameter families

Modules: `imagery.analysis.feature_parameters`.

Representative rendered evidence: [imagery.analysis.feature_parameters](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_parameters.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Typed parameters configure the corresponding feature or shared FeatureViewParams request. |
| Q2 | A: Pixel radii, axial angles, wavelength/support ratios, minimum valid counts and CLAHE ranges are specified. |
| Q3 | A: Usable defaults and pre-read validation exceptions are described. |
| Q4 | A: Copyable settings own no source/cache/scratch; they affect cache identity, not ownership. |
| Q5 | L: Most constraints are mathematical; a few default descriptions still use milestone vocabulary. |
| Q6 | A: The matching parameter types and request interfaces are named; not every parameter combination was independently instantiated. |

### R16 — Distributions, fitted luminance normalization and exposure comparison

Modules: `imagery.analysis.feature_regions`.

Representative rendered evidence: [Distribution](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_regions/Distribution.html); [LuminanceProfile](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_regions/LuminanceProfile.html); [fitLuminance](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_regions/fitLuminance.html); [matchExposure](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_regions/matchExposure.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Fit one source-bound profile, reuse it across ROIs, or map its bounds onto a reference profile. |
| Q2 | A: Linear luminance, nearest-rank percentiles, analysis extent and source/profile compatibility are explained. |
| Q3 | A: Empty/constant distributions are unusable; check usable before applying a profile. |
| Q4 | A: Profiles retain value/provenance metadata; output tile slices borrow engine storage. |
| Q5 | A: Numerical profile validity is separated from source revision/cache identity. |
| Q6 | G: Distribution points readers to the unlisted fitLuminanceProfile name instead of the published fitLuminance entry: F8. |

### R17 — Spectral-band, region-shape and RGB chromaticity evidence

Modules: `imagery.analysis.feature_evidence`, `imagery.analysis.colour_indices`.

Representative rendered evidence: [spectralRegions](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_evidence/spectralRegions.html); [SpectralValue](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_evidence/SpectralValue.html); [RgbIndices](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/colour_indices/RgbIndices.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Explicit band comparisons and color/shape measurements are distinguished from object classifications. |
| Q2 | A: Role-validated reflectance, alignment, declared scalar domains, encoded/linear RGB and units are explained. |
| Q3 | A: Separate spectral validity and black-pixel chromaticity validity prevent zero from silently meaning invalid. |
| Q4 | A: Spectral sink samples are synchronous borrows; scalar records are values; Source lifetime remains required. |
| Q5 | A: Formula/domain requirements appear without implementation history. |
| Q6 | A: Direct imports and public spectral/region/color entry points are discoverable; no additional numerical probe was run. |

### R18 — Feature overview selection and resampled Source views

Modules: `imagery.analysis.feature_overviews`.

Representative rendered evidence: [selectFeatureOverview](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_overviews/selectFeatureOverview.html); [resampleFeatureSource](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_overviews/resampleFeatureSource.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Choose supplied resolution or construct a reader over the same extent. |
| Q2 | A: Finest-to-coarsest extent, opaque level ID, scalar-only interpolation and reduction-only area mode are stated. |
| Q3 | A: Strict contributor validity and invalid-request exceptions are visible. |
| Q4 | A: Returned Source reads through input; keep provider/backing alive. At-most-four-source-sample working reads are described. |
| Q5 | A: Sampling and ROI partition semantics are separated from implementation history. |
| Q6 | A: Public source/UFCS example is present; new-source lifetime is explained without private code. |

### R19 — Cooperative feature request queue

Modules: `imagery.analysis.feature_requests`.

Representative rendered evidence: [FeatureRequests](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_requests/FeatureRequests.html); [FeatureRequests.submit](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_requests/FeatureRequests.submit.html); [FeatureRequests.pump](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_requests/FeatureRequests.pump.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Submit shared jobs and advance them from one event loop. |
| Q2 | A: Tile limits, feature/parameter compatibility, priority and complete requested-tile delivery are specified. |
| Q3 | A: Token zero is queue-full rather than validation failure; cancellation and failure callbacks are distinguished. |
| Q4 | A: Sources/callbacks are retained until processing; success data is borrowed. Pump is synchronous and must not be reentered. |
| Q5 | A: Sharing and scheduling requirements are task-facing, with no numerical history mixed in. |
| Q6 | A: Public submit/pump example is present; callback exception fan-out edge cases were not independently executed. |

### R20 — Prepared float32 feature worker and borrowed planes

Modules: `imagery.analysis.feature_worker32`.

Representative rendered evidence: [Float32FeatureWorker](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_worker32/Float32FeatureWorker.html); [Float32FeatureWorker.tryEvaluate](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/feature_worker32/Float32FeatureWorker.tryEvaluate.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Prepare capacity once and evaluate supplied tile-plus-halo windows. |
| Q2 | A: Float/double windows, complete halo, numeric input domains, masks and normalized Gaussian32 opt-in are explicit. |
| Q3 | A: Request failure resets the out record but preserves prior buffers; invalid math, direction and float overflow use separate masks. |
| Q4 | A: Noncopyable serial workspace, no input/output alias, borrow invalidation and prepared allocation-free evaluation are documented. |
| Q5 | A: Approximate f32 arithmetic is separated from ordinary f64 preparation. |
| Q6 | A: Public withPlane evaluation example respects the borrow boundary; no new worker runtime probe was run. |

### R21 — RGB histograms, cumulative/percentile/equalization and matching LUTs

Modules: `imagery.analysis.rgb_histogram`.

Representative rendered evidence: [imagery.analysis.rgb_histogram](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/rgb_histogram.html); [tryRgbHistogramMatchingLut](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/rgb_histogram/tryRgbHistogramMatchingLut.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Measure encoded-byte distributions and derive explicit lookup tables. |
| Q2 | A: Exact RGB8 order, stored-byte domain, mask membership, percentile ranks and LUT channel indexing are specified. |
| Q3 | A: Empty/malformed histogram errors and constant-channel identity behavior are described. |
| Q4 | A: Records/LUTs are values; derived operations allocate no storage, and source/mask borrows are synchronous. |
| Q5 | A: Exact integer count/rank rules are separated from implementation history. |
| Q6 | G at baseline, fixed in confirmation: F1. The actual corrected rendered example compiled and ran through the documented public import on both compilers. |

### R22 — Structure tensor

Modules: `imagery.analysis.structure_tensor`.

Representative rendered evidence: [structureTensor](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/structure_tensor/structureTensor.html); [StructureTensorParams](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/structure_tensor/StructureTensorParams.html); [TensorWorkspace](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/structure_tensor/TensorWorkspace.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Gradient-normal orientation, coherence and energy are distinguished from line tangent. |
| Q2 | A: Pixel scales/halo, finite samples, angle interval, replicated borders and squared energy units are specified. |
| Q3 | A: Orientation-valid mask, isotropy/zero-energy behavior and extreme finite energy overflow are visible. |
| Q4 | A: Reusable reservation, shared scratch-copy limitation, disjoint buffers and validation before writes are documented. |
| Q5 | A: Mathematical derivative conventions and precision are separated from history. |
| Q6 | A: Public ramp and shape-aware reservation examples are present; no independent numerical rerun was performed. |

### R23 — Hessian line-response families

Modules: `imagery.analysis.hessian_lines`.

Representative rendered evidence: [hessianLineResponse](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/hessian_lines/hessianLineResponse.html); [HessianLineParams](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/hessian_lines/HessianLineParams.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Multiscale line strength, tangent direction and winning Gaussian scale are distinguished. |
| Q2 | A: Strictly increasing sigma bounds, polarity, halo, response units and replicated edges are described. |
| Q3 | A: Scale/polarity ties, zero response, invalid orientation and possible f32 overflow are explicit. |
| Q4 | A: Workspace reservation, disjoint arrays, no evaluation allocation and validation exceptions are stated. |
| Q5 | A: Formula provenance is separate from task introduction and parameter contracts. |
| Q6 | A: Public constant-image and line examples use declared workspaces; numerical formulas were not revalidated. |

### R24 — Scalar region quality

Modules: `imagery.analysis.quality`.

Representative rendered evidence: [tryRegionQuality](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/quality/tryRegionQuality.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Measure noise/detail without inventing scene-quality thresholds. |
| Q2 | A: Minimum 3x3 finite stencils, dense shape and source/squared-source/cycles-per-pixel units are given. |
| Q3 | A: Empty finite support and size/scratch failures are distinct; zero measurements can be valid. |
| Q4 | A: Caller double scratch is disjoint and may be reordered; the operation is nothrow/nogc and allocates no storage. |
| Q5 | A: Numerical measurements are separated from application interpretation. |
| Q6 | A: Public constant/ramp examples and explicit error examples support direct use. |

### R25 — Eager geometric cost paths

Modules: `imagery.analysis.cost_path`.

Representative rendered evidence: [CostPath](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/cost_path/CostPath.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Copy costs, incrementally settle targets and recover global-index paths. |
| Q2 | A: Nonnegative costs, blocked NaN/+infinity, connectivity and geometric step/cost units are explicit. |
| Q3 | A: Default exhausted state, unsettled distance, path sizing, short-buffer preservation and reset behavior are explained. |
| Q4 | A: Cost copy ownership, noncopyable serial search, reservation and allocation-free reset/query phases are stated. |
| Q5 | A: Edge-weight math and epoch invalidation are distinct from storage implementation notes. |
| Q6 | A: A public multi-target example is present; baseline Source example also demonstrates engine-to-path composition. |

### R26 — Lazy geometric cost paths

Modules: `imagery.analysis.lazy_cost_path`.

Representative rendered evidence: [LazyCostPath](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/lazy_cost_path/LazyCostPath.html); [PathSearchError](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/lazy_cost_path/PathSearchError.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Evaluate only touched costs within a bounded search window. |
| Q2 | A: Stable per-epoch cost function, coordinates, nonnegative values, capacity and step semantics are described. |
| Q3 | A: Invalid coordinate reset versus blocked/negative-cost epoch invalidation is distinguished; partial answers are not published. |
| Q4 | A: Copied provider functor, noncopyable serial state, per-epoch cache and explicit storage accounting are visible. |
| Q5 | A: Provider revision/epoch requirements precede secondary heap/storage notes. |
| Q6 | A: Public cost-functor example is usable; no new path runtime probe was run. |

### R27 — Region/tile execution and validated plane copying

Modules: `imagery.analysis.execution`.

Representative rendered evidence: [parallelTiles](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/execution/parallelTiles.html); [copyRoi](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/execution/copyRoi.html); [PlaneWindow](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/analysis/execution/PlaneWindow.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Separate writable tile core, input halo and validated dense copy tasks. |
| Q2 | A: Pixel ROI coordinates, byte strides, worker/chunk units and window-local copy coordinates are stated. |
| Q3 | A: Executor completion/rejection and no-write copy preflight failures are distinguished. |
| Q4 | A: Concurrent disjoint-core callbacks, completion barrier, borrowed withPlane window and disabled unchecked-pointer copy are explicit. |
| Q5 | A: Safety/halo obligations are separated from compatibility migration notes. |
| Q6 | A: Public raster-d borrow/copy example is present; thread failure behavior was not independently injected. |

### R28 — Immutable imported local features

Modules: `imagery.matching.features`.

Representative rendered evidence: [LocalFeatures](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/matching/features/LocalFeatures.html); [tryLocalFeaturesOwned](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/matching/features/tryLocalFeaturesOwned.html); [MatchLimits](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/matching/features/MatchLimits.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Import reusable source-independent SIFT descriptor snapshots. |
| Q2 | A: 128-float nonnegative unit-L2 descriptors, keypoint units/ranges, domain limits and recipe identity are specified. |
| Q3 | A: Empty initialized snapshot differs from default; ref output is preserved on failure. |
| Q4 | A: Inputs are copied; immutable GC slices share ownership, and budgets/cancellation exceptions are explicit. |
| Q5 | A: Recipe identity is separated from algorithm/source provenance claims. |
| Q6 | A: Public import and baseline lifetime/matching probe require no native dependency. |

### R29 — Optional native SIFT extraction

Modules: `imagery.matching.sift`.

Representative rendered evidence: [trySiftOwned](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/matching/sift/trySiftOwned.html); [SiftParameters](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/matching/sift/SiftParameters.html); [SiftWorkspace](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/matching/sift/SiftWorkspace.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Opt-in extraction is distinguished from dependency-free feature import and pair matching. |
| Q2 | A: One-plane u8/normalized f32, quantization, source-coordinate ROI/keypoints, caps and complete validity support are explicit. |
| Q3 | A: backendUnavailable/default builds, native failures and preserved output versus mutable workspace are described. |
| Q4 | A: Independent snapshot ownership, noncopyable serial workspace, native pyramid budget exclusion and cancellation checkpoints are clear. |
| Q5 | A: Independent ROI octave/border behavior and fixed recipe parameters are separated from history. |
| Q6 | A for documentation route: OpenCV setup/import/configuration is stated. L for execution: native backend was not installed or run by this review. |

### R30 — Local-feature pair verification and crop geometry

Modules: `imagery.matching.pair`.

Representative rendered evidence: [tryMatchLocalFeatures](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/matching/pair/tryMatchLocalFeatures.html); [PairParameters](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/matching/pair/PairParameters.html); [PairEvidence](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/matching/pair/PairEvidence.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Locate a query crop in an original; abstention and catalog ambiguity are separate. |
| Q2 | A: Identical recipe, strict ratio/mutual rules, positive uniform scale plus translation and residual/span units are stated. |
| Q3 | A: Success may mean insufficientEvidence/noMatch; geometry requires matched; failure preserves ref evidence. |
| Q4 | A: Immutable shared snapshots/evidence, synchronous callbacks and explicit comparisons/work/result caps are visible. |
| Q5 | A: Evidence is not a probability; unsupported geometry and finite model limits are explicit. |
| Q6 | A: Public imported-descriptor example and baseline translated-grid probe passed on both compilers. |

### R31 — Samples, rows, tiles, retained ranges and finite range copying

Modules: `imagery.ranges`.

Representative rendered evidence: [ImageSamples](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/ranges/ImageSamples.html); [tryRetainImageSamples](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/ranges/tryRetainImageSamples.html); [withImageSamples](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/ranges/withImageSamples.html); [tryCopyImageSamples](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/ranges/tryCopyImageSamples.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Traverse one raw channel with Phobos algorithms, borrow or retain deliberately. |
| Q2 | A: Raw sample types, ROI coordinates, clipped tiles and finite matching-type InputRanges are specified. |
| Q3 | A: Empty ranges, factory failure preservation and known/unknown-length copy-prefix failure are explicit. |
| Q4 | A: Callback expiration, whole-backing retention, independent cursors, non-atomic owners and unread-input overlap rule are visible. |
| Q5 | A: Traversal is not implicit resampling, color conversion or a lazy spatial pipeline. |
| Q6 | A: Documented direct import and UFCS examples are usable; baseline probes confirmed coordinates, retained ownership and failure prefixes. |

### R32 — Result status and retained owner extraction

Modules: `imagery.result`.

Representative rendered evidence: [imagery.result](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/result.html); [ImageOpResult](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/result/ImageOpResult.html); [ImageOpError](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/result/ImageOpError.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Report success/failure independently of the destination image. |
| Q2 | A: Status versus value aliases and operation-specific error categories are described. |
| Q3 | A: Default Result is empty; ImageOpError default is not successful execution; ordinary validation and partial execution failures differ. |
| Q4 | A: Owning Results should be named; extract a retained owner with value(). General carrier copying remains constrained by the qualified upstream boundary. |
| Q5 | L: Core status docs are task-oriented; result-ownership.md is intentionally a detailed compiler-evidence note and should not be mistaken for an introductory tutorial. |
| Q6 | A: Public member usage is shown in guides; baseline probe checked empty status and retained-owner lifetime. |

### R33 — Image opening and overview selection through I/O

Modules: `imagery.io`.

Representative rendered evidence: [openImage](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/io/openImage.html); [openImageBest](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/io/openImageBest.html); [ImageOpenResult](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/io/ImageOpenResult.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Open a full-resolution or selected-overview region from a path/URL. |
| Q2 | G at baseline, fixed in confirmation: whole-image target dimensions and ROI example, F5. Reference already stated TIFF-only reading. |
| Q3 | A: ImageOpenResult.ok is required; default is not a completed decode, and unsupported formats are named. |
| Q4 | A: Decoder-retained storage is distinguished from independent materialization; providers may propagate exceptions. |
| Q5 | A: Read-plan/sample-grid mapping is separated from format limitations and application geography. |
| Q6 | A: The guide plus API signatures support opened.image.region handoff; baseline TIFF ROI/ownership probe passed. No network run. |

### R34 — Writer forwards and upstream contract boundary

Modules: `imagery.io`.

Representative rendered evidence: [imagery.io](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/io.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Explicit TIFF/PNG/JPEG writer forwards are identified. |
| Q2 | L: Exact writer layout/format/metadata inputs are delegated to version-qualified imageio links, not reproduced here. |
| Q3 | L: ImageWriteResult/error names are identified; upstream publication/error semantics were not independently reviewed. |
| Q4 | L: Ownership and sink behavior remain upstream; no new imagery wrapper guarantee is inferred. |
| Q5 | A: The facade clearly separates its responsibility from upstream writer implementation. |
| Q6 | L: Imports and upstream source links are discoverable, but no writer consumer was compiled. This is a declared review boundary, not a fully confirmed upstream family. |

### R35 — Raw/native component copies and decoder-plane inspection

Modules: `imagery.io`.

Representative rendered evidence: [materializeUbyte](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/io/materializeUbyte.html); [materializeUshort](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/io/materializeUshort.html); [materialize](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/io/materialize.html); [visitNativePlanes](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/io/visitNativePlanes.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Choose independent raw/native copies or synchronous decoder-plane inspection. |
| Q2 | A: Tight planar/interleaved layouts, native-host u16 bytes and component-grid policies are explained. |
| Q3 | A: Result errors, rejected consumer and native-copy versus interpolated-byte output are distinguished. |
| Q4 | A: Copied outputs retain no decoder samples; inspection expires with callback and deep nested-slice escape is not compiler-proved. |
| Q5 | A: Native geometry is preserved independently of unsupported color interpretation. |
| Q6 | A: Public materialization signatures are usable; baseline u8 ROI copy survived decoder release. u16/native inspection were docs-only. |

### R36 — YCbCr-to-RGB array/owned materialization and wrappers

Modules: `imagery.io`.

Representative rendered evidence: [tryMaterializeRgbOwned](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/io/tryMaterializeRgbOwned.html); [materializeRgb](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/io/materializeRgb.html); [OwnedRgbMaterialization](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/io/OwnedRgbMaterialization.html); [materializeRgbFloatRaster](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/io/materializeRgbFloatRaster.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Convert explicitly described components into encoded-sRGB values with independent ownership. |
| Q2 | A: Explicit matrix/range/transfer/primaries/bit-depth/roles/geometry, upsampling and output representation are required. |
| Q3 | A: Missing/conflicting/unsupported facts are separate errors; float preserves extended values and byte output clips/quantizes. |
| Q4 | A: Independent ROI-local raster and copied source facts, exact new-pixel budget and no retained decoder samples are documented. |
| Q5 | A: Numeric storage versus transfer encoding is explicit; geometry corrections/evidence live in the detailed guide. |
| Q6 | A for docs: public spec/UFCS example exists. L for validation: this review did not run the RGB conversion fixture suite or wrapper projection matrix. |

### R37 — Compile-time component, geometry and output policies

Modules: `imagery.materialization`.

Representative rendered evidence: [ValidatedMaterializationSpec](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/materialization/ValidatedMaterializationSpec.html); [LinearFloatOutput](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/materialization/LinearFloatOutput.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Compose explicit model, interpolation and output choices. |
| Q2 | A: Component counts/roles, color policy and sample/clipping types are documented. |
| Q3 | A: Invalid template combinations are rejected; runtime source-fact failures belong to the materializer. |
| Q4 | A: Policy types own no runtime pixel storage. |
| Q5 | A: LinearFloatOutput is explicitly a numeric-storage name, not transfer decoding. |
| Q6 | A: A public compile-time example demonstrates policy composition; no independent policy-instantiation matrix was run. |

### R38 — Owned Levels

Modules: `imagery.presentation.levels`.

Representative rendered evidence: [tryLevelsOwned](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/presentation/levels/tryLevelsOwned.html); [Levels](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/presentation/levels/Levels.html); [LevelsError](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/presentation/levels/LevelsError.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Adjust black/white/gamma on explicitly selected channels. |
| Q2 | A: Supported scalar types, normalized unsigned samples, finite settings, ROI and full-source graded edit mask are specified. |
| Q3 | A: Default settings invalid, default Result empty and returned failure without a new owner are explicit. |
| Q4 | A: Stable borrowed input, independent ROI-local float result and exact new-pixel budget are clear; allocation can escape. |
| Q5 | A: Formula/domain/alpha obligations precede storage proof details. |
| Q6 | A: Complete tutorial and public examples work without private code; baseline probe confirmed the selected ROI and retained output. |

### R39 — Scalar/owned brightness and contrast

Modules: `imagery.presentation.brightness_contrast`.

Representative rendered evidence: [BrightnessContrast](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/presentation/brightness_contrast/BrightnessContrast.html); [tryBrightnessContrastOwned](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/presentation/brightness_contrast/tryBrightnessContrastOwned.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Shift brightness and scale distance from midpoint 0.5. |
| Q2 | A: Parameter limits, integer normalization, f32/nonfinite pass-through, affected planes and graded mask are stated. |
| Q3 | A: Invalid .init settings, scalar failure and owned Result errors are distinct. |
| Q4 | A: Independent float owner, borrowed source/mask and payload/metadata allocation limits are visible. |
| Q5 | A: Numeric adjustment does not imply color/alpha interpretation. |
| Q6 | A: Public scalar and multichannel examples are present; docs-only in this review. |

### R40 — Scalar/owned exposure and piecewise-linear curves

Modules: `imagery.presentation.exposure_curves`.

Representative rendered evidence: [Exposure](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/presentation/exposure_curves/Exposure.html); [tryExposureOwned](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/presentation/exposure_curves/tryExposureOwned.html); [tryCurvesOwned](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/presentation/exposure_curves/tryCurvesOwned.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Stops-based scaling and control-point curve mapping are separate. |
| Q2 | A: Stop limits, point ordering/domain, unsigned normalization, selected planes and graded masks are described. |
| Q3 | A: Invalid NaN defaults and nonfinite-sample/parameter failures are named; scalar aliases retain bool/out contracts. |
| Q4 | A: Source/point borrows and independent float owners are explicit; metadata allocation exceptions may propagate. |
| Q5 | A: Formula and clipping behavior are separate from history. |
| Q6 | A: Public aliases link canonical operations and scalar examples are present; docs-only, no new numerical run. |

### R41 — Owned RGB luminance stretch

Modules: `imagery.presentation.luminance_stretch`.

Representative rendered evidence: [tryRgbLuminanceStretchOwned](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/presentation/luminance_stretch/tryRgbLuminanceStretchOwned.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Estimate relative-luminance bounds and stretch RGB while scaling channels together in linear light. |
| Q2 | A: Encoded sRGB8 input, XYZ-D65 Y bins, nearest ranks, estimation-only selection and clipping policies are explicit. |
| Q3 | A: Constant/black handling, out-of-gamut failure and encoded-sRGB float output are described. |
| Q4 | A: Fresh ROI-local owner, payload-only budget, worker semantics and allocation exceptions are visible. |
| Q5 | A: Quantization and float/table precision are identified as numerical limits, not release history. |
| Q6 | A: Public owned-result example is present; no independent stretch accuracy or parallel run was repeated. |

### R42 — Scalar and owned RGBA source-over/blend modes

Modules: `imagery.compositing.source_over`.

Representative rendered evidence: [imagery.compositing.source_over](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/compositing/source_over.html); [tryRgbaSourceOverOwned](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/compositing/source_over/tryRgbaSourceOverOwned.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Blend-channel math, source-over and validity-aware contributor selection are distinguished. |
| Q2 | A: Normalized samples, explicit straight/premultiplied association, no transfer conversion and alpha-zero behavior are stated. |
| Q3 | A: Scalar bool/out operations differ from raster Result errors; NoData is independent of transparency. |
| Q4 | A: Raster inputs are borrowed; result storage is independent and budgeted; metadata allocation exceptions may escape. |
| Q5 | A: Unknown-enum limitation and premultiplied range qualification are visible rather than hidden behind generic compositing language. |
| Q6 | A: Canonical aliases and public scalar/raster routes are discoverable; no new compositing runtime probe. |

### R43 — Regular decoded RGBA tile mapping

Modules: `imagery.mosaic.decoded_tile_mosaic`.

Representative rendered evidence: [tryMapNearestRgbaTilesOwned](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/mosaic/decoded_tile_mosaic/tryMapNearestRgbaTilesOwned.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Join a complete tile grid, crop a canvas ROI and select nearest raw samples. |
| Q2 | A: Grid order/origins, equal tile sizes, RGBA association and exact rational output dimensions are stated. |
| Q3 | A: New owner versus named layout/grid/budget failure is clear. |
| Q4 | A: Tile borrows are synchronous and output owns independent storage; budget excludes allocator overhead. |
| Q5 | A: Raw copying is explicitly distinct from color conversion. |
| Q6 | A: Direct tile-first API is discoverable; docs-only, no new mapping runtime test. |

### R44 — Linear-light RGB overlap blending

Modules: `imagery.mosaic.overlap_blend`.

Representative rendered evidence: [tryBlendLinearSrgbOverlapOwned](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/mosaic/overlap_blend/tryBlendLinearSrgbOverlapOwned.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Blend aligned RGB images with explicit source weights. |
| Q2 | A: Encoded sRGB8, linear-light mixing, weight endpoints, same-grid mask and ROI are explicit. |
| Q3 | A: Output-local origin and Result error route are stated. |
| Q4 | A: Borrowed inputs and independently owned output with payload budget are clear; broad OOM recovery is not inferred. |
| Q5 | A: Color-domain math is separated from implementation history. |
| Q6 | A: Public raster/weight setup and UFCS example are present; docs-only in this review. |

### R45 — Owned registered multiresolution mosaic

Modules: `imagery.mosaic.multiresolution`.

Representative rendered evidence: [tryAssembleMosaicOwned](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/mosaic/multiresolution/tryAssembleMosaicOwned.html); [MosaicRequest](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/mosaic/multiresolution/MosaicRequest.html); [MosaicSource](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/mosaic/multiresolution/MosaicSource.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Assemble already registered sources; no reprojection or hidden scheduling. |
| Q2 | A: Full target-grid size, ROI, source levels, straight sRGB RGBA8, filter rules, validity and quality identities are stated. |
| Q3 | A: Missing tiles yield explicit NoData; callback Exceptions become status while Errors propagate; no partial frame returned. |
| Q4 | A: Frame retains independent pixels/immutable provenance, not providers; explicit work/tap/read/result budgets exclude provider allocations. |
| Q5 | A: Sampling/alpha/validity requirements are distinct from memory implementation notes. |
| Q6 | A: Public missing-tile example exists; owned-frame numerical assembly was not independently rerun. |

### R46 — Scoped mosaic display workspace

Modules: `imagery.mosaic.multiresolution`.

Representative rendered evidence: [MosaicDisplayWorkspace](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/mosaic/multiresolution/MosaicDisplayWorkspace.html); [MosaicDisplayWorkspace.tryVisit](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/mosaic/multiresolution/MosaicDisplayWorkspace.tryVisit.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Reuse private output storage and deliver a complete frame to a synchronous display callback. |
| Q2 | A: Same explicit source/grid/filter inputs as owned assembly; display info may be retained separately. |
| Q3 | A: Failed assembly does not call consumer; rejection/Exception have named statuses and metrics may still change. |
| Q4 | A: Noncopyable serial/nonreentrant workspace; pixel views expire on callback return, with no owner supplied. |
| Q5 | A: Allocation reuse is distinguished from caching image content. |
| Q6 | A: Public example and baseline probe verified missing-source masks, output reuse and cancellation-before-consumer. |

### R47 — Quality weights and validity decisions

Modules: `imagery.mosaic.validity_policy`.

Representative rendered evidence: [tryQualityWeights](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/mosaic/validity_policy/tryQualityWeights.html); [tryResolveValidity](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/mosaic/validity_policy/tryResolveValidity.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Separate normalized contributor weights from per-pixel validity decisions. |
| Q2 | A: Coverage/quality/preference bounds, invalid contributor policy and byte-weight direction are specified. |
| Q3 | A: Malformed/no-positive-weight failure writes nothing; neither-valid decision preserves ref output. |
| Q4 | A: No allocation; destination capacity/disjointness and value-only decisions are explicit. |
| Q5 | A: Underflow/range reduction limits are numerical qualifications, not application ranking claims. |
| Q6 | A: Public examples show independent validity and proportional weights; no new runtime probe. |

### R48 — Overview resolution selection

Modules: `imagery.pyramid.overview_selection`.

Representative rendered evidence: [trySelectOverviewLevel](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/pyramid/overview_selection/trySelectOverviewLevel.html); [OverviewSelection](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/pyramid/overview_selection/OverviewSelection.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Pick the coarsest supplied same-extent level meeting a target. |
| Q2 | A: Whole-extent target counts and monotone nonduplicate level dimensions are explicit. |
| Q3 | A: Fallback index and avoidsUndersampling flag distinguish selection from adequate resolution. |
| Q4 | A: Borrowed level records, value Result and no allocation are stated. |
| Q5 | A: Sampling adequacy is separate from quality/source ranking. |
| Q6 | A: Public example and baseline selection probe passed; arbitrary pyramid geometries were not revalidated. |

### R49 — Eligible source quality selection

Modules: `imagery.pyramid.source_quality`.

Representative rendered evidence: [trySelectSourceQuality](/home/alexander/Dokumente/ChatGPT/imagery-open-issues/build/ddox/site/imagery/pyramid/source_quality/trySelectSourceQuality.html).

| Question | Assessment |
| --- | --- |
| Q1 | A: Choose among explicit caller scores, not scores inferred from pixels. |
| Q2 | A: Eligibility, finite scores and deterministic first-item ties are specified. |
| Q3 | A: Empty/no-eligible/invalid-score errors and winner index are distinct. |
| Q4 | A: Read-only candidate slice and allocation-free value result are clear. |
| Q5 | A: Application-specific quality interpretation is kept separate from selection math. |
| Q6 | A: Direct source-list selection API is usable; docs-only, no new runtime test. |

## Probe results and reproduction

All original probes were independently authored as ordinary public consumers in this `/tmp` directory. They were not repository test fixtures and were not committed. Original successful probes were **not rerun during the report/confirmation follow-up**. The only fresh compile/run during confirmation was the corrected previously failing rendered histogram example.

Compilers:

* DMD floor: `/home/alexander/dlang/dmd-2.111.0/linux/bin64/dmd`, DMD 2.111.0.
* LDC latest available: `/home/alexander/dlang/ldc-1.43.0/bin/ldc2`, LDC 1.43.0, DMD frontend 2.113.0, LLVM 22.1.8.

Ordinary debug/assertion-enabled direct-source compilation used `-i -g`; DMD additionally used `-de`. I/O used the public `imageio_io` version condition. Outputs/object files stayed in `/tmp`. Local package sources used raster-d 0.5.5, color-d 0.4.0, error-d 0.4.2, imageio-d 0.1.1, transport-d 0.2.1, compression-d 0.3.0, containers-d 0.3.1, mir-algorithm 3.22.5 and mir-core 1.7.4. No global DUB registration or dependency changes were made.

| Program | DMD floor | LDC latest | Meaning |
| --- | --- | --- | --- |
| `core_probe.d` | compile 0 / run 0 | compile 0 / run 0 | Reversed strides; Gaussian ROI/whole equivalence; normalized-domain rejection; nearest tie; Levels owner lifetime; range coordinates/retention/failure prefixes; component transaction rollback; graph independence; feature validity; imported pair fit and failure preservation; histogram self-match; overview index; empty Result. |
| `io_probe.d` | compile 0 / run 0 | compile 0 / run 0 | TIFF crop to independent u8 raster; decoder reset does not invalidate output; PNG/JPEG return unsupportedFormat. |
| `contact_probe.d` | compile 0 / run 0 | compile 0 / run 0 | Three side contacts produce three `(1,2)` callback events. |
| `display_probe.d` | compile 0 / run 0 | compile 0 / run 0 | Missing-source validity, scoped callback, output-buffer reuse and cancellation before callback. |
| `orientation_probe.d` | compile 0 / run 0 | compile 0 / run 0 | Down-right/up-right three-pixel axes produce pi/4 and 3pi/4 with valid orientation. |
| `histogram_example_negative.d` | expected compile 1 | expected compile 1 | Baseline private `fractionLess` call is undefined to a public-import consumer. This intentionally remains a negative probe, even after documentation is corrected. |
| `histogram_rendered_fixed.d` | compile 0 / run 0 | compile 0 / run 0 | The actual corrected generated histogram example, wrapped with the public module import and main, confirms F1 remediation. |

Logs: `ordinary-probes.log`, `io-contact.log`, `display.log`, `orientation.log`, `targeted-histogram.log`. Exact compiler commands are printed in these logs; the runner's overall exit status is not a substitute for checking each `COMPILE EXIT`/`RUN EXIT`. LDC emitted unrelated upstream `LLVM_version` deprecation notices; ordinary successful results above do not mean warning-free builds.

An initial extra `-preview=dip1000` direct-source attempt encountered library scope diagnostics in feature-region/window-kernel instantiation on both compilers. It was not investigated as implementation work, not counted as a documentation defect, and not represented as a passing qualification. Ordinary debug consumers passed. There was no optimized/release or arbitrary owner-Result copy/projection qualification.

To reproduce original results (commands are provided, not rerun in this follow-up):

```sh
cd /tmp/imagery-220-reader
python3 make_fixtures.py
python3 run_probes.py core_probe io_probe contact_probe display_probe orientation_probe histogram_example_negative
```

Pillow is used only to create deterministic 4x4 grayscale TIFF/PNG/JPEG fixtures. `run_probes.py` intentionally points to the baseline tree; it does not silently retarget original evidence to the patched tree.

To reproduce extraction/compilation of the corrected rendered example:

```sh
cd /tmp/imagery-220-reader
python3 confirm_histogram.py
```

This command intentionally points to the confirmation tree and regenerates only `/tmp` consumer artifacts. It does not rebuild or edit that worktree.

To reproduce the new documentation-only observations using the existing extractor:

```sh
python3 /tmp/imagery-220-reader/rendered.py imagery/analysis/primitives/opening.html imagery/analysis/primitives/slic.html imagery/analysis/feature_regions/Distribution.html imagery/analysis/raster_adapters/tryReadValidity.html imagery/analysis/primitives/sobel.html
```

`rendered.py` points to the baseline site. Targeted-page text/link/hash evidence for the corrected tree is preserved in `targeted-confirmation.json`. `rendered-inventory.json` records baseline module/symbol-page locations, not read-count or acceptance evidence.

## Explicitly not reviewed / not established

* New API families `imagery.transform`, `imagery.resize`, `imagery.convolution` and `imagery.threshold`: their numerical/ownership/topology/color contracts and examples were not reviewed. Merely checking a new package-page link resolves to one of these pages does not review that family. The mature nearest adapter in `imagery.raster_ops` was reviewed.
* Nonpublished/internal module implementations, including `window_kernels`, `path_kernels`, `row_kernels`, `feature_output32` and `feature_structure`: no implementation or private API review. Shared public output types were assessed through their rendered public export, not by separately reviewing internal modules. Compiler diagnostics do not constitute an implementation review.
* Implementations of any imagery operation, numerical algorithm, transaction/store, unsafe/trusted boundary or native C++ bridge; CI/release/toolchain changes and unrelated target-tree diffs.
* Upstream raster-d/color-d/error-d/imageio-d/transport-d implementations and complete upstream writer API contracts. Imagery's documented delegation was assessed; upstream correctness and every external writer signature/lifetime rule were not certified.
* OpenCV/native SIFT extraction, native runtime provisioning/version combinations, catalog search, real-scene matching acceptance and unsupported rotation/perspective robustness. Imported descriptors and supported pair geometry were probed.
* Network transport, URL range fetching, malformed/hostile files, all TIFF layouts, RGB GeoTIFF integration and full u16/native/RGB materialization fixture suites. Only the described small grayscale read was executed.
* Full scalar segmentation/SLIC, color SLIC, graph merges, tensor/Hessian/quality/path accuracy, multisource mosaic interpolation/quality, stretch, compositing and writer runtime matrices. Their listed documentation families received six-question consideration; docs-only rows are not runtime acceptance.
* Every feature enum's complete dynamic descriptor, every parameter combination, template instantiation, overload, field/default and error precedence. Family review is representative rather than a declaration-by-declaration certification.
* Thread races, allocation-failure injection, process RSS/retained accounting, throughput/zero-warm-allocation guarantees, optimized-code behavior, macOS/Windows, CSS/assets/browser rendering and accessibility.

## Targeted follow-up boundary

F1–F5 are closed for the inspected uncommitted confirmation snapshot. F6–F9 remain open documentation findings. Any later confirmation should identify the changed tree/snapshot and target the affected generated pages and public examples; the original broad successful probes need not be rerun merely to reconfirm prose/link fixes.

This report supplies agent-authored unfamiliar-reader documentation review evidence. It does not describe the activity as human review or independent operator acceptance, and it does not replace maintainer release decisions.


## Addendum — targeted confirmation of F6–F9

Inspection timestamp (UTC): `2026-12-07T19:46:12.850751+00:00`.

**F6, F7, F8 and F9 are confirmed fixed in the inspected regenerated documentation.** This addendum supersedes their earlier OPEN statuses and the corresponding G assessments identified below. F1–F5 retain their previously recorded confirmation; they were not repeated or reconfirmed during this follow-up. Earlier baseline observations remain retained as historical evidence.

Target: `/home/alexander/Dokumente/ChatGPT/imagery-doc-review`, HEAD `f567b2562e49eee19079b42ae11cc98fe03b7ad7` plus the current uncommitted patch. Tracked diff SHA-256: `eb71f2bb8b5d504c7213291f00fa58fef0d012621738fdf25235954bd258cfab`. This hash covers tracked changes, not all untracked files. Exact generated-page SHA-256 hashes, extracted text, resolved links, Git status and compiler results are preserved in [targeted-confirmation-f6-f9.json](/tmp/imagery-220-reader/targeted-confirmation-f6-f9.json). The tracked diff and six inspected pages still matched that receipt after compilation.

### F6 — FIXED: clean opening and SLIC example boundaries

Both generated examples now end after their intended example statements. No raw following Ddoc, unmatched example-closing brace, following function declaration/body or leaked helper call remains in the extracted snippets.

Evidence:

* [opening Example](/home/alexander/Dokumente/ChatGPT/imagery-doc-review/build/ddox/site/imagery/analysis/primitives/opening.html:355).
* [SLIC Example](/home/alexander/Dokumente/ChatGPT/imagery-doc-review/build/ddox/site/imagery/analysis/primitives/slic.html:357).

I extracted each actual rendered example, added only `import imagery.analysis.primitives;` and an `@safe` main wrapper, and compiled/ran the resulting ordinary consumer. Neither snippet required a private symbol, repository test context or source edit. Consumer sources are [rendered_opening_fixed.d](/tmp/imagery-220-reader/rendered_opening_fixed.d) and [rendered_slic_fixed.d](/tmp/imagery-220-reader/rendered_slic_fixed.d).

| Actual rendered example | DMD 2.111.0 | LDC 1.43.0 |
| --- | --- | --- |
| opening | compile 0; run 0 | compile 0; run 0 |
| SLIC | compile 0; run 0 | compile 0; run 0 |

Assertions remained enabled (`-i -g`; DMD additionally `-de`). LDC emitted the previously observed upstream `LLVM_version` deprecation notices; there were no example compile/runtime failures. These are fresh targeted checks of formerly malformed examples, not reruns of previously passing baseline probes.

The user reported preservation of raw compiler JSON and passing tests for the new balanced-body normalization tool. I did not review that tool's implementation, rerun its test suite, or independently certify the raw/derived JSON pipeline. Closure of F6 rests on the inspected published snippets and their external-consumer compile/run results. The remaining regression-history commentary in the SLIC example was already noted as a qualified Q5 observation; it is not the malformed-boundary defect and does not reopen F6.

### F7 — FIXED: consistent binary validity-copy contract

The rendered reference now says every nonzero byte becomes 1, zero stays 0, the result is binary availability rather than graded editing coverage, and original nonzero magnitudes such as 128 or 255 are not preserved. This agrees with the existing matrix statement.

Evidence: [corrected tryReadValidity reference](/home/alexander/Dokumente/ChatGPT/imagery-doc-review/build/ddox/site/imagery/analysis/raster_adapters/tryReadValidity.html:325), [matching matrix row](/home/alexander/Dokumente/ChatGPT/imagery-doc-review/docs/raster-operator-contracts.md:15).

This confirms the documentation contradiction is removed. No new mask-byte behavior probe or implementation inspection was performed; the maintainer supplied the implementation assessment.

### F8 — FIXED: actual fitted-profile entry point and local link

Distribution now names `fitLuminance`, with a `fitLuminance.html` hyperlink resolving to the existing public callable page. The stale `fitLuminanceProfile` name is absent from the inspected page.

Evidence: [corrected Distribution link](/home/alexander/Dokumente/ChatGPT/imagery-doc-review/build/ddox/site/imagery/analysis/feature_regions/Distribution.html:333), [public fitLuminance contract](/home/alexander/Dokumente/ChatGPT/imagery-doc-review/build/ddox/site/imagery/analysis/feature_regions/fitLuminance.html).

### F9 — FIXED: explicit derivative storage-overlap contracts

The Sobel page now requires source, gx and gy storage to be pairwise disjoint and states overlap is unsupported and undetected. The gradientMagnitude page requires magnitude and direction output storage to be disjoint, states output overlap is unsupported and undetected, and explicitly permits source overlap with either output because derivative planes are computed before output writes.

Evidence: [Sobel separation rule](/home/alexander/Dokumente/ChatGPT/imagery-doc-review/build/ddox/site/imagery/analysis/primitives/sobel.html:326), [gradientMagnitude separation/source-overlap rule](/home/alexander/Dokumente/ChatGPT/imagery-doc-review/build/ddox/site/imagery/analysis/primitives/gradientMagnitude.html:326).

This confirms the previously missing caller contract is now stated. I did not independently inspect the implementation or test aliased invocations; the maintainer supplied that behavioral assessment. Closure is of the documentation finding.

### Checklist impact and remaining scope

| Historical assessment | Targeted update |
| --- | --- |
| R03 Q4: missing float derivative overlap requirements | The reported Sobel/gradientMagnitude overlap gap is answered; F9 closed. This is not a new audit of all parallel/staged derivative overloads. |
| R05 Q6: opening example contains following declaration | The actual clean public-consumer snippet compiles and runs on both compilers; F6 closed. |
| R06 Q6: SLIC example contains following declaration | The actual clean public-consumer snippet compiles and runs on both compilers; F6 closed. |
| R08 Q2: contradictory validity-byte interpretation | Reference and matrix now agree on binary 0/1 canonicalization; F7 closed. |
| R16 Q6: unlisted profile-function name | Actual public name and working local link supplied; F8 closed. |

All recorded findings F1–F9 now have a targeted documentation closure recorded in this report, with F1–F5 confirmed in the earlier snapshot and F6–F9 confirmed in this snapshot. Earlier qualified L assessments and explicit exclusions remain; this is not a new blanket implementation or release acceptance.

The regenerated 1,633-declaration build and normalizer tests remain user-reported results, not independently rerun checks. No documentation build, already-passing broad probe, implementation review, CI/test-source change or prior-finding recheck was performed during this follow-up. All new writes were under `/tmp/imagery-220-reader`; no existing worktree was edited.

### Reproduction of this targeted check

[confirm_f6_f9.py](/tmp/imagery-220-reader/confirm_f6_f9.py) reads the supplied generated documentation, checks the six relevant pages/matrix/link and writes/compiles only temporary consumers. Exact compiler commands and outputs are in [targeted-f6-f9.log](/tmp/imagery-220-reader/targeted-f6-f9.log).

```sh
cd /tmp/imagery-220-reader
python3 confirm_f6_f9.py > targeted-f6-f9.log 2>&1
```

This remains agent-authored unfamiliar-reader documentation review and targeted confirmation. It is not human review or independent operator acceptance.
