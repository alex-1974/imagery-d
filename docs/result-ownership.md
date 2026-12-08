# Retained owners in Result storage

Imagery returns `error_d.Result` without changing that public type. Result
construction for retained raster payloads needs a narrow compatibility bridge
with the currently qualified DMD 2.113 frontend and error-d 0.4.2.

## Observed compiler boundary

With `-de`, the following Phobos-only program compiles on DMD 2.111.0 and
2.112.1, and fails on DMD 2.113.0:

```d
import std.sumtype : SumType;
struct Owner
{
    int* pointer;
    this(this) @safe nothrow @nogc {}
    ~this() @safe nothrow @nogc {}
}
@safe auto pack(Owner value)
{
    return SumType!(int, Owner)(value);
}
```

The diagnostic identifies the fresh `Storage.values_1` assignment in the
SumType constructor as an overlapping pointer-field access that cannot infer
`@safe`. The same constructor is reached by
`Result!(RasterLease!float, Error).success(owner)`. The register entry is
canonical TC-0020 when workspace context is available. This is an observed
compile/safety-inference limitation, not a demonstrated wrong-code defect.
The [D function safety rules](https://dlang.org/spec/function.html) explain
why overlapping pointer storage requires a proof beyond ordinary `@safe` code.

## Construction proof and scope

The internal `imagery.result.rasterSuccess` accepts only the exact raster-d
`RasterLease` type over `ubyte`, `ushort`, `float`, `double` or uint label storage, plus an integral
enum error type. It cannot accept a caller-defined owner, destructor or callback.
The uint admission supports exact marker-watershed IDs; it uses the same POD
lease backing/copy/move/destruction proof and strict constructor canary as the
other sample types, without widening the trusted constructor body.
Separate local packers handle exactly `OwnedRgbMaterialization!T` and
`MosaicFrame` in the modules defining those types.

These packers perform one operation: construct a fresh Result success value.
Its payload contains retained rasters and ordinary or immutable metadata.
Copying retains backing storage; moving transfers the handle; destruction
releases a retained reference. Static probes enforce safe, nonthrowing,
allocation-free payload copy/move/destruction. Packing reads no pixels,
manufactures no borrowed pointer and executes no provider or consumer callback.
SumType constructs the selected branch and sets its own discriminant.

The public operation still validates inputs, computes output and reports
failures in `@safe` code. Only the fresh-storage constructor call is trusted.
On frontends below 2.113 the direct constructor remains in use. The bridge
does not mark whole operations trusted or suppress diagnostics globally.

This is a construction adapter, not a replacement implementation of error-d.
Direct copies of whole owner-containing Result carriers still inherit the
upstream SumType copy-constructor inference limitation under strict flags.
Obtain a retained owner through `value()` when a second owner is needed;
the positive probe checks that operation in `@safe` code. Requalify general
carrier copying/composition in error-d rather than expanding these packers.

Keep owning Results in named local variables before inspecting them. The
DMD 2.111 Release materialization consumer needs an explicit scope around
one failure result: chaining its predicate directly into `enforce` triggers
an observed optimized temporary-cleanup crash after subsequent unrolled calls.
The retained [integration reproducer and workaround](https://github.com/alex-1974/imagery-d/blob/develop/docs/qualification/result-temporary-cleanup-2026-12-04.md)
describe the exact boundary; a small standalone probe did not reproduce it.
This is not a blanket qualification of arbitrary temporary expressions.

Older DMD versions also need a separate complete-value boundary when a large
composite Result is projected into a smaller owner Result. A named payload
alone is insufficient on DMD 2.111.0/2.112.1: forced inlining of the getter can
overwrite the smaller return buffer. The float/byte materialization wrappers
therefore use a private, non-inlined, safe complete-payload copy before
extracting the raster. No new trusted code or global compiler flag is added.
The retained `tests/api_contract/result_projection_runtime.d` reproduces the
boundary and checks the working form across the release matrix. Custom
consumer projections on those compilers require the same care; this does not
repair arbitrary error-d composition upstream.

## Regression and removal checks

`tools/verify-api-probes.sh` compiles the existing public positive controls and
`owned_result_positive.d` with DIP1000. DMD additionally uses `-de`; LDC output
is checked for safety-deprecation diagnostics while keeping unrelated upstream
LLVM-version notices visible. No caller trust annotation is required.

The strict DMD `result_storage_canary.d` checks that the direct upstream
constructor is safe on older supported frontends and still requires the bridge
from 2.113 onward. Once upstream construction becomes safe, this canary fails
and requires the bridges to be removed or requalified. Ordinary-mode
`__traits(compiles)` is insufficient because a deprecated call still compiles.

The runtime owner test releases the original lease and the Result, then reads
the pixel through an extracted owner. The ordinary consumers, materialization
and mosaic reference tests exercise the actual returned owners and failure
paths. No numerical algorithm or public Result type changes here.
