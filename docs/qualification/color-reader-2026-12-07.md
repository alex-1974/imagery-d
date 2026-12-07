# Independent unfamiliar-reader review: imagery.color_ops

Date: 2026-12-07. Scope: #245 / #220, worktree `/home/alexander/Dokumente/ChatGPT/imagery-color-operations`, commit `4325403157a7cd714fb692f6c175c62e01805259`.

The guide provides a usable route through all four families. Three documentation follow-ups remain: specify palette stop positions, make successful examples discoverable from application reference pages, and list accepted sample types on three application pages. No behavior defect is asserted. This is a fresh review; no lost agent's output or previous pass counts were reconstructed or adopted as my evidence.

## Documentation findings

### F1 — P2: Palette entry positions are implicit

Locations: [PseudocolorOptions endpoints](/home/alexander/Dokumente/ChatGPT/imagery-color-operations/source/imagery/color_ops.d:198), [palette preparation contract](/home/alexander/Dokumente/ChatGPT/imagery-color-operations/source/imagery/color_ops.d:312), [pseudocolor application contract](/home/alexander/Dokumente/ChatGPT/imagery-color-operations/source/imagery/color_ops.d:563), and [guide palette explanation](/home/alexander/Dokumente/ChatGPT/imagery-color-operations/docs/how-to/color-operations.md:133).

These describe measurement units, lower/upper endpoints, entry count, RGBA encoding and interpolation space, but do not say where the palette entries lie in measurement coordinates. With three entries and a range such as 10..30, a caller must infer that entries belong at 10, 20 and 30. The guide explicitly says numeric LUT nodes are equally spaced at lines 39–40, but gives no equivalent palette rule. The generated `PseudocolorOptions.html`, `tryPreparePalette.html` and `tryPseudocolorOwned.html` preserve this omission.

State that entry zero maps to `lower`, entry `N-1` maps to `upper`, and intermediate entries are uniformly spaced; arbitrary stop coordinates are not accepted. The conceptual rule is `lower + i/(N-1) * (upper-lower)` (not a recommendation to evaluate that expression naively at extreme endpoints). Later source inspection at `source/imagery/color_ops.d:607` corroborates this behavior. This is a missing reference contract, not an interpolation correctness finding.

### F2 — P3: Application examples demonstrate only failure; successful use is elsewhere

Locations: [correction example](/home/alexander/Dokumente/ChatGPT/imagery-color-operations/source/imagery/color_ops.d:455), [3D LUT example](/home/alexander/Dokumente/ChatGPT/imagery-color-operations/source/imagery/color_ops.d:488), [numeric LUT example](/home/alexander/Dokumente/ChatGPT/imagery-color-operations/source/imagery/color_ops.d:555), [pseudocolor example](/home/alexander/Dokumente/ChatGPT/imagery-color-operations/source/imagery/color_ops.d:619).

All four render under “Example” on their application pages, but call the operation with `RasterView!T.init` and only assert `hasError`. They therefore do not demonstrate the advertised alpha/selection/availability behavior or show retrieving and retaining a successful owner. For example, the pseudocolor example's caption discusses alpha versus validity, but its program observes neither.

