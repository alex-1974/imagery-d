# Open-issue implementation record — 2026-12-07

The maintainer requested autonomous handling of all 16 open imagery-d issues.
The starting development commit is `be828ae9ef6198357f8575f3c1a2d002e1e301ef`.
Work uses an isolated checkout; existing dirty user work is preserved. Canonical
workspace files remain hardlinks. Integration targets develop through reviewed,
qualified PRs; this task does not itself assign a release or promote main.

| Issue | Required result | Current state |
| --- | --- | --- |
| #240 | Exact orientation, rotation, affine/projective grids and sampling | Implemented and locally qualified; exact-head hosted integration pending |
| #243 | Distances, skeletons, cleanup, reconstruction, footprints | Implemented in isolated mask-topology branch; reference/precision qualification in progress |
| #244 | Ordered contours, holes, isolines and bounded simplification | Pending; follows mask topology |
| #245 | Image-level color corrections, channel mixing, 1D/3D LUTs, pseudocolor | Pending |
| #246 | Deterministic marker-controlled watershed | Pending; follows distance/marker consumer |
| #247 | Reproducible restoration quality/cost decisions | Measured candidates; evidence-based research disposition pending |
| #249 | Separate line/circle Hough decisions with exact controls | Measured candidates; evidence-based research disposition pending |
| #250 | Flow quality/cost and validity/confidence decision | Measured candidates; evidence-based research disposition pending |
| #74 | Multi-subscriber retained-resource accounting experiment and decision | Pending; no foreign refcount API assumption |
| #145 | Released decoder and real Dunia metadata handoff | Recheck dependency and deployed consumer |
| #146 | Complete satellite/orthophoto consumer pipeline | Locate and exercise real consumer |
| #187 | Reviewed scenes and shared multi-tool acceptance | Locate existing scenes/reviews; do not invent manual approval |
| #181 | Close feature-program umbrella after #187 acceptance | Dependency on #187 |
| #16 | Confirm workspace-wide compiler matrix rollout | Audit sibling repositories and evidence |
| #220 | Unfamiliar-reader documentation review and corrections | Perform actual review; author audit alone does not close it |
| #237 | Core-feature umbrella with composed consumers | Depends on #240 and #243–#246 |

Implementations must retain the shared channel/domain/alpha/validity, ownership,
failure, budget, cancellation, public documentation and independent-reference
requirements. An open acceptance criterion stays open until observed evidence
supports completion. Research deferral is valid only after the requested work,
not as a substitute for an unperformed experiment.
