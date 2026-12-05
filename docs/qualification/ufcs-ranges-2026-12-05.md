# UFCS and image ranges qualification

Date: 2026-12-05. Scope: #251, #252 and the composition decision #253.
Base: `3727eb7e505e2932c68a34d5a4c0241d603ca7e4` on `develop`.
These are author-run local checks, not release or independent consumer acceptance.

## Result and contracts

The [calling-form inventory](../public-calling-forms.md) covers the 44 published
modules and records intentional receiver/order exceptions. Representative public
UFCS forms compile without changing existing parameter order. Probes exposed two
existing template defects: luminance analysis's scoped static-array slice and
exposure curves' generic owning-success construction. Both use the existing
scoped execution/typed raster-success boundaries after the fixes.

Opt-in `imagery.ranges` provides read-only channel sample, row and tile traversal.
Borrowed callbacks and retained leases have distinct lifetime contracts; source
geometry, signed strides and raw values remain explicit. Finite pointwise input
ranges can be collected into caller storage. Spatial kernels still require their
documented two-dimensional inputs. See the [complete guide](../how-to/ufcs-and-ranges.md).

[ADR 0029](../adr/0029-image-ranges-and-composition.md) accepts these adapters and
defers a custom lazy spatial pipeline. The [measured receipt](../benchmarks/image-ranges-2026-12-05.json)
records commands, 54 source hashes, allocation counts, logical active payload and
raw timing rounds. Logical payload is not process peak RSS; the bounded prototype
does not qualify a general resize or cached tile pipeline.

## Local checks

The six compilers are DMD 2.111.0, 2.112.1 and 2.113.0, and LDC 1.41.0, 1.42.0
and 1.43.0. Commands use the existing `dub-dlang-baseline` launcher.

| Check | Result |
| --- | --- |
| `tools/test-compiler-matrix.sh` | All 12 default/no-io cells pass; 41/40 module unittests respectively |
| `tools/verify-api-probes.sh` | All 12 compiler/configuration cells pass, including intended UFCS and DIP1000 controls |
| `tools/verify-image-ranges.sh` | All six compilers pass in debug and in `RANGE_BUILD=optimized-checks` with assertions active |
| Additional retained category and nested-container borrow probes | All six compilers accept the positive fixture and reject the escape |
| `tools/verify-archived-consumer.sh` | Four Release cells pass: DMD 2.111.0/LDC 1.43.0, default/no-io, staged archive tree `637ae93fadc4e8a1f9063c8a7574597d24973dda` |
| `tools/build-docs.sh` | DMD 2.113.0 rendered documentation passes: 1,259 public declarations, zero failures; all three new type examples checked |
| Actual Markdown guide example | Compiles and runs with DMD 2.111.0 and LDC 1.43.0 |
| Benchmark reproduction | LDC 1.43.0 Release, CPU affinity fixed; all four bounded composition variants match, independent public-area comparison passes |
| Patch and workflow syntax | `git diff --check`, Python compilation and YAML parsing pass |

The first hosted package preflight caught relative ADR links to evidence/test
files excluded from consumer archives. Those references now pin the measured
candidate on GitHub, preserving archive filtering and discoverable evidence.

Range consumers cover four numeric types, padded planar/interleaved layouts,
both stride signs, ROI coordinates, cursor/slice laws, clipped tiles, owner
release/retention, raw floating-point values, callbacks and partial collection.
Strict compile-negative fixtures reject sample/row/tile/container borrow escapes,
infinite or wrong-element input, unsupported spatial laziness and status chaining.
The benchmark records zero GC allocation during prepared, borrowed, retained and
mask-filtered traversal. It also reports adapter overhead rather than claiming
these checked adapters replace prepared loops.

The local matrix reuses installed dependencies; hosted exact-head checks remain
the merge gate. No stable Pages deployment, registry publication, independent
readability review (#220), retained-memory accounting (#74) or real Dunia
acceptance (#187) is claimed. The new API belongs to development after v0.5.0.
