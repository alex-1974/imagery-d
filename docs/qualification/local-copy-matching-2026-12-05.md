# Original-image/crop matching qualification — 2026-12-05

Issues #248 and #257–#262. Develop admission, not a release/publication.
The contract is ADR 0031; the runnable consumer guide is
`docs/how-to/local-matching.md`. Extraction, immutable feature reuse, exact
pair comparison and uniform-scale/translation verification are implemented.
Catalog IDs, persistent caches and search orchestration remain consumer-owned.

## Protocol and frozen acceptance

The policy and original corpus values were committed at
`ae2a285d0fb62e7d332d81afa0905a2717b04dd5` **before** the held-out run.
`tests/corpus/local-matching-policy-v1.json` retains identical bytes. The photo
manifest was subsequently compacted for reviewability; parsed values are identical
to that frozen commit. No thresholds, splits, queries or failures were changed.

Copydays: 100 distinct source photographs; 20 calibration families and 80 held-out
families. Each has 24 scale/area combinations, rotating six edit orders and three
anchors. Source photographs are bounded to 512×512 grayscale; query linear scales
are .25/.5/.75/1/1.5/2, retained areas .25/.5/.75/1. Pillow 12.3.0 Lanczos,
UnsharpMask radius 1/100%/threshold 0, JPEG quality 85, versions/checksums and exact
integer-center mappings are recorded. JPEG and sharpening are tested separately
and composed, including resize→sharpen→crop and alternate orders. Production
imagery-d transforms are not the pixel or coordinate oracle.

Source/checksum/rights manifests are tracked; the copyrighted photo pixels remain
outside the repository/package. The generator validates image bytes and split
consistency and rejects duplicate original pixels. All derivatives of each source
stay in its family. Visually identical catalog aliases are a separate ambiguity
control, never split into calibration/holdout. Different source photos remain
negative originals; no semantic-identity labeling or accuracy is claimed.

CI wheel conformance was also checked: Pillow 12.3.0 with libjpeg-turbo 3.1.4.1
(6b compatibility ABI) produces exactly the same procedural source/query/control
pixels and mappings as the local 3.1.3 build (8 compatibility ABI). The different
reported codec-ABI tag is retained as runtime metadata; conformance compares
every other manifest value, including every pixel checksum. No pixel difference
is ignored or tolerated by that comparison.

The manifest describes 2,400 positives and 237,600 possible negative photo pairs.
Calibration scans only its 20 originals, avoiding held-out pixels. Holdout scans
all 100 originals. Thus the executed photographic negatives are 9,120 calibration
plus 190,080 holdout pairs, with another 600 control/catalog pairs. The five
controls are flat, tiny, repeated structure, unrelated texture and 90° rotation.
The source can be omitted from each exact scan without changing any negative
pair's result: all of those no-original scans abstain. No hash/ANN shortlist.

Frozen first recipe: 512 SIFT points, exact unit-descriptor squared-L2 ratio .75,
mutual nearest checks, eight distinct inliers, 256 trials/seed 257, 3-original-pixel
residuals, positive scale [.2,5], each query span ≥.15 and area fraction ≥.05.
The primary envelope is generated scale ≥.5 and retained area ≥.5. Admission is
recall@1 ≥85%, zero false accepts, corner error p95 ≤3 pixels, median footprint
IoU ≥.95, control abstention and duplicate-catalog ambiguity.

## Measured results

| Actual D/OpenCV 4.10 consumer | Calibration | Held out |
| --- | ---: | ---: |
| Positive queries | 480 | 1,920 |
| Primary-envelope queries | 300 | 1,200 |
| Primary recall@1 | 280/300 = 93.33% | **1,185/1,200 = 98.75%** |
| All-strata recall@1 / recall@5 | 401/480 = 83.54% | 1,742/1,920 = 90.73% |
| False original accepts | 0 | **0** |
| Primary accepted-corner error p95 | .610 pixels | **.563 pixels** |
| Primary median footprint IoU | .998884 | **.998889** |
| Five abstention controls | pass | pass |

Recall@5 equals recall@1 because no wrong candidate passed verification. The
normal photo catalog produced no multi-original ambiguity. The final consumer
also scans two separately identified entries containing the same original;
both verify and the consumer reports `ambiguous`, rather than a unique origin.
The procedural CI shard independently has 12 families and 288 positive queries;
its 192 held-out queries include 120 primary queries, all recovered in the local
OpenCV 4.10 run, with zero false accepts and .476-pixel corner p95.

Stress failures are retained. For .25 scale/.25 area, only 10/80 held-out crops
were recognized; .5 scale/.25 area recovered 58/80. Across all strata there are
178 abstentions, including 15 in the primary envelope. No universal crop, severe
edit, rotation, affine, perspective, semantic or historical-provenance guarantee
follows. Ninety-degree orientation normalization is tested at the **extractor**
level; the initial pair model still does not admit image rotation.

Independent external calibration references: OpenCV Python 4.13 SIFT recovered
406/480, ORB 344/480; segmented ImageHash 4.3.2 ranked 310/480 top-one and 349/480
top-five but provides no geometric verifier. Their detailed receipts and explicit
candidate/backend dispositions remain under `docs/research/local-copy-matching.md`
and `docs/benchmarks/local-matching/`. These are independently implemented
references and independently compiled consumers run by the same operator, not
an independent human/operator review. Pre-1.0 review waiver #220 is unchanged.

## Ownership, types, resources and public contracts

