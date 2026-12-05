# Local copy matching with an optional SIFT adapter

Status: accepted for develop, 2026-12-05. Issues #248, #257–#262.

The first task is finding and locating a resized/sharpened/cropped instance,
not semantic similarity or proof of historical origin. Extraction, immutable
descriptor reuse, exact pair comparison and geometric verification remain
separate. Catalog IDs and collection orchestration belong to consumers.

The independent Pillow corpus uses 100 Copydays originals, 2,400 edited queries
and 237,600 negative pairs. Twenty original families are calibration; eighty
are held out. The procedural CI shard has 12 independent families and 288
queries. Pixels stay outside the package. The generator records rights,
checksums, exact mappings and software versions. No imagery-d transform is its
own oracle. Copydays families are individual source photographs; same-motif
photographs are negatives, pixel-identical catalog entries are ambiguous.

OpenCV 4.13 SIFT with 512 points and ratio .75 obtained 405/480 verified photo
calibration queries; ORB obtained 343/480, both with zero false pair accepts.
The completed procedural comparison gave SIFT 80/96, ORB 75/96 and segmented
ImageHash 68/96 top-one retrieval. Hash retrieval has no geometric evidence.
The full photographic hash comparison gave 310/480 top-one and 350/480 top-five
retrieval, with no geometric output. All detailed observations are retained in
the research receipt.

Those preliminary runs used four edit orders. The final six-order corpus adds
JPEG without sharpening and sharpening before resizing. Final reference SIFT
obtained 406/480, ORB 344/480 and hash 310/480 top-one (349/480 top-five).
The actual D/OpenCV 4.10 calibration obtained 401/480 overall, 280/300 in the
primary envelope, zero false accepts, corner error p95 .610 pixels and median
IoU .99888. The gates below remain unchanged and are committed before holdout.

## Decision

- **Depend:** optional OpenCV SIFT through a small synchronous C++/C adapter.
  Reuse its mature extrema localization, edge rejection, orientations and
  descriptors. No native dependency is added to default/no-io builds. The
  `opencv` DUB configuration builds the bridge locally; it never downloads a
  runtime. Native headers, libraries and C++ compiler are explicit prerequisites.
- **Adapt:** a D immutable feature snapshot, bounded exact squared-L2 matching,
  and positive uniform scale plus translation verification. Existing dense D
  gradients/DoG have different support and phase conventions; assembling a
  new SIFT implementation from them is deferred, not advertised as equivalent.
- **Benchmark/defer:** ORB, segmented hashes and alternative standalone SIFT
  implementations. ORB loses small-scale recall; hashes cannot locate a crop.
  ezSIFT is Apache-2.0 and smaller, but its global mutable parameters and older
  allocation/ownership implementation add maintenance without demonstrated
  quality advantage. No public hash API or compulsory hash shortlist.
- **Defer:** phase correlation (separate translation/overlap task), rotation,
  affine/projective registration, learned LightGlue/LoFTR, ANN catalogs.

## Public contracts fixed before production implementation

`imagery.matching.features` owns immutable keypoints and 128-float, unit-L2
descriptors. Copies share read-only GC storage; retained slices remain alive,
independent of source/workspace. Default snapshots are invalid; successful empty
snapshots retain their recipe/domain. Checked import supports external SIFT
descriptors under an explicit caller recipe identity; it never infers compatibility.
Factories return the established void Result and publish a ref output only on
success, avoiding the recorded composite owning-Result compiler limitations.

Coordinates are (x,y), increasing right/down, integer pixel centers. Scale is
Gaussian sigma in source pixels (OpenCV keypoint diameter / 2), orientation is
clockwise radians [0,2π), response is native normalized DoG contrast. An ROI is
an independently extracted image with its own octave phase/border handling,
then points are translated to full-source coordinates. Global top-N is not
partition invariant. Footprint edges are at ROI origin-.5 and origin+size-.5.

The SIFT adapter admits one-plane u8 and finite normalized f32, explicitly
quantized by floor(255*v+.5). No channel roles, color transfer or alpha inference.
Validity is absent or full-source u8 and every ROI pixel must be nonzero;
masked support with holes is rejected. Native replicated/algorithm border
support belongs to the independent ROI. It is not a full-image halo promise.
All layouts are gathered through checked RasterView access. Native recipe
identity includes the exact OpenCV version and fixed parameters (3 layers,
contrast .04, edge 10, sigma 1.6, standard first-octave upsampling). Returned
points are deterministically ordered and truncated; multiple orientations count
against the cap. No cross-version byte identity is promised.

Prepared SiftWorkspace storage reuses the gathered plane and bridge arrays.
Explicit limits bound input pixels, keypoints, D staging payload and output.
OpenCV's internal pyramid allocations are **not** covered by the D payload
budget; they are bounded indirectly by admitted pixel dimensions, measured
separately, and can fail. The adapter does not claim hard process-RSS bounds,
@nogc or allocation-free warm execution. Native parallelism follows the process
OpenCV setting; applications configure it before concurrent use. Cancellation
is checked while gathering and before/after the synchronous native call, not
inside OpenCV. Native exceptions become errors; D Errors/callback exceptions
propagate without publishing output. Workspaces are single-caller mutable.

Pair matching uses exact squared L2, strict ratio d1² < .75²*d2² and mutual
nearest neighbors. Equal best/second distances fail; zero best with positive
second is allowed; reverse ties use the smaller index. Recipes must be equal.
Deterministic seeded two-correspondence sampling estimates q→original positive
uniform scale+translation, then least-squares refinement and inlier rechecking.
Trials, pair comparisons, D work/result bytes and cancellation are explicit.
Evidence contains correspondences, inlier flags, residuals, RMS, query-axis
span and transformed corners, never a probability. Degenerate/repeated/poorly
spread sets abstain. A consumer reports multiple verified originals as ambiguous.
No-match and insufficient evidence are successful observations, separate from
invalid requests, incompatible recipes, budget errors or cancellation.

## Frozen qualification gates

Before opening held-out results, freeze: 512 features, ratio .75, mutual check,
256 trials, seed 257, 3 original-pixel residual threshold, scale [.2,5], at least
8 inliers, each query-axis span ≥.15 and bounding-box area fraction ≥.05.
The primary envelope is generated linear scale ≥.5 and retained area ≥.5,
originals bounded to 512×512; calibration SIFT recall there is 282/300 (94%).
Held-out admission requires recall@1 ≥85%, zero false original accepts,
accepted-corner error p95 ≤3 original pixels and median footprint IoU ≥.95.
Other strata remain reported stress cases; failures are not dropped or gates
weakened. This is a finite corpus gate, not a universal robustness guarantee.
No 60-fps or semantic retrieval claim is made. All candidates are scanned exactly.

The external consumer, six-compiler/type/lifetime controls, source-archive
consumer, Ddoc/UFCS checks and measured receipts accompany implementation.
This ADR does not close the delivery goal before those results exist.

Primary sources: [OpenCV SIFT](https://docs.opencv.org/4.10.0/d7/d60/classcv_1_1SIFT.html),
[ImageHash source](https://github.com/JohannesBuchner/imagehash/blob/v4.3.2/imagehash/__init__.py),
[Copydays](https://thoth.inrialpes.fr/~jegou/data.php.html),
[ezSIFT](https://github.com/robertwgh/ezSIFT),
[DUB build hooks](https://dub.pm/dub-reference/hooks/).
