# Composite Result projection — 2026-12-04

## Failure and reduction

The first clean 0.5.0 qualification at `d7ecd74` fails the default unit suite
with SIGSEGV on DMD 2.111.0 and 2.112.1, while their no-io cells pass.
[Run 47306105004](https://github.com/alex-1974/imagery-d/actions/runs/47306105004)
retains the original failures. The same failure reproduces locally with
DUB 1.40.0 and the released dependency graph.

A hardware watchpoint on the I/O unittest's saved return address identifies
`materializeRgbUbyteRaster`: copying the large success payload through
error-d's forced-inlined `Result.value()` overwrites the caller's smaller
raster-Result return buffer. Its saved return address becomes 1. A named
intermediate payload alone does not prevent the failure.

[The reduced program](../../tests/api_contract/result_projection_runtime.d)
uses only error-d, an owner with copy/destruction hooks, a composite value and
a projection to a smaller Result. It has no imagery, imageio, raster, decoder,
allocation or image arithmetic dependency. Compile it as a DUB single-file
project with the selected compiler; the standard variant must pass:

```sh
dub-dlang-baseline run --single tests/api_contract/result_projection_runtime.d --compiler=dmd-2.111.0 --build=release --force
DFLAGS=-version=DirectProjection dub-dlang-baseline run --single tests/api_contract/result_projection_runtime.d --compiler=dmd-2.111.0 --build=release --force
```

The second command is a diagnostic reproduction of the broken form, not a
required successful qualification command. NamedProjection retains the
insufficient named-only attempt.

| Reduced form | DMD 2.111.0 | DMD 2.112.1 | DMD 2.113.0 |
| --- | --- | --- | --- |
| Chained or named-only projection | SIGSEGV | SIGSEGV | Pass |
| Complete payload copied across an explicit non-inlined boundary | Pass | Pass | Pass |

The plain whole-value, extraction-only and small-value-only controls pass on
DMD 2.111.0. This locates the integration failure; it is not a proof that all
error-d composition or ownership patterns work. No upstream fix/report is
claimed here.

## Correction and permanent checks

Both float and byte raster convenience wrappers now copy the complete
OwnedRgbMaterialization through a private, concretely typed non-inlined
function before projecting its retained raster. The function remains
`@safe nothrow @nogc`; no new trusted region, public API, global compiler flag
or payload representation is introduced. The float wrapper also uses the
existing typed success-construction bridge, and positive API probes now
instantiate both wrappers explicitly.

The unit regression checks the byte wrapper and retains the float owner after
its temporary result is destroyed. The reduced standard program runs in every
release-qualification cell. All six default cells additionally run the full
Release materialization reference. Both older DMD default unit suites pass
locally with the non-inlined extraction boundary; the current hosted head
must be requalified rather than inheriting the failed candidate's status.

## Consumer JSON projection

At `bb42a9c`, eleven of twelve clean cells pass, including the corrected
older-DMD default unit suites. DMD 2.112.1 still fails the Release
materialization consumer while its JSON-producing functions extract full
Result payloads through inlined getters. GDB reproduces the failure locally
in the caller's array-append path. The same complete-value boundary is now
used in the consumer before projecting payloads into JSON. RGB array and
native-plane payloads are extracted once before iteration; all sample,
metadata and rollback assertions remain unchanged.

The corrected local DMD 2.112.1 Release reference passes all 193 cases /
20,991 pixels, four real JPEG regions, 34 failure/rollback checks and GDAL
handoff. This is a consumer use of the documented boundary, not a change to
the numerical oracle or a claim that arbitrary upstream Result composition
is repaired. The final hosted candidate must pass all twelve cells again.

This is separate from the constructor safety-inference limit and the
[chained temporary cleanup case](result-temporary-cleanup-2026-12-04.md).
Review/removal requires the reduced direct form and actual convenience
wrappers to pass on the supported compilers without the boundary.
