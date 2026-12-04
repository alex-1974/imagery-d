# v0.5.0 source release plan

Publication preparation follows the maintainer's 2026-12-04 continuation
request; see [the version-specific procedure](PUBLISH-0.5.0.md). The candidate
history below remains distinct from actual publication and its later record.

## Scope and identity

This is an unreleased pre-1.0 minor candidate after v0.4.0. It changes source
compatibility through the public Result migration. It establishes neither a
stable ABI nor v1 compatibility. The feature source is integration PR
[#232](https://github.com/alex-1974/imagery-d/pull/232), head
`288cb31f99263fcda45398459668c801a6cb62da`.
The qualified merge `c582c7f561de73dcaa8139080767aff8045658a4` is the
feature baseline and annotated freeze/feature-0.5.0 checkpoint.

`release/0.5` starts at that integrated develop commit. Stabilization may
correct contracts, tests, documentation, packaging and CI. New features stay
on develop. Do not move an existing checkpoint.

Included changes:

- Use error-d Result for fallible public image operations, owned outputs and
  migrated status APIs. Preserve error domains; share ImageOpError for the
  primitives. Predicates, provider statuses and hot paths retain their
  documented forms. See [ADR 0028](../adr/0028-unified-error-reporting.md).
- Check invalid and nonfinite parameters before writing, with operation-specific
  exceptions and execution-failure behavior still explicit.
- Qualify owned Result construction with narrowly typed compatibility bridges,
  strict API probes and an upstream removal canary. Generic owner-Result
  copying remains an explicit [upstream limitation](../result-ownership.md).
- Improve public Ddoc and actual runnable guides; group the generated homepage
  by module namespace, retaining descriptions, links and static resources.

## Qualification

Use the [API audit](API-AUDIT-0.5.0.md),
[readiness requirements](READINESS-0.5.0.md),
[candidate notes](NOTES-0.5.0.md) and
[migration guide](../how-to/migrate-0.5.md).

The supported platform remains Linux x86-64. Qualify DMD 2.111.0, 2.112.1,
2.113.0 and LDC 1.41.0, 1.42.0, 1.43.0 with DUB 1.40.0 in default/no-io.
The twelve-cell workflow uses published dependencies only, and compares each
resolved graph with [the candidate snapshot](DEPENDENCIES-0.5.0.json).
Local add-local/path replacements do not qualify that gate. The new direct
error-d range is `~>0.4.1`; the candidate resolves 0.4.2. Other resolved
dependencies match the recorded v0.4.0 graph; equality of versions does not
replace testing the new source.

Require all seven exact-head promotion workflows: CI, Release Gate, Feature
program references, M3 consumer/DDox, release readiness, release qualification
and publication contracts. Preserve source, archive, API/lifetime, independent
pixel/resource and documentation evidence. Reject a newer failed or pending
run rather than substituting an older successful run.

The independent readability review remains waived for 0.x under the existing
[maintainer policy](REVIEW-POLICY.json); #220 stays open for 1.0. No other gate
is waived. Record `freeze/api-0.5.0` only after the technical audit is accepted.

## Separate publication decision

Qualification does not publish v0.5.0. Keep the promotion PR to main draft
until a deliberate release decision. A future publication needs finalized
changelog/notes, version-specific publication automation, accepted API and
feature checkpoints, exact-head green workflows and a regular main merge
guarded by the qualified SHA. Only then create the annotated v0.5.0 tag,
publish checksummed artifacts, verify downloaded consumers and deploy released
documentation. Stable Pages and the v0.4.0 assets remain unchanged during
candidate qualification. DUB registration is not part of this candidate.

Dunia metadata/decoder/display integration #145/#146, manual multi-tool scene
acceptance #181/#187, retained-subscriber accounting #74 and workspace rollout
#16 remain separate. imageio-d PR #26 is not a released RGB-TIFF fix. Existing
performance receipts retain their source/host/workload scope, including the
resident 512-square CPU-display-only 60-fps qualification; no new universal
frame-rate or decoded-to-screen guarantee follows from this migration.