The admitted extraction forms are single-plane u8 and normalized finite f32,
including padded/interleaved storage and both signed stride axes. Every ROI is
independent for pyramid phase/border/top-N, then positions are translated into
full-source coordinates. Tests compare physical crops, all layout variants,
u8/f32 quantization, all-valid and holed masks, out-of-domain/NaN/infinite floats,
default/empty results, source release, snapshot copy/move and retained slices.
An independent integer 90° rotation checks coordinate/orientation covariance and
normalized descriptors. Exact geometric controls cover outliers, poor spread,
repetition/ties, zero distances, incompatible recipes and rejected footprints.
Exact zero-distance matches also pass extremely small positive custom ratios,
where squaring the ratio alone would underflow. The frozen .75 policy is unchanged.

Public memberwise construction is blocked for both feature snapshots and scratch;
checked copying factories establish immutable/source-independent storage.
Compile negatives reject mutation, scope escapes, scratch copying, injected
storage and unsupported double samples. No generic composite owning-Result trust
bridge was introduced: checked void statuses publish ref outputs transactionally.
Budget/cancellation/callback-exception tests preserve previous outputs. Native
allocation/foreign exceptions have explicit translation; native OOM was not
artificially induced. D allocation Errors propagate without publication.

Linux x86_64 compiler policy: DMD 2.111.0/2.112.1/2.113.0 and LDC 1.41.0/1.42.0/
1.43.0. Default and no-io tests, native external contracts and strict DIP1000
positive/negative probes are executable through the committed gate scripts.
Rendered Ddoc audits all 1,350 public declarations and requires attached UFCS
examples for the new families. The complete Markdown matching program is built
and run externally. Actual filtered git-archive consumers exercise core-only
contracts and native extraction/matching with no checkout source imports.

The native adapter admits shared OpenCV 4.x, at least 4.6; 4.10 is the local
photo baseline. Native version is part of descriptor recipe identity. No float
byte identity across builds/versions is claimed; persist the source checksum,
ROI, feature cap and native build identity alongside a cache entry. CI exercises
the runner's OpenCV with the pinned procedural corpus. Default/no-io need no
OpenCV or C++ compiler. The native bridge is built only by explicit opt-in and
downloads nothing. Source archive contents include the bridge/build helper.

## Cost observations, not a real-time claim

LDC 1.43 optimized-with-checks on Intel i7-9750H, six cores/twelve logical CPUs,
Ubuntu 26.10, OpenCV 4.10. OpenCV was explicitly serial; the consumer owned eight
query workers. Other qualification work shared the laptop, so these are recorded
qualification costs rather than an isolated throughput benchmark.

- 100 cached originals retain 25,872,124 descriptor/point/recipe payload bytes;
  their serial extraction took 3.99 seconds.
- The complete 1,920-query holdout plus five controls took 536.83 seconds.
  Under concurrent load, median extraction was .0363 seconds, median exact
  100-original scan 2.154 seconds, median combined query 2.216 seconds; combined
  query p95 was 5.432 seconds. Exact matching is O(Q*O*128) per original pair.
- The process maximum RSS was 897,004 KiB. This includes native pyramids,
  GC/runtime/JSON data and caches; it is not an isolated native-memory measurement.
- An isolated warm 128-feature extraction retained 96,576 D scratch bytes,
  published 70,699 payload bytes and allocated 77,936 thread-GC bytes. A 16×16
  pair allocated 2,512 GC bytes, with 1,280 explicit work and 640 result bytes.
  Cold/per-query CI extraction and catalog-scan GC byte distributions are also
  recorded. No allocation-count or zero-allocation claim is made.

Explicit budgets cover D reachable working/result payload, ROI pixels, feature
counts, descriptor comparisons and trials. They exclude allocator metadata and
OpenCV's internal temporaries. Native work is indirectly capped by dimensions;
the D budget is not a hard RSS cap. Prepared gather/output buffers are reused,
but immutable outputs and native pyramids still allocate. Cancellation is
cooperative outside the synchronous native call. No 60-fps guarantee. Large
catalog indexing or a separately qualified accelerator can be added by consumers.

## Reproduce

From a checkout with the documented compilers/native development packages:

```sh
python3 -m venv /tmp/imagery-matching-venv
/tmp/imagery-matching-venv/bin/pip install -r tools/requirements-matching.txt
MATCHING_PYTHON=/tmp/imagery-matching-venv/bin/python DC=ldc2 bash tools/verify-local-matching.sh
bash tools/test-compiler-matrix.sh
DC=dmd bash tools/verify-matching-archive.sh
DC=ldc2 bash tools/verify-matching-archive.sh
bash tools/build-docs.sh
python3 tools/check-release-package.py
```

For photographs, download the checksummed Copydays archive from the recorded
VISSL mirror into an external cache, then use `tools/matching-corpus.py --copydays
ARCHIVE --output CACHE`. Validate with `--validate CACHE/manifest.json`. Build
`tests/local_matching` with `--build=optimized-checks`, run its binary with
`MANIFEST calibration|holdout OUTPUT THREADS`, and validate the receipt using
`tools/check-matching-receipt.py OUTPUT --require-pass`. Do not tune against
held-out results. Full observations, summaries, hardware/dependency identity and
SHA-256 receipts are retained under `docs/benchmarks/local-matching/`.

The remaining optional algorithms/backends are explicit dispositions, not hidden
missing pieces of this first delivered matching path. Main/release/Pages promotion
requires its own decision.
