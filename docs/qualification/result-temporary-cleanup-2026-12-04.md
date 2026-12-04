# Materialization Result temporary cleanup — 2026-12-04

## Observed failure

Integration PR #232 at `850650748ca33a40d4824d722ac8ad37a1bc3369` passed
four workflows. The DMD 2.111.0 Release materialization consumer in
[readiness run 47303591750](https://github.com/alex-1974/imagery-d/actions/runs/47303591750)
failed with SIGSEGV. The corresponding LDC 1.41.0 job passed.

The failure reproduces locally with DUB 1.40.0:

```sh
dub-dlang-baseline build --root=tests/materialization --compiler=dmd-2.111.0 --build=release --force
python3 tools/verify-materialization.py tests/materialization/materialization-consumer
```

The failing source chains `tryMaterializeRgbOwned!Spec(...).hasError` directly
into `enforce`, before 24 unrolled policy/type calls. GDB with `DFLAGS=-g`
retaining Release optimization locates the fault in the inlined error-d
Result destructor at error_d.d:193: its `destroying = true` store uses a null
this pointer during end-of-iteration cleanup, after the policy calls. This
identifies an optimized cleanup/integration boundary; it does not establish
an independently reduced compiler or error-d defect. A small isolated Result
failure/temporary probe does not reproduce the crash. No upstream report or
generic compiler diagnosis is claimed.

## Scoped workaround and evidence

The consumer now names that Result in a small lexical scope, checks the same
failure predicate, and destroys it before the policy calls. No library
algorithm, expected value, assertion, compiler option or tolerance is changed.
The original source/command above retain the failing case; the scope is not
an assertion that arbitrary temporary Result expressions are qualified.

The corrected DMD 2.111.0 Release consumer passes all 193 cases / 20,991 pixels,
four real JPEG regions, 34 structured failure/rollback checks and the GDAL
handoff after decoder storage release. The released imageio-d RGB-TIFF
unsupportedLayout limit remains explicit. Hosted checks on the corrected
head must pass again before integration.

The general owner-Result copy limitation and construction bridge remain
separate; see [owner storage](../result-ownership.md). Requalify the chained
temporary when the underlying cleanup boundary is reduced or corrected.
