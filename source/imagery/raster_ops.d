/++
Apply image operations directly to typed, strided raster regions. Start with
`tryGaussianBlurOwned` for selected numeric channels or `tryResizeNearestOwned`
for exact sample selection. Results reuse raster-d owners; no color, alpha or
NoData meaning is inferred from channel count. Import this module directly.

The shared contracts and admitted combinations are described in
`docs/raster-operator-contracts.md`. These adapters complement the existing
slice/workspace APIs; they do not replace their allocation-sensitive paths.
+/
module imagery.raster_ops;

import imagery.result : Result, rasterSuccess;
import imagery.analysis.primitives : gaussianBlur;
import raster : RasterView, RasterLease, Region2D, OwnedByteResource,
    PlaneByteLayout, tryAdoptMallocResource, tryImportOwnedRaster;
import std.math : isFinite;
import std.algorithm : min;
import core.int128 : Cent, mul, udivmod;

/// Choose the numerical interpretation of samples, independently of color encoding.
enum ImageSampleDomain : ubyte
{
    /// Keep numeric values. Selected floating samples must be finite.
    raw,
    /// Divide unsigned samples by their maximum; selected floats must be in [0,1].
    normalized
}

/// Bound explicit pixel/scratch payload. `.init` permits no allocation.
struct ImageOperationLimits
{
    /// Maximum newly owned pixel bytes; excludes raster metadata and existing inputs.
    size_t maxResultBytes;
    /// Maximum algorithm scratch payload; excludes GC/allocator overhead and metadata.
    size_t maxWorkBytes;
    /// Optional synchronous cancellation query; borrowed during this operation only.
    bool delegate() @safe cancelled;
}

/// Admit explicit pixel and scratch budgets; default limits admit neither.
@safe unittest
{
    ImageOperationLimits none;
    assert(none.maxResultBytes == 0 && none.maxWorkBytes == 0 && none.cancelled is null);
    auto limits = ImageOperationLimits(1024, 4096);
    assert(limits.maxResultBytes == 1024 && limits.maxWorkBytes == 4096);
}

/// A failed raster operation; `.init` is an error, not success.
enum RasterImageError : ubyte
{
    /// The raster has no usable dimensions or planes.
    invalidSource,
    /// The source ROI is empty, outside the source or unrepresentable.
    invalidRegion,
    /// Channel selection does not have one flag per source plane.
    invalidChannels,
    /// A supplied mask is not a single-plane, full-source-sized byte view.
    invalidMask,
    /// A parameter, domain or target shape is unsupported or unrepresentable.
    invalidParameter,
    /// Pixel or scratch payload exceeds its explicit limit.
    budgetExceeded,
    /// Owned raster allocation or import failed.
    allocationFailed,
    /// A checked raster read or write failed.
    sampleFailure,
    /// An input/computed sample is nonfinite, outside its domain or unavailable.
    invalidSample,
    /// The optional cancellation query requested cancellation.
    cancelled
}

private enum supported(T) = is(T == ubyte) || is(T == ushort) || is(T == float) || is(T == double);
private alias Status = Result!(void, RasterImageError);

private bool payload(size_t w, size_t h, size_t channels, size_t bytes, out size_t result)
@safe pure nothrow @nogc
{
    if (!w || !h || !channels || w > size_t.max / h) return false;
    const n = w * h;
    if (n > size_t.max / channels || n * channels > cast(size_t)ptrdiff_t.max / bytes) return false;
    result = n * channels * bytes;
    return true;
}

private Status preflight(T)(scope RasterView!T source, Region2D roi,
    scope RasterView!ubyte mask) @safe nothrow @nogc
{
    if (!source.width || !source.height || !source.planeCount ||
        source.width > cast(size_t)ptrdiff_t.max || source.height > cast(size_t)ptrdiff_t.max)
        return Status.failure(RasterImageError.invalidSource);
    size_t bytes;
    if (!roi.width || !roi.height || roi.x > source.width || roi.y > source.height ||
        roi.width > source.width - roi.x || roi.height > source.height - roi.y ||
        !payload(roi.width, roi.height, source.planeCount, T.sizeof, bytes))
        return Status.failure(RasterImageError.invalidRegion);
    if (mask.planeCount && (mask.planeCount != 1 || mask.width != source.width || mask.height != source.height))
        return Status.failure(RasterImageError.invalidMask);
    return Status.success();
}

