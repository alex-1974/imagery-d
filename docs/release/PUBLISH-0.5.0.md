# v0.5.0 controlled source publication

## Accepted basis and final head

The feature checkpoint is `freeze/feature-0.5.0` at `c582c7f`;
`freeze/api-0.5.0` records the technically qualified `6692b08` API.
Neither checkpoint is moved by publication preparation. The complete initial
qualification is retained in promotion PR #233, including seven workflows,
twelve clean compiler/configuration cells, all dependency/artifact digests
and six full materialization references. Stabilization fixes were forwarded
to develop in #235.

The maintainer requested continuation after that qualification on 2026-12-04.
Publication preparation finalizes the changelog/notes and versioned install
guides, adds publish-v0.5.0.yml and connects the Pages workflow to it. These
changes do not alter the accepted production API. The final head must pass
all seven exact-head workflows again before promotion; the earlier green
head is inherited evidence, not its replacement.

The [pre-1.0 review disposition](REVIEW-POLICY.json) still applies to #220
only. Other technical gates remain required. The clean twelve-cell matrix
runs for promotion PRs and manual starts, avoiding duplicate release-branch
push runs; publication accepts pull-request evidence on the exact head.

## Promotion and immutable artifacts

1. Reconcile this branch with current main and inspect the final metadata diff.
   Run publication/doc artifact contract tests, workflow lint, Markdown
   examples and actual source-package checks. Confirm the dependency graph
   against DEPENDENCIES-0.5.0.json.
2. Require the latest successful exact-head runs of CI, Release Gate, feature
   references, M3 consumer/DDox, release readiness, release qualification and
   publication contracts. Reject missing, failed, cancelled or pending latest
   evidence. Confirm the readability-review waiver through the existing guard.
3. Mark #233 ready and promote release/0.5 to main with a regular merge guarded
   by the qualified SHA. Verify second-parent identity and identical trees.
4. Immediately annotate v0.5.0 on that exact main merge and push that version
   tag. Keep all existing feature/API/version tags unchanged. Record the
   annotation/signing disposition in the publication record.
5. publish-v0.5.0.yml independently verifies remote checkpoints, main identity,
   regular promotion, finalized notes/changelog, review disposition and the
   seven exact-head workflows. It repeats the checks before creating a draft.

The workflow builds source, complete Ddoc and evidence archives with SHA-256
checksums. It qualifies both default/no-io resolved graphs against the 0.5.0
snapshot. A separate job downloads the draft assets, verifies their checksums
and exact bytes, and consumes the unmodified source archive in both
configurations before publishing. Failed or inconsistent drafts are not
silently replaced; existing published assets are never overwritten.

## Pages and post-publication verification

Pages uses checksummed, published Ddoc assets. v0.5.0 becomes stable and gains
its immutable version directory; v0.4.0/v0.2.0 references remain available.
The historical resource repair stays limited to those known old releases.

The workflow-run trigger recognizes both v0.4.0 and v0.5.0 publishers. Because
the default branch may still carry older deployment configuration until
forward integration, explicitly dispatch the qualified main workflow after
publication when needed:

```sh
gh workflow run pages.yml --repo alex-1974/imagery-d --ref main -f version=v0.5.0
```

Verify the actual peeled remote tag, main/release metadata, asset SHA-256s,
downloaded default/no-io consumers, stable/versioned HTML, grouped module
overview and nested CSS/JS/icon responses. HTTP 200 on the index alone is
insufficient. Retain the successful run URLs and actual publication identity
in a post-release record, then forward release-only metadata/tooling and that
record to develop through a PR. DUB registration is not performed.
