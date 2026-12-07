# Open-issue implementation record — 2026-12-07

The maintainer requested autonomous handling of all 16 open imagery-d issues.
The starting development commit is `be828ae9ef6198357f8575f3c1a2d002e1e301ef`.
Work uses an isolated checkout; existing dirty user work is preserved. Canonical
workspace files remain hardlinks. Integration targets develop through reviewed,
qualified PRs; this task does not itself assign a release or promote main.

| Issue | Required result | Current state |
| --- | --- | --- |
| #240 | Exact orientation, rotation, affine/projective grids and sampling | Integrated through #269 as f567b25; all five PR and four push workflows pass |
| #243 | Distances, skeletons, cleanup, reconstruction, footprints | Implemented and qualified: six compilers plus v3, 2665 reference cases each, archives, guide, rendered API and normal-release costs; integration pending |
| #244 | Ordered contours, holes, isolines and bounded simplification | Pending; follows mask topology |
| #245 | Image-level color corrections, channel mixing, 1D/3D LUTs, pseudocolor | Implemented in isolated color branch; independent reference/API/consumer qualification underway |
| #246 | Deterministic marker-controlled watershed | Pending; follows distance/marker consumer |
| #247 | Reproducible restoration quality/cost decisions | Integrated through #270 as b18453b; measured defer/reject dispositions retained; post-merge workflows pending |
| #249 | Separate line/circle Hough decisions with exact controls | Integrated through #270 as b18453b; measured defer/reject dispositions retained; post-merge workflows pending |
| #250 | Flow quality/cost and validity/confidence decision | Integrated through #270 as b18453b; measured defer/reject dispositions retained; post-merge workflows pending |
| #74 | Multi-subscriber retained-resource accounting experiment and decision | Pending; no foreign refcount API assumption |
| #145 | Released decoder and real Dunia metadata handoff | Recheck dependency and deployed consumer |
| #146 | Complete satellite/orthophoto consumer pipeline | Locate and exercise real consumer |
| #187 | Reviewed scenes and shared multi-tool acceptance | Locate existing scenes/reviews; do not invent manual approval |
| #181 | Close feature-program umbrella after #187 acceptance | Dependency on #187 |
| #16 | Confirm workspace-wide compiler matrix rollout | Audit sibling repositories and evidence |
| #220 | Unfamiliar-reader documentation review and corrections | Authorized independent agents reviewed mature/new families; concrete corrections and final confirmation underway |
| #237 | Core-feature umbrella with composed consumers | Depends on #240 and #243–#246 |

Implementations must retain the shared channel/domain/alpha/validity, ownership,
failure, budget, cancellation, public documentation and independent-reference
requirements. An open acceptance criterion stays open until observed evidence
supports completion. Research deferral is valid only after the requested work,
not as a substitute for an unperformed experiment.
