# Open-issue implementation record — updated 2026-12-08

The maintainer requested autonomous handling of all 16 open imagery-d issues.
The starting development commit is `be828ae9ef6198357f8575f3c1a2d002e1e301ef`.
Work uses an isolated checkout; existing dirty user work is preserved. Canonical
workspace files remain hardlinks. Integration targets develop through reviewed,
qualified PRs; this task does not itself assign a release or promote main.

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
| #74 | Multi-subscriber retained-resource accounting experiment and decision | Integrated through #278 as 6cd636b; closed serial delivery ADAPT / production DEFER, independent counterprobes and five exact-head workflows pass; push checks pending |
| #145 | Released decoder and real Dunia metadata handoff | imageio-d PR #27 candidate prepared; independent native-format fixes qualified locally; released decoder and deployed viewport/cache still pending |
| #146 | Complete satellite/orthophoto consumer pipeline | Actual Dunia application repository located; explicit headless image-preview integration in progress, no deployed GUI claim |
| #187 | Reviewed scenes and shared multi-tool acceptance | Independent project/chat/scene provenance audit integrated by #274; recovered partial feedback does not complete the current manual multi-tool corpus |
| #181 | Close feature-program umbrella after #187 acceptance | Library feature slice complete; umbrella remains dependent on real multi-tool #187 acceptance |
| #16 | Confirm workspace-wide compiler matrix rollout | Current rollout repairs and exact evidence in docs/research/workspace-matrix-progress-2026-12-08.md; remaining sibling gaps stay open |
| #220 | Unfamiliar-reader documentation review and corrections | Integrated through #277 as 48a404b; independent current-family review complete, all PR/push workflows pass; no future v1 approval |
| #237 | Core-feature umbrella with composed consumers | Completed by #240 and #243–#246; marker/distance composed consumer integrated |

Implementations must retain the shared channel/domain/alpha/validity, ownership,
failure, budget, cancellation, public documentation and independent-reference
requirements. An open acceptance criterion stays open until observed evidence
supports completion. Research deferral is valid only after the requested work,
not as a substitute for an unperformed experiment.