The successful combined public-import example exists at [ColorInput's example](/home/alexander/Dokumente/ChatGPT/imagery-color-operations/source/imagery/color_ops.d:66) and [the guide](/home/alexander/Dokumente/ChatGPT/imagery-color-operations/docs/how-to/color-operations.md:54). In the generated reference it appears on `ColorInput.html:374`, while each application example begins around line 378 of its own page, without a direct pointer to that successful example. The family-specific plan/type pages also do not carry the combined example.

Add a successful family example or an explicit link to the successful canonical example from each application page; keep the invalid-plan/source probes as secondary examples. This would meet the caller-facing intent of [DDOC-STYLE.md:83](/home/alexander/Dokumente/ChatGPT/imagery-color-operations/docs/DDOC-STYLE.md:83) without duplicating every accessor's example. This is a discoverability issue, not a claim that the guide lacks working code.

### F3 — P3: Three application pages leave accepted T behind a private constraint

Locations: [correction source parameter/signature](/home/alexander/Dokumente/ChatGPT/imagery-color-operations/source/imagery/color_ops.d:430), [3D LUT source parameter/signature](/home/alexander/Dokumente/ChatGPT/imagery-color-operations/source/imagery/color_ops.d:465), [pseudocolor source parameter/signature](/home/alexander/Dokumente/ChatGPT/imagery-color-operations/source/imagery/color_ops.d:566).

Their rendered signatures end in `if (supported!T)` (generated correction page line 349, color-LUT page line 350, pseudocolor page line 348). `supported` is private and has no reference page. “Stable typed” plus unsigned/floating normalization rules do not tell a caller whether signed integers, `uint` or `real` are accepted. None of these three Params tables documents T. Numeric LUT application already provides the useful contrast: its source parameter explicitly says `u8/u16/f32/f64` at line 498.

Add `T = ubyte, ushort, float or double` to each affected callable's Params section or link an explicit shared sample-type contract. Prefer D type names. Later source inspection corroborates the exact set at line 27. The guide's `ubyte` example is useful but does not define the complete supported set.

## Six-question family checklist

Questions are copied in meaning from `docs/DDOC-STYLE.md:135–142`:

1. Is purpose and intended use clear?
2. Are inputs, units, ranges and source encoding explained?
3. Are outputs, validity and failure states explicit?
4. Are ownership, aliasing, lifetime and allocation constraints clear?
5. Are numerical details separated from implementation history?
6. Can a caller use it from the documented import without reading private code?

“Yes” assesses the guide plus reference together. “Partial” identifies a concrete omission, not a failing runtime test. For Q6, the public-import path succeeds, while F2 limits reference-only onboarding. It is not a claim that every possible consumer has been tried.

| Family | Q1 | Q2 | Q3 | Q4 | Q5 | Q6 |
| --- | --- | --- | --- | --- | --- | --- |
| RGB correction | Yes | Partial: accepted T absent (F3) | Yes | Yes | Yes | Yes with guide; reference example discovery limited (F2) |
| Numeric 1D LUT | Yes | Yes | Yes | Yes | Yes | Yes with guide; reference example discovery limited (F2) |
| 3D color LUT | Yes | Partial: accepted T absent (F3) | Yes | Yes | Yes | Yes with guide; reference example discovery limited (F2) |
| Scalar/luminance pseudocolor | Yes | Partial: palette coordinates and accepted T (F1, F3) | Yes | Yes | Yes | Yes for demonstrated uses; general stop placement needs F1; reference discovery limited (F2) |

RGB correction: manual linear gains → row-major matrix/offset → OKLab a/b rotation/chroma scale is explained. Hue uses counterclockwise radians, saturation is not HSV, transfer is explicitly sRGB/linear-sRGB, floating RGB is unit range, and alpha/unrelated planes are preserved. Missing availability differs from active invalid color. Exact neutral copying, component gamut policy and local ROI output coordinates are stated.

Numeric LUT: independent planes and explicit alpha selection are clear. Input domain and table-result output domain are distinguished; graded blending happens in storage units. Shared versus per-source-plane tables, node count, spacing, outside/interpolation policies, rounding, saturation and floating overflow are described across guide/reference. Preparation copies data, default plans are invalid and failed preparation preserves the previous plan.

3D color LUT: RGB triples, red-fastest order, edge limits, trilinear interpolation, working transfer versus source transfer, extended finite results and final gamut policy are explained. Graded coverage blends in linear light. Alpha/unrelated planes are copied. The plan owns immutable copied table data.

Pseudocolor: `ThresholdInput`'s plane and sRGB/linear luminance choices are discoverable through its generated reference link and guide imports. Raw/normalized measurement units differ from palette unit straight-sRGB RGBA. Binary membership differs from graded edit coverage. Five output float planes, zeroed excluded cells, transparent-but-available output and linear-premultiplied interpolation are explicit. Palette positioning needs F1.

Across families, owner pixel budgets differ from new-plan immutable/construction budgets. Zero default admission, zero permitted dynamic pixel scratch, metadata/allocator/RSS exclusions, synchronous backing stability, propagated allocation/query exceptions and no partially published owner are documented. Plans are reusable immutable data, not borrowed tables or mutable workspaces. These statements were reviewed; only the subset below was executed independently.

## Independent public consumer check

Authored [consumer.d](/tmp/color-reader-consumer/consumer.d) independently in `/tmp`; it uses public `imagery.color_ops`, `imagery.raster_ops`, `imagery.threshold` and `raster` symbols. It does not import private helpers or reuse the repository consumer fixture. The owning raster setup necessarily follows the public adoption/import API shown in the docs; the operation sequence and assertions are new.

| Compiler | Compile | Execute with assertions |
| --- | --- | --- |
| DMD 2.111.0 | Pass | Pass |
| LDC 1.43.0, DMD frontend 2.113.0 / LLVM 22.1.8 | Pass | Pass |

Executed: nonidentity linear RGB gain and preserved alpha; preserve/reject availability with coverage; output budget denial; normalized inverse numeric LUT with explicit alpha selection and graded coverage; shared plan copy, caller-array mutation and prior-plan preservation after budget failure; nonidentity red/blue 3D mapping after caller-table mutation; palette-array independence; raw owner unchanged; scalar and sRGB-luminance pseudocolor; complete membership for byte value 1; transparent RGBA with availability one versus unselected five-zero output. Pixel/result budgets were deliberately small and scratch budgets zero.

The numerical assertions are simple behavioral witnesses, not accuracy certification. Runtime source is `ubyte`; pseudocolor output is `float`. No exhaustive sample-type, layout, boundary, exception or cancellation corpus was run.

Reproduce from `/tmp/color-reader-consumer`:

```sh
python3 build.py /usr/bin/dmd consumer-dmd2111
python3 build.py /home/alexander/dlang/ldc-1.43.0/bin/ldc2 consumer-ldc143
```

[build.py](/tmp/color-reader-consumer/build.py) records full `-i -allinst`, import and output arguments. Dependencies are the existing local registry sources: raster-d 0.5.5, color-d 0.4.0, error-d 0.4.2, mir-algorithm 3.22.5 and mir-core 1.7.4. This is a direct compiler/source-import consumer check, not a fresh DUB registry/package-resolution test. Both runs printed `PASS: four public families, copied/shared plans, budgets, masks, alpha/availability` and returned zero.

LDC emitted upstream mir-core 1.7.4 deprecations for `LLVM_version`; these were not compile failures and were not treated as imagery documentation findings.

## Guide example check

Extracted the complete D block directly from `docs/how-to/color-operations.md:54–113` into [guide.d](/tmp/color-reader-consumer/guide.d), without changing its code. Compiled and ran it on both DMD 2.111.0 and LDC 1.43.0 with the same import/dependency setup and assertions enabled. Both compile and run exits were zero. LDC produced the same upstream deprecations.

```sh
python3 build.py /usr/bin/dmd guide-dmd2111 guide.d
python3 build.py /home/alexander/dlang/ldc-1.43.0/bin/ldc2 guide-ldc143 guide.d
```

## Reviewed surface and limits

Read `AGENTS.md` and `docs/DDOC-STYLE.md`, available workspace context relevant to public contracts/examples, the source public Ddoc, `docs/how-to/color-operations.md`, the generated color_ops module page and all immediate symbol pages under `build/ddox/site/imagery/color_ops/`. Also followed generated reference contracts for `ThresholdInput`, `ThresholdSignal`, `ThresholdMissing`, `ImageSampleDomain`, `ImageOperationLimits` and `RasterImageError`. Guide/public Ddoc reading began before implementation inspection. Implementation bodies were subsequently visible in source reads and were spot-checked before the independent consumer was authored; this is not a fully blinded docs-only experiment. Q6 therefore combines a reader assessment with public-import execution, not proof of an implementation-blind onboarding study.

Generated HTML was inspected through extracted text and markup, including actual example attachment and links. No browser visual-layout or asset audit was performed. The supplied generated site was not rebuilt: rebuilding inside the worktree would violate the read-only request. No claim is made about stale-artifact elimination or the complete documentation gate.

The reported root/API six-compiler passes and resumed consumer/reference 5/6 are user-provided context only. I did not repeat, complete or certify those matrices. No numerical/performance certification, release build, DIP1000/strict-safety matrix, concurrency/lifetime proof, benchmark or external color oracle was attempted.

No existing worktree files were edited. Initial and final tracked diffs were empty; the same pre-existing untracked paths remained (`build/`, `dub.selections.json`, the two imagery test executables, `tests/color_ops/dub.selections.json`, `tests/color_ops/imagery-color-consumer`, `tools/__pycache__/`). All new source/build/report artifacts are under `/tmp`. No GitHub writes or delegation occurred. No completion or evidence is attributed to the interrupted prior agent.


## Targeted follow-up confirmation at 02e3ea1 — 2026-12-07

Reviewed current HEAD `02e3ea15c6af9cda338a3a1231720050ff3d4ea2` in the same worktree. This appended confirmation supersedes the open status of F1–F3 above; the original review and its original-commit evidence remain preserved. All three reported findings are resolved in source documentation and the supplied rebuilt HTML. No new issue was found within this targeted scope.

### Documentation corrections

- **F1 resolved:** uniform palette positions and first/last lower/upper endpoints are stated in [PseudocolorOptions](/home/alexander/Dokumente/ChatGPT/imagery-color-operations/source/imagery/color_ops.d:198), [palette preparation](/home/alexander/Dokumente/ChatGPT/imagery-color-operations/source/imagery/color_ops.d:314), [pseudocolor application](/home/alexander/Dokumente/ChatGPT/imagery-color-operations/source/imagery/color_ops.d:590), and [the guide](/home/alexander/Dokumente/ChatGPT/imagery-color-operations/docs/how-to/color-operations.md:136). Intermediate stops dividing the interval equally are explicit in preparation; options and guide exclude arbitrary per-entry coordinates. Corresponding generated text was checked at `PseudocolorOptions.html:330`, `tryPreparePalette.html:330`, and `tryPseudocolorOwned.html:370` under `build/ddox/site/imagery/color_ops/`.
- **F2 resolved:** all four application contracts now point directly to the complete successful owned/UFCS example: source lines [433](/home/alexander/Dokumente/ChatGPT/imagery-color-operations/source/imagery/color_ops.d:433), [471](/home/alexander/Dokumente/ChatGPT/imagery-color-operations/source/imagery/color_ops.d:471), [507](/home/alexander/Dokumente/ChatGPT/imagery-color-operations/source/imagery/color_ops.d:507), and [578](/home/alexander/Dokumente/ChatGPT/imagery-color-operations/source/imagery/color_ops.d:578). Each generated application page has the actual HTML anchor `<a href="ColorInput.html">complete successful owned/UFCS example</a>` at line 330. Resolved each relative URL against its page and verified the existing target is `build/ddox/site/imagery/color_ops/ColorInput.html`; the target retains all four successful operations, `hasValue` checks and owner extraction. Existing failure examples may remain because successful use is now directly discoverable, as requested by the original finding.
- **F3 resolved:** exact D source types `ubyte, ushort, float or double` are now in Params for every application, including numeric LUT: source lines [436](/home/alexander/Dokumente/ChatGPT/imagery-color-operations/source/imagery/color_ops.d:436), [474](/home/alexander/Dokumente/ChatGPT/imagery-color-operations/source/imagery/color_ops.d:474), [510](/home/alexander/Dokumente/ChatGPT/imagery-color-operations/source/imagery/color_ops.d:510), and [581](/home/alexander/Dokumente/ChatGPT/imagery-color-operations/source/imagery/color_ops.d:581). Confirmed these render as a T parameter row on all four application pages, at lines 357, 358, 357 and 356 respectively. Callers need not resolve the private `supported!T` predicate to discover the accepted types.

Checklist delta: the Q2 omissions recorded for RGB correction, 3D color LUT and scalar/luminance pseudocolor are closed. The F2 reference-discovery qualifications in Q6 are closed for all four families, and the scalar stop-placement qualification is closed by F1. Other six-question assessments remain those of the original review; this was a targeted follow-up rather than a new broad review or onboarding experiment.

### Documentation build completion

Inspected the supplied [docs.log](/home/alexander/.cache/imagery-color-final/docs.log), including its terminal output. It records `DOC_MODULE_GROUPS=PASS; modules=53 groups=7`, `DOC_STATIC_ASSETS=PASS; pages=1300`, and `DDOC_AUDIT=PASS: 1692 declarations, 0 failures`; its final line is `M3_LEVELS_DDOX=PASS`. Thus the log contains the completed successful documentation audit, not merely generation progress. I did not rebuild the docs or infer a new compiler/test certification from this log.

### Independent consumer retention

Preserved the original independent source byte-for-byte as [color-reader-consumer-4325403.d](/tmp/color-reader-consumer-4325403.d) (5964 bytes).

SHA-256: `9c2d11e05771fc4b987f673e8d069b7e029c1f0f7391415c93548942c9ca2ced`.

The original [consumer.d](/tmp/color-reader-consumer/consumer.d) and [build.py](/tmp/color-reader-consumer/build.py) remain available. Retained source corresponds to the original review at `4325403`; its earlier DMD 2.111.0 and LDC 1.43.0 results remain historical evidence at that revision. No consumer recompilation was performed for this documentation-only follow-up.

### Follow-up limits

Inspected the corrective commit diff, the affected source/guide passages, generated HTML text/links and the docs log completion. No broad tests, archives, architecture variants, numerical or performance checks were rerun. The main six-compiler 265-case, archive and v3 passes remain main-agent/user-provided evidence, not my independent certification. No worktree edits, external writes, GitHub actions or delegation occurred. Retention and report writes were confined to `/tmp`; the worktree tracked diff remained empty with the same pre-existing untracked paths.