// The only raw transition: adopt a fresh malloc allocation, releasing it on
// failed adoption. No view/pointer escapes; raster-d owns layout validation.
private bool allocateBytes(size_t count, ref OwnedByteResource backing) @trusted nothrow @nogc
{
    import core.stdc.stdlib : malloc, free;
    auto memory = malloc(count);
    if (memory is null) return false;
    if (!tryAdoptMallocResource(memory, count, backing)) { free(memory); return false; }
    return true;
}

private bool allocateRaster(T)(size_t w, size_t h, size_t channels, size_t bytes,
    ref RasterLease!T output) @safe
{
    OwnedByteResource backing;
    if (!allocateBytes(bytes, backing)) return false;
    auto layouts = new PlaneByteLayout[channels];
    foreach (c; 0 .. channels)
        layouts[c] = PlaneByteLayout(c * T.sizeof,
            cast(ptrdiff_t)(w * channels * T.sizeof), cast(ptrdiff_t)(channels * T.sizeof));
    return tryImportOwnedRaster!T(backing, layouts, Region2D(0, 0, w, h), output).ok;
}

private bool cancelled(scope ImageOperationLimits limits) @safe
{ return limits.cancelled !is null && limits.cancelled(); }

private bool validAt(scope RasterView!ubyte validity, size_t x, size_t y) @safe nothrow @nogc
{
    if (!validity.planeCount) return true;
    ubyte value;
    return validity.trySample(0, x, y, value) && value != 0;
}

private float convert(T)(T value, ImageSampleDomain domain) @safe pure nothrow @nogc
{
    static if (is(T == ubyte) || is(T == ushort))
        return domain == ImageSampleDomain.normalized ? cast(float)value / T.max : cast(float)value;
    else return value;
}

/++
Blur selected numeric channels into an independent float raster. Unsigned input
can be kept raw or explicitly normalized. Float input retains its numeric domain.
There is no transfer decoding or alpha association conversion: select color,
alpha and auxiliary planes deliberately. Unselected float planes retain their
values, including nonfinite values; unsigned planes undergo the chosen conversion.

The radius is round(3*sigma), using the existing float Gaussian kernel and its
arithmetic; a zero radius copies its input without evaluating an underflowing
kernel denominator. Read a full-source halo around the ROI and replicate at the source
boundary, so subregion output agrees with cropping a whole-source operation.
A selection byte blends original/blurred values with coverage byte/255. Zero
coverage preserves the converted original exactly. A validity zero in an affected
channel's halo rejects the operation; no missing-data renormalization is inferred.
All affected halo samples must be finite, and in [0,1] for normalized float input.

Params:
 T = ubyte, ushort or float; double input is deliberately not narrowed implicitly.
 source = Borrowed source; keep its backing alive and stable during the call.
 roi = Nonempty output rectangle in source-view-relative pixel coordinates.
 affected = One flag per plane; false preserves the converted source plane.
 sigma = Finite positive Gaussian standard deviation in source pixels.
 domain = Raw values or explicit unsigned normalization/float unit interval.
 limits = Result/scratch payload limits and optional cancellation query.
 selection = Optional full-source single-plane byte editing coverage; empty means full coverage.
 validity = Optional full-source single-plane byte validity; zero means unavailable.

Returns: Independent interleaved float owner, or a RasterImageError. No partial
owner is published on returned failure; the source is never changed. Output
coordinates start at (0,0) and correspond to roi's source origin.
Throws: Metadata/scratch allocation and cancellation-query exceptions propagate.
Cancellation is checked per row/plane and after each primitive invocation; an
individual Gaussian invocation cannot be interrupted. Scratch admission reserves
three halo-sized float planes plus the kernel, even when no plane is affected.
+/
Result!(RasterLease!float, RasterImageError) tryGaussianBlurOwned(T)(scope RasterView!T source,
    Region2D roi, scope const(bool)[] affected, float sigma, ImageSampleDomain domain,
    scope ImageOperationLimits limits, scope RasterView!ubyte selection = RasterView!ubyte.init,
    scope RasterView!ubyte validity = RasterView!ubyte.init) @safe
