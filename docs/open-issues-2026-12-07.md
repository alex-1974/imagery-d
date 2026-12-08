# Open-issue implementation record — updated 2026-12-08

The maintainer requested autonomous handling of all 16 open imagery-d issues.
The starting development commit is `be828ae9ef6198357f8575f3c1a2d002e1e301ef`.
Work uses an isolated checkout; existing dirty user work is preserved. Canonical
workspace files remain hardlinks. Integration targets develop through reviewed,
qualified PRs; this task does not itself assign a release or promote main.
Twelve of the original sixteen issues are complete; four consumer/scene
acceptance items remain open.

| Issue | Required result | Current state |
| --- | --- | --- |
| #240 | Exact orientation, rotation, affine/projective grids and sampling | Integrated through #269 as f567b25; all five PR and four push workflows pass |
| #243 | Distances, skeletons, cleanup, reconstruction, footprints | Integrated through #271 as 2eefbde; six-compiler/reference/API/archive qualification and all PR/push checks pass |
| #244 | Ordered contours, holes, isolines and bounded simplification | Integrated through #275 as 533ee26; ordered rings/isolines/geometry qualification and all PR/push checks pass |
| #245 | Image-level color corrections, channel mixing, 1D/3D LUTs, pseudocolor | Integrated through #273 as 7909c6c; independent numerical/reader checks and all PR/push workflows pass |
| #246 | Deterministic marker-controlled watershed | Integrated through #276 as f424123; deterministic marker flood, core/reader/reference qualification; all PR/push checks pass |
| #247 | Reproducible restoration quality/cost decisions | Integrated through #270 as b18453b; measured research disposition, all PR/push checks pass |
| #249 | Separate line/circle Hough decisions with exact controls | Integrated through #270 as b18453b; measured research disposition, all PR/push checks pass |
| #250 | Flow quality/cost and validity/confidence decision | Integrated through #270 as b18453b; measured research disposition, all PR/push checks pass |
| #74 | Multi-subscriber retained-resource accounting experiment and decision | Integrated through #278 as 6cd636b; closed serial delivery ADAPT / production DEFER, independent counterprobes and all five PR/four push workflows pass |
| #145 | Released decoder and real Dunia metadata handoff | imageio-d PR #27 source9ba87c5 additionally fixes the independently found SubIFD admission-fact gap; six local compiler cells/native99/metadata20 plus archive/DDoc pass. Dunia draft PR #4 head a0e7766 passes both hosted workflows and scoped independent F1 closure. Publication remains held; released decoder and deployed viewport/cache remain open |
| #146 | Complete satellite/orthophoto consumer pipeline | Dunia draft PR #4 prepares a real Linux application pipeline alongside existing theme app: seven preview cells, eight package/theme stages and26-case author replay pass. Both exact-head hosted workflows pass on a0e7766; independent F1 closure passes8 application runs and32 metadata cases per compiler. Separate color API generations and held decoder are explicit |
| #187 | Reviewed scenes and shared multi-tool acceptance | Independent project/chat/scene provenance audit integrated by #274; recovered partial feedback does not complete the current manual multi-tool corpus |
| #181 | Close feature-program umbrella after #187 acceptance | Library feature slice complete; umbrella remains dependent on real multi-tool #187 acceptance |
| #16 | Confirm workspace-wide compiler matrix rollout | Completed: admitted production participants have explicit recipes/evidence/diagnostic exceptions. Imageio #28 forwards only already-released0.1.1 plus six-version CI into develop600bb54; all PR/push checks pass. Held0.1.2 remains separate from adoption |
| #220 | Unfamiliar-reader documentation review and corrections | Integrated through #277 as 48a404b; independent current-family review complete, all PR/push workflows pass; no future v1 approval |
| #237 | Core-feature umbrella with composed consumers | Completed by #240 and #243–#246; marker/distance composed consumer integrated |

Implementations must retain the shared channel/domain/alpha/validity, ownership,
failure, budget, cancellation, public documentation and independent-reference
requirements. An open acceptance criterion stays open until observed evidence
supports completion. Research deferral is valid only after the requested work,
not as a substitute for an unperformed experiment.


## Consumer and release boundary

The maintainer explicitly requested that imageio0.1.2 only be prepared, not
published (2026-12-08). [imageio PR27](https://github.com/alex-1974/imageio-d/pull/27)
therefore stays unmerged; main, tags, registry and Pages are unchanged. Its final
9ba87c5 production source additionally preserves raw SubIFD presence/count;
current candidate head cb06501 passes all three hosted workflows. Six local
compiler cells pass native99 and metadata20 controls, archive/DDoc, and scoped
independent closure. This is a qualified
candidate, not a released dependency.

[Dunia draft PR4](https://github.com/alex-1974/dunia/pull/4) preserves the existing
theme entry point/module/root recipe. A separate preview package exercises the
complete bounded RGB/NIR CLI pipeline. Theme uses newer color development APIs;
released imagery0.5.0 requires older color0.4.0 decoder APIs absent there. The
separate package/lockfile avoids DUB path selection spanning configurations.
It does not establish a combined GUI, deployed viewport/cache or manually
reviewed road/shore/water/building tool acceptance.

These concrete remaining states keep #145/#146/#187/#181 open. #16 completes
workspace adoption with recorded diagnostic failures, research/planned N/A and
external dependencies kept in their own lifecycle. Imageio #28 adopted the
already-published0.1.1 baseline without merging or publishing the held0.1.2.
The canonical workspace document inodes and original dirty checkouts are preserved.


## Final independent SubIFD closure

The final Dunia reader found one P2 on a11e795: a valid embedded overview through
tag330 was accepted because a zero NextIFD did not establish the promised
single-image-directory profile. Imageio source9ba87c5 exposes raw presence and
first count without traversing children; Dunia a0e7766 rejects any occurrence,
including present-zero count, and cannot publish unknown absence with an older
provider. No application TIFF parser was added.

The scoped independent closure is retained at
the source-bound report under docs/research/dunia-subifd-closure-2026-12-08/.
Eight application controls and32 public metadata fixtures per DMD/LDC endpoint
pass, with the original failed evidence unchanged. This closes the demonstrated
finding only. Earlier matrix reports and actual root-package runs retain their
own source scopes; no broad release, GUI or manual scene approval is inferred.


Imageio #28 exact-head six-version/fast checks and existing workflows pass;
develop600bb54 post-integration checks also pass. This closes the compiler
adoption contribution independently of the held candidate. F1 is closed by the
retained scoped independent report; it is not a fifth remaining imagery issue.
