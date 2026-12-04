# imagery-d v0.5.0 publication record

Published on 2026-12-04 at 10:42:01 UTC as a
[GitHub source release](https://github.com/alex-1974/imagery-d/releases/tag/v0.5.0).
Downloaded artifacts, independent consumers and deployed Pages were verified
on the same day. Imagery-d remains unregistered on DUB.

## Immutable identity

| Item | Commit or object |
| --- | --- |
| Feature checkpoint freeze/feature-0.5.0 | `c582c7f561de73dcaa8139080767aff8045658a4` |
| Technical API checkpoint freeze/api-0.5.0 | `6692b0894229fe1dcd53acfe892990e8b9812532` |
| Final qualified promotion head | `3685457e5099ffac5d3d7163486f261f2b2f6cec` |
| Main promotion [PR #233](https://github.com/alex-1974/imagery-d/pull/233) and peeled v0.5.0 tag | `f4aeb25bdbc50659a3dd506481012f505f32f457` |
| Annotated v0.5.0 tag object | `ce727702f42d58b31504ea985450d37b4060d648` |

Main is a regular promotion merge, with the qualified head as second parent
and an identical tree. Production source/tests remain identical to the accepted
API checkpoint. No existing checkpoint or version tag was moved. The configured
SSH signing agent refused signing; the release tag is annotated and unsigned,
as stated in its annotation. No verified signature is claimed.

## Qualification and publication

All seven exact-final-head workflows passed, including the
[clean twelve-cell matrix](https://github.com/alex-1974/imagery-d/actions/runs/47316081783).
That matrix covers six supported compilers in default/no-io, actual source
archives, API/lifetime contracts and the reduced Result projection runtime
control. Each default cell runs the complete 193-case / 20,991-pixel
materialization reference, four real JPEG regions, 34 failure/rollback checks
and GDAL handoff. The final metadata/workflow head was qualified independently
of its earlier technical checkpoints.

[Publication run 47317611053](https://github.com/alex-1974/imagery-d/actions/runs/47317611053)
succeeded on attempt 2. Attempt 1 stopped before creating release artifacts
because the GitHub issue API returned HTTP 502; the unchanged failed jobs were
retried without weakening checks or moving tags. The publisher independently
verified identity, review disposition, dependency snapshots and checksummed
artifacts. Its separate download/default/no-io source-consumer checks passed
before the draft became public.

The published evidence records the exact main/promotion/workflow identities
and both resolved dependency graphs against
[DEPENDENCIES-0.5.0.json](DEPENDENCIES-0.5.0.json).
Post-publication downloads were checked independently: all four expected
assets exist; all three payload digests match the published SHA-256 manifest;
DMD 2.113.0 and LDC 1.43.0 both consume the unchanged downloaded source in
default and no-io configurations.

| Downloaded payload | SHA-256 |
| --- | --- |
| `imagery-d-v0.5.0-source.tar.gz` | `8b02a5451f0b6ebbe34d56be8a16b2741a81720d8b5a435ced54e98f3ec7bcd3` |
| `imagery-d-v0.5.0-ddox.tar.gz` | `cc561113c9d0a0839ad6d28c5f7adaaf1b1199980887ad5c6c22ca86553b0717` |
| `imagery-d-v0.5.0-evidence.json` | `3996633bda234caa333460974edec717f24c11467b749e1aefdd8b2884a544b5` |

## Published reference

[Pages run 47318468437](https://github.com/alex-1974/imagery-d/actions/runs/47318468437)
completed successfully from qualified main. It consumes verified published
archives rather than rebuilding moving develop source.

Nineteen live HTTP checks verified:

- [Stable reference](https://alex-1974.github.io/imagery-d/) identifies v0.5.0
  and includes six namespace groups in the module overview.
- [Versioned v0.5.0](https://alex-1974.github.io/imagery-d/v0.5.0/) and nested
  Levels/module/function HTML match the released Ddoc bytes. The stable root
  differs only by its documented version-navigation link.
- Stable and versioned CSS, JavaScript and module-icon responses match the
  released resources. This verifies resource bytes, not just HTTP 200 on an index.
- [v0.4.0](https://alex-1974.github.io/imagery-d/v0.4.0/) and
  [v0.2.0](https://alex-1974.github.io/imagery-d/v0.2.0/) index bytes remain
  identical to their original checksummed archives. versions.json lists all
  three versions and identifies v0.5.0 as stable.

## Scope and retained limits

The existing explicit pre-1.0 waiver applies only to independent readability
review #220. It remains open for 1.0 and was not represented as performed.
The technical publication gates all passed. Generic owner-Result copying,
composition and older-DMD projection/temporary boundaries remain documented;
this release does not claim an upstream-wide repair.

The RGB-GeoTIFF dependency limitation, deployed Dunia integration/manual scene
acceptance, subscriber accounting and workspace rollout retain their separate
issues. Performance receipts retain their source/host/workload scope, including
the bounded resident-display 60-fps result; no new general frame-rate or platform
support claim follows from this release. This record and release-only tooling
are forwarded to develop after publication; the release tag/assets stay fixed.