if (is(T == ubyte) || is(T == ushort) || is(T == float))
{
    alias R = Result!(RasterLease!float, RasterImageError);
    const checked = preflight(source, roi, selection);
    if (checked.hasError) return R.failure(checked.error());
    const validMask = preflight(source, roi, validity);
    if (validMask.hasError) return R.failure(validMask.error());
    if (affected.length != source.planeCount) return R.failure(RasterImageError.invalidChannels);
    const radiusValue = cast(double)sigma * 3 + 0.5;
    if (!isFinite(sigma) || sigma <= 0 || radiusValue >= cast(double)(ptrdiff_t.max / 8) ||
        (domain != ImageSampleDomain.raw && domain != ImageSampleDomain.normalized))
        return R.failure(RasterImageError.invalidParameter);
    // Match the existing primitive's float radius arithmetic exactly.
    const radius = cast(size_t)(sigma * 3.0f + 0.5f);
    const left = roi.x > radius ? roi.x - radius : 0;
    const top = roi.y > radius ? roi.y - radius : 0;
    const right = roi.x + roi.width + min(radius, source.width - roi.x - roi.width);
    const bottom = roi.y + roi.height + min(radius, source.height - roi.y - roi.height);
    const w = right - left, h = bottom - top;
    size_t resultBytes, planeBytes;
    if (!payload(roi.width, roi.height, source.planeCount, float.sizeof, resultBytes) ||
        !payload(w, h, 1, float.sizeof, planeBytes)) return R.failure(RasterImageError.invalidParameter);
    const kernelBytes = (2 * radius + 1) * float.sizeof;
    if (planeBytes > (size_t.max - kernelBytes) / 3 ||
        resultBytes > limits.maxResultBytes || planeBytes * 3 + kernelBytes > limits.maxWorkBytes)
        return R.failure(RasterImageError.budgetExceeded);
    if (cancelled(limits)) return R.failure(RasterImageError.cancelled);
    RasterLease!float candidate;
    if (!allocateRaster(roi.width, roi.height, source.planeCount, resultBytes, candidate))
        return R.failure(RasterImageError.allocationFailed);
    bool writable;
    scope auto output = candidate.tryWritableView(writable);
    if (!writable) return R.failure(RasterImageError.allocationFailed);
    auto dense = new float[w * h], blurred = new float[w * h];
    foreach (c; 0 .. source.planeCount)
    {
        if (affected[c])
        {
            foreach (y; 0 .. h)
            {
                if (cancelled(limits)) return R.failure(RasterImageError.cancelled);
                foreach (x; 0 .. w)
                {
                    T value;
                    if (!source.trySample(c, left + x, top + y, value)) return R.failure(RasterImageError.sampleFailure);
                    const sample = convert(value, domain);
                    if (!validAt(validity, left + x, top + y) || !isFinite(sample) ||
                        (domain == ImageSampleDomain.normalized && (sample < 0 || sample > 1)))
                        return R.failure(RasterImageError.invalidSample);
                    dense[y * w + x] = sample;
                }
            }
            if (radius == 0) blurred[] = dense[];
            else
            {
                const status = dense.gaussianBlur(w, h, sigma, blurred);
                if (status.hasError) return R.failure(RasterImageError.invalidParameter);
            }
        }
        foreach (y; 0 .. roi.height)
        {
            if (cancelled(limits)) return R.failure(RasterImageError.cancelled);
            foreach (x; 0 .. roi.width)
            {
                T original;
                if (!source.trySample(c, roi.x + x, roi.y + y, original)) return R.failure(RasterImageError.sampleFailure);
                float value = convert(original, domain);
                if (affected[c])
                {
                    ubyte weight = 255;
                    if (selection.planeCount && !selection.trySample(0, roi.x + x, roi.y + y, weight))
                        return R.failure(RasterImageError.sampleFailure);
                    if (weight)
                    {
                        const mapped = blurred[(roi.y + y - top) * w + roi.x + x - left];
                        if (weight == 255) value = mapped;
                        else if (mapped != value)
                            value = cast(float)(cast(double)value + (cast(double)weight / 255) * (cast(double)mapped - value));
                        if (!isFinite(value)) return R.failure(RasterImageError.invalidSample);
                    }
                }
                if (!output.trySetSample(c, x, y, value)) return R.failure(RasterImageError.sampleFailure);
            }
        }
    }
    return rasterSuccess!RasterImageError(candidate);
}

