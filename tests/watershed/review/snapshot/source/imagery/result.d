/++
Report whether an image operation worked, and why not. Operations that write
into your arrays return an `ImageOpResult`. Check it with `hasValue` for
success or `hasError` and `error()` for the reason. Operations that also
produce one value return an `ImageOpValue!T`.

This module forwards `Result` from the `error_d` module of the error-d package.
Nothing here is thrown: a bad size,
a short output array or an out-of-range parameter comes back as a value.
+/
module imagery.result;

public import error_d : Result;

/++
Why an image operation did not succeed. The first three reasons are found
before the operation writes anything, so your output arrays stay as they were.
After `executionFailed` some rows may already be written; treat the output as
undefined.
+/
enum ImageOpError : ubyte
{
    /// The width or height is zero, or `width * height` does not match the length of an input array.
    invalidSize,
    /// An output array is shorter than the operation needs.
    outputTooShort,
    /// A radius, sigma, threshold, tolerance, epsilon, spacing or seed lies outside its allowed range, or is not a finite number.
    invalidParameter,
    /// A worker thread could not run, or a callback reported failure. The output may be partly written.
    executionFailed,
}

/++
The result of an operation that fills your arrays and returns nothing else.
It is empty until the operation has run. After the call it holds either
success or an `ImageOpError`.
+/
alias ImageOpResult = Result!(void, ImageOpError);

/++
The result of an operation that returns one value, such as a count.

Params:
    T = Type of the value on success.
+/
alias ImageOpValue(T) = Result!(T, ImageOpError);

///
@safe pure nothrow @nogc unittest
{
    ImageOpResult none;
    assert(none.isEmpty);                       // not run yet is not success

    const bad = ImageOpResult.failure(ImageOpError.invalidSize);
    assert(bad.hasError && bad.error() == ImageOpError.invalidSize);

    const good = ImageOpValue!size_t.success(3);
    assert(good.hasValue && good.value() == 3);
}

// Internal owner packing only. The Result public type remains error_d.Result.
// Phobos SumType's fresh-storage assignment is inferred @system for retained
// rasters on DMD 2.113. Trust only that constructor, with these exact payloads:
// RasterLease retains its backing by safe, nonthrowing copy/move/destruction;
// the error is an integral enum without user hooks. No pixel memory is read,
// no borrowed pointer is manufactured, and the tag is set by SumType itself.
// See docs/result-ownership.md for the proof and strict compiler probes.
package(imagery) Result!(RasterLease!Sample, E)
rasterSuccess(E, Sample)(RasterLease!Sample owner)
@safe nothrow @nogc
if ((is(Sample == ubyte) || is(Sample == ushort) ||
     is(Sample == float) || is(Sample == double) || is(Sample == uint)) &&
    is(E == enum) && std.traits.isIntegral!(std.traits.OriginalType!E))
{
    import std.algorithm.mutation : move;
    alias Owner = RasterLease!Sample;
    static assert(__traits(compiles, () @safe nothrow @nogc {
        Owner source;
        auto copy = source;
        auto transferred = move(copy);
    }), "Owner copy, transfer and destruction must remain safe");
    alias R = Result!(Owner, E);
    static if (__VERSION__ < 2113)
        return R.success(owner);
    else
    {
        // The strict upstream canary requires removal once this is safe.
        static R pack(Owner value) @trusted nothrow @nogc
        {
            return R.success(value);
        }
        return pack(owner);
    }
}

private import raster.backing : RasterLease;
private import std.traits;

@safe nothrow @nogc unittest
{
    enum Error : ubyte { rejected }
    auto result = rasterSuccess!Error(RasterLease!float.init);
    assert(result.hasValue); // A successful empty lease is a factory probe only.
    auto integerLabels = rasterSuccess!Error(RasterLease!uint.init);
    assert(integerLabels.hasValue);
    auto owner = result.value();
    assert(owner.view().planeCount == 0);
    static assert(!__traits(compiles, rasterSuccess!Error(17)));
    static assert(!__traits(compiles,
        rasterSuccess!string(RasterLease!float.init)));
}

// An extracted owner must retain storage after both the source owner and the
// result have been released. Raw allocation is test setup, not a public API.
@system unittest
{
    import core.stdc.stdlib : malloc;
    import std.exception : enforce;
    import raster : OwnedByteResource, PlaneByteLayout, Region2D,
        tryAdoptMallocResource, tryImportOwnedRaster;
    enum Error : ubyte { rejected }
    auto memory = cast(ubyte*)malloc(1);
    enforce(memory !is null);
    memory[0] = 73;
    OwnedByteResource bytes;
    enforce(tryAdoptMallocResource(memory, 1, bytes));
    PlaneByteLayout[1] layout = [PlaneByteLayout(0, 1, 1)];
    RasterLease!ubyte input;
    enforce(tryImportOwnedRaster!ubyte(bytes, layout[], Region2D(0, 0, 1, 1), input).ok);
    bytes = OwnedByteResource.init;
    auto result = rasterSuccess!Error(input);
    input = RasterLease!ubyte.init;
    auto retained = result.value();
    result = typeof(result).init;
    ubyte sample;
    enforce(retained.view().trySample(0, 0, 0, sample) && sample == 73);
}
