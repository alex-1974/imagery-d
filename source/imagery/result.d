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
Why an image operation did not run. A failed operation leaves its output
arrays unchanged.
+/
enum ImageOpError : ubyte
{
    /// The width or height is zero, or `width * height` does not match the length of an input array.
    invalidSize,
    /// An output array is shorter than the operation needs.
    outputTooShort,
    /// A radius, sigma, threshold, spacing or seed lies outside its allowed range.
    invalidParameter,
    /// A worker thread could not run, or a callback reported failure.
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