/// Compose blur, Levels and nearest resize using UFCS and independent raster-d owners.
@system unittest
{
    import core.stdc.stdlib : malloc;
    import imagery.presentation.levels : tryLevelsOwned, Levels;
    import std.math : abs;
    auto memory = cast(float*)malloc(2 * float.sizeof);
    assert(memory !is null);
    memory[0 .. 2] = 0.25f;
    OwnedByteResource backing;
    assert(tryAdoptMallocResource(memory, 2 * float.sizeof, backing));
    PlaneByteLayout[1] layout = [PlaneByteLayout(0, 2 * float.sizeof, float.sizeof)];
    RasterLease!float input;
    assert(tryImportOwnedRaster!float(backing, layout[], Region2D(0,0,2,1), input).ok);
    const roi = Region2D(0,0,2,1);
    bool[1] affected = [true];
    auto limits = ImageOperationLimits(1024, 4096);
    auto blurredResult = input.view().tryGaussianBlurOwned(roi, affected[], 0.5f,
        ImageSampleDomain.normalized, limits);
    assert(blurredResult.hasValue);
    auto blurred = blurredResult.value();
    auto toneResult = blurred.view().tryLevelsOwned(roi, affected[], Levels(0,1,2,0,1), 1024);
    assert(toneResult.hasValue);
    auto toned = toneResult.value();
    auto resizedResult = toned.view().tryResizeNearestOwned(roi, 4, 1, limits);
    assert(resizedResult.hasValue);
    auto resized = resizedResult.value();
    float value;
    assert(resized.view().trySample(0,3,0,value) && abs(value - 0.5f) < 1e-6f);
    const result = RasterView!float.init.tryGaussianBlurOwned(Region2D(0,0,1,1),
        affected[], 1, ImageSampleDomain.raw, ImageOperationLimits(64, 4096));
    assert(result.hasError && result.error() == RasterImageError.invalidSource);
}

private size_t nearest(size_t index, size_t target, size_t source) @safe pure nothrow @nogc
{
    // Exact floor((index + 1/2) * source / target), without floating rounding or
    // size_t product overflow. Shapes are limited to ptrdiff_t.max in preflight.
    Cent numeratorIndex, numeratorExtent, denominator, remainder;
    numeratorIndex.lo = 2 * cast(ulong)index + 1;
    numeratorExtent.lo = cast(ulong)source;
    denominator.lo = 2 * cast(ulong)target;
    const quotient = udivmod(mul(numeratorIndex, numeratorExtent), denominator, remainder);
    return cast(size_t)quotient.lo;
}

@safe pure nothrow @nogc unittest
{
    assert(nearest(0, 2, 3) == 0 && nearest(1, 2, 3) == 2);
    assert(nearest(0, 1, 2) == 1); // exact half-way tie selects the higher center
    static if (size_t.sizeof == 8)
    {
        enum n = cast(size_t)1 << 62;
        assert(nearest(n - 1, n, n) == n - 1);
        assert(nearest(n - 1, n, 1) == 0);
    }
}

/++
Resize a raster ROI by selecting the nearest pixel center, preserving every raw
sample and plane. The target covers the same pixel-cell extent as roi; source
index along an axis is floor((targetIndex+0.5)*sourceExtent/targetExtent), with
exact integer arithmetic and ties toward the higher source index. All numeric
values, including floating NaNs, signed zero, alpha and auxiliary samples, are
copied without conversion. Color transfer/association therefore stays unchanged.
This is the bounded nearest baseline, not the additional filters/thumbnails #239.

Params:
 T = ubyte, ushort, float or double; output uses the same sample type.
 source = Borrowed source with stable backing for this synchronous call.
 roi = Nonempty source-view-relative rectangle covering the target extent.
 width = Positive target width in pixels.
 height = Positive target height in pixels.
 limits = Pixel budget and optional per-row cancellation; algorithm scratch payload is zero.
 validity = Optional full-source byte mask. A selected zero sample rejects the result.

Returns: Independent owner with all planes and target-local origin (0,0), or a
RasterImageError. No partial owner is published on failure. Only sampled source
validity matters; no selection mask, antialiasing or missing-data interpolation
is applied. Source/destination cannot alias because storage is freshly allocated.
Throws: Metadata allocation and cancellation-query exceptions propagate.
+/
Result!(RasterLease!T, RasterImageError) tryResizeNearestOwned(T)(scope RasterView!T source,
    Region2D roi, size_t width, size_t height, scope ImageOperationLimits limits,
    scope RasterView!ubyte validity = RasterView!ubyte.init) @safe if (supported!T)
{
    alias R = Result!(RasterLease!T, RasterImageError);
    const checked = preflight(source, roi, validity);
    if (checked.hasError) return R.failure(checked.error());
    size_t bytes;
    if (!payload(width, height, source.planeCount, T.sizeof, bytes)) return R.failure(RasterImageError.invalidParameter);
    if (bytes > limits.maxResultBytes) return R.failure(RasterImageError.budgetExceeded);
    if (cancelled(limits)) return R.failure(RasterImageError.cancelled);
    RasterLease!T candidate;
    if (!allocateRaster(width, height, source.planeCount, bytes, candidate)) return R.failure(RasterImageError.allocationFailed);
    bool writable;
    scope auto output = candidate.tryWritableView(writable);
    if (!writable) return R.failure(RasterImageError.allocationFailed);
    foreach (y; 0 .. height)
    {
        if (cancelled(limits)) return R.failure(RasterImageError.cancelled);
        foreach (x; 0 .. width)
        {
            const sx = roi.x + nearest(x, width, roi.width), sy = roi.y + nearest(y, height, roi.height);
            if (!validAt(validity, sx, sy)) return R.failure(RasterImageError.invalidSample);
            foreach (c; 0 .. source.planeCount)
            {
                T value;
                if (!source.trySample(c, sx, sy, value) || !output.trySetSample(c, x, y, value))
                    return R.failure(RasterImageError.sampleFailure);
            }
        }
    }
    return rasterSuccess!RasterImageError(candidate);
}

/// Select raw samples with UFCS; a center tie selects the higher source index.
@system unittest
{
    import core.stdc.stdlib : malloc;
    auto memory = cast(ubyte*)malloc(2);
    assert(memory !is null);
    memory[0 .. 2] = [cast(ubyte)7, 9];
    OwnedByteResource backing;
    assert(tryAdoptMallocResource(memory, 2, backing));
    PlaneByteLayout[1] layout = [PlaneByteLayout(0,2,1)];
    RasterLease!ubyte input;
    assert(tryImportOwnedRaster!ubyte(backing,layout[],Region2D(0,0,2,1),input).ok);
    auto mapped = input.view().tryResizeNearestOwned(Region2D(0,0,2,1),3,1,ImageOperationLimits(3,0));
    assert(mapped.hasValue);
    auto owner = mapped.value();
    ubyte first, middle, last;
    assert(owner.view().trySample(0,0,0,first) && owner.view().trySample(0,1,0,middle) &&
        owner.view().trySample(0,2,0,last));
    assert(first == 7 && middle == 9 && last == 9);
    const result = RasterView!double.init.tryResizeNearestOwned(Region2D(0,0,1,1),
        2, 1, ImageOperationLimits(16, 0));
    assert(result.hasError && result.error() == RasterImageError.invalidSource);
}
