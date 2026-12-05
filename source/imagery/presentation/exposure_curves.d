/++
Adjust exposure or map samples through a piecewise-linear tone curve. Start
with `exposure` or `curves` for scalar values and the corresponding
owned-raster operations for image regions. Supply samples in the intended
numeric domain; no color transfer is inferred.
+/
module imagery.presentation.exposure_curves;

import imagery.result : Result, rasterSuccess;
import std.math : isFinite, pow;
import core.stdc.stdlib : malloc, free;
import raster : OwnedByteResource, PlaneByteLayout, RasterLease, RasterView,
    Region2D, tryAdoptMallocResource, tryImportOwnedRaster;

/++
 Scale normalized samples by 2 raised to stops, then clip to [0,1]. Exposure(0) is the identity scale; `.init` has NaN stops and is invalid.
+/
struct Exposure
{
    /++
     Finite exposure adjustment in stops, in [-32,32].
    +/
    double stops;
}

/// Apply one exposure stop, then a normalized piecewise-linear curve.
@safe unittest
{
    double value;
    assert(0.25.tryExposure(Exposure(1),value) && value==0.5);
    CurvePoint[2] identity=[CurvePoint(0,0),CurvePoint(1,1)];
    assert(value.tryCurve(identity[],value) && value==0.5);
    assert(!0.25.tryExposure(Exposure.init,value));
}


/++
 Specify one normalized control point for piecewise-linear mapping. `.init` has NaN coordinates and is invalid; a curve needs at least two strictly increasing x coordinates.
+/
struct CurvePoint
{
    /++
     Input coordinate in [0,1]; strictly increases across the curve.
    +/
    double x;
    /++
     Output coordinate in [0,1].
    +/
    double y;
}

/++
 Why an exposure or curve mapping failed.
+/
enum ExposureCurvesError : ubyte {
    /++ Parameters or materialization prerequisites are invalid. +/
    invalidParameters,
    /++ A numeric sample is nonfinite or outside the required domain. +/
    nonFiniteSample }

private bool exposureOwnedBytes(size_t bytes, ref OwnedByteResource owner)
@trusted nothrow @nogc
{
    auto p = malloc(bytes);
    if (p is null) return false;
    if (!tryAdoptMallocResource(p, bytes, owner)) { free(p); return false; }
    return true;
}

/++
 Brighten or darken an image the way a camera exposure setting does, and return the result as a new float raster.
 Each stop doubles the brightness (positive stops) or halves it (negative stops): every affected sample is multiplied by 2^stops and clipped to [0, 1]. Unsigned inputs are normalized by their type maximum. Float samples retain their numeric domain. Only affected planes are mapped; other planes retain normalized samples. No color transfer is inferred.

 Params:
  source = Borrowed raster, read only during the call.
  roi = Nonempty source-pixel rectangle fully inside src.
  affected = One flag per plane; false keeps that plane unchanged.
  settings = Exposure change in stops, finite and in [-32, 32]; each stop doubles the brightness.
  maxResultBytes = Limit for the new pixel data in bytes, not counting metadata.

 Returns:
 The independent float raster, or `ExposureCurvesError.invalidParameters` for an invalid request or a failed allocation, or `nonFiniteSample` for a nonfinite sample.

 Throws:
 Allocation exceptions from metadata arrays may propagate.
+/
Result!(RasterLease!float, ExposureCurvesError) tryExposureOwned(T)(scope RasterView!T source, Region2D roi,
    scope const(bool)[] affected, Exposure settings, size_t maxResultBytes)
@safe
if (is(T == ubyte) || is(T == ushort) || is(T == float))
{
    alias R = Result!(RasterLease!float, ExposureCurvesError);
    if (source.planeCount == 0 || source.width == 0 || source.height == 0)
        return R.failure(ExposureCurvesError.invalidParameters);
    if (roi.width == 0 || roi.height == 0 || roi.x > source.width || roi.y > source.height ||
        roi.width > source.width - roi.x || roi.height > source.height - roi.y ||
        affected.length != source.planeCount || !isFinite(settings.stops) || settings.stops < -32 || settings.stops > 32)
        return R.failure(ExposureCurvesError.invalidParameters);
    const bytes = roi.width * roi.height * source.planeCount * float.sizeof;
    if (bytes > maxResultBytes) return R.failure(ExposureCurvesError.invalidParameters);
    OwnedByteResource owner;
    if (!exposureOwnedBytes(bytes, owner)) return R.failure(ExposureCurvesError.invalidParameters);
    auto layouts = new PlaneByteLayout[](source.planeCount);
    foreach (c; 0 .. source.planeCount) layouts[c] = PlaneByteLayout(c * float.sizeof,
        cast(ptrdiff_t)(roi.width * source.planeCount * float.sizeof), cast(ptrdiff_t)(source.planeCount * float.sizeof));
    RasterLease!float result;
    if (!tryImportOwnedRaster!float(owner, layouts[], Region2D(0, 0, roi.width, roi.height), result).ok)
        return R.failure(ExposureCurvesError.invalidParameters);
    bool writable;
    scope auto output = result.tryWritableView(writable);
    if (!writable) return R.failure(ExposureCurvesError.invalidParameters);
    foreach (y; roi.y .. roi.y + roi.height)
    foreach (x; roi.x .. roi.x + roi.width)
    foreach (c; 0 .. source.planeCount)
    {
        T raw;
        if (!source.trySample(c, x, y, raw)) return R.failure(ExposureCurvesError.nonFiniteSample);
        double value;
        static if (is(T == ubyte)) value = cast(double)raw / 255.0;
        else static if (is(T == ushort)) value = cast(double)raw / 65535.0;
        else value = raw;
        if (affected[c] && !tryExposure(value, settings, value)) return R.failure(ExposureCurvesError.nonFiniteSample);
        if (!output.trySetSample(c, x - roi.x, y - roi.y, cast(float)value)) return R.failure(ExposureCurvesError.nonFiniteSample);
    }
    return rasterSuccess!ExposureCurvesError(result);
}

/++
 Change the exposure like the unmasked overload, but only as far as a byte mask allows.
 Where the mask is 255 the exposure change applies fully, where it is 0 the sample stays as it was, and values in between blend the two. Unsigned inputs are normalized by their type maximum. Float samples retain their numeric domain. Only affected planes are mapped; other planes retain normalized samples. No color transfer is inferred.

 Params:
  source = Borrowed raster, read only during the call.
  roi = Nonempty source-pixel rectangle fully inside src.
  affected = One flag per plane; false keeps that plane unchanged.
  settings = Exposure change in stops, finite and in [-32, 32]; each stop doubles the brightness.
  mask = Byte mask in the source grid: 0 keeps the original sample, 255 applies the change fully, values between blend.
  maxResultBytes = Limit for the new pixel data in bytes, not counting metadata.

 Returns:
 The independent float raster, or `ExposureCurvesError.invalidParameters` for an invalid request or a failed allocation, or `nonFiniteSample` for a nonfinite sample.

 Throws:
 Allocation exceptions from metadata arrays may propagate.
+/
Result!(RasterLease!float, ExposureCurvesError) tryExposureOwned(T)(scope RasterView!T source, Region2D roi,
    scope const(bool)[] affected, Exposure settings, scope RasterView!ubyte mask,
    size_t maxResultBytes)
@safe
if (is(T == ubyte) || is(T == ushort) || is(T == float))
{
    alias R = Result!(RasterLease!float, ExposureCurvesError);
    if (mask.planeCount != 1 || mask.width != source.width || mask.height != source.height)
        return R.failure(ExposureCurvesError.invalidParameters);
    auto status = tryExposureOwned!T(source, roi, affected, settings, maxResultBytes);
    if (status.hasError) return R.failure(status.error());
    RasterLease!float adjusted = status.value();
    bool writable;
    scope auto output = adjusted.tryWritableView(writable);
    if (!writable) return R.failure(ExposureCurvesError.invalidParameters);
    foreach (y; roi.y .. roi.y + roi.height)
    foreach (x; roi.x .. roi.x + roi.width)
    {
        ubyte weight;
        if (!mask.trySample(0, x, y, weight)) return R.failure(ExposureCurvesError.nonFiniteSample);
        const strength = cast(double)weight / 255.0;
        foreach (c; 0 .. source.planeCount)
        {
            T raw; float mapped;
            if (!source.trySample(c, x, y, raw) || !output.trySample(c, x - roi.x, y - roi.y, mapped))
                return R.failure(ExposureCurvesError.nonFiniteSample);
            double original;
            static if (is(T == ubyte)) original = cast(double)raw / 255.0;
            else static if (is(T == ushort)) original = cast(double)raw / 65535.0;
            else original = raw;
            if (affected[c]) mapped = cast(float)(original + strength * (mapped - original));
            if (!output.trySetSample(c, x - roi.x, y - roi.y, mapped)) return R.failure(ExposureCurvesError.nonFiniteSample);
        }
    }
    return rasterSuccess!ExposureCurvesError(adjusted);
}

/++
 Remap the brightness values of an image along a curve that you define with control points, and return the result as a new float raster.
 The curve is a polyline through the points; each point pairs an input value with the output value it should become, both in [0, 1]. Values between two points are interpolated on the straight line between them. Unsigned input is normalized by its type maximum. No color transfer or alpha handling is inferred. Output coordinates begin at (0,0).

 Params:
  source = Borrowed source raster.
  roi = Nonempty contained source-pixel rectangle.
  affected = One flag per plane; false keeps that plane unchanged.
  points = At least two control points, each pairing an input value (x) with an output value (y), with strictly increasing x. Borrowed during this call.
  maxResultBytes = Limit for the new pixel data in bytes, not counting metadata.

 Returns:
 The independent float raster, or an `ExposureCurvesError` that names the input or mapping failure.

 Throws:
 Allocation exceptions from metadata arrays may propagate.
+/
Result!(RasterLease!float, ExposureCurvesError) tryCurvesOwned(T)(scope RasterView!T source, Region2D roi,
    scope const(bool)[] affected, scope const(CurvePoint)[] points,
    size_t maxResultBytes)
@safe
if (is(T == ubyte) || is(T == ushort) || is(T == float))
{
    alias R = Result!(RasterLease!float, ExposureCurvesError);
    if (source.planeCount == 0 || source.width == 0 || source.height == 0 || points.length < 2)
        return R.failure(ExposureCurvesError.invalidParameters);
    if (roi.width == 0 || roi.height == 0 || roi.x > source.width || roi.y > source.height ||
        roi.width > source.width - roi.x || roi.height > source.height - roi.y || affected.length != source.planeCount)
        return R.failure(ExposureCurvesError.invalidParameters);
    const bytes = roi.width * roi.height * source.planeCount * float.sizeof;
    if (bytes > maxResultBytes) return R.failure(ExposureCurvesError.invalidParameters);
    OwnedByteResource owner;
    if (!exposureOwnedBytes(bytes, owner)) return R.failure(ExposureCurvesError.invalidParameters);
    auto layouts = new PlaneByteLayout[](source.planeCount);
    foreach (c; 0 .. source.planeCount) layouts[c] = PlaneByteLayout(c * float.sizeof,
        cast(ptrdiff_t)(roi.width * source.planeCount * float.sizeof), cast(ptrdiff_t)(source.planeCount * float.sizeof));
    RasterLease!float result;
    if (!tryImportOwnedRaster!float(owner, layouts[], Region2D(0, 0, roi.width, roi.height), result).ok)
        return R.failure(ExposureCurvesError.invalidParameters);
    bool writable;
    scope auto output = result.tryWritableView(writable);
    if (!writable) return R.failure(ExposureCurvesError.invalidParameters);
    foreach (y; roi.y .. roi.y + roi.height)
    foreach (x; roi.x .. roi.x + roi.width)
    foreach (c; 0 .. source.planeCount)
    {
        T raw;
        if (!source.trySample(c, x, y, raw)) return R.failure(ExposureCurvesError.nonFiniteSample);
        double value;
        static if (is(T == ubyte)) value = cast(double)raw / 255.0;
        else static if (is(T == ushort)) value = cast(double)raw / 65535.0;
        else value = raw;
        if (affected[c] && !tryCurve(value, points, value))
            return R.failure(ExposureCurvesError.invalidParameters);
        if (!output.trySetSample(c, x - roi.x, y - roi.y, cast(float)value)) return R.failure(ExposureCurvesError.nonFiniteSample);
    }
    return rasterSuccess!ExposureCurvesError(result);
}

/++
 Remap brightness along a curve like the unmasked overload, but only as far as a byte mask allows.
 Where the mask is 255 the curve applies fully, where it is 0 the sample stays as it was, and values in between blend the two. Unsigned input is normalized by its type maximum. No color transfer or alpha handling is inferred. Output coordinates begin at (0,0).

 Params:
  source = Borrowed source raster.
  roi = Nonempty contained source-pixel rectangle.
  affected = One flag per plane; false keeps that plane unchanged.
  points = At least two control points, each pairing an input value (x) with an output value (y), with strictly increasing x. Borrowed during this call.
  mask = Byte mask in the source grid: 0 keeps the original sample, 255 applies the change fully, values between blend.
  maxResultBytes = Limit for the new pixel data in bytes, not counting metadata.

 Returns:
 The independent float raster, or an `ExposureCurvesError` that names the input or mapping failure.

 Throws:
 Allocation exceptions from metadata arrays may propagate.
+/
Result!(RasterLease!float, ExposureCurvesError) tryCurvesOwned(T)(scope RasterView!T source, Region2D roi,
    scope const(bool)[] affected, scope const(CurvePoint)[] points,
    scope RasterView!ubyte mask, size_t maxResultBytes)
@safe
if (is(T == ubyte) || is(T == ushort) || is(T == float))
{
    alias R = Result!(RasterLease!float, ExposureCurvesError);
    if (mask.planeCount != 1 || mask.width != source.width || mask.height != source.height)
        return R.failure(ExposureCurvesError.invalidParameters);
    auto status = tryCurvesOwned!T(source, roi, affected, points, maxResultBytes);
    if (status.hasError) return R.failure(status.error());
    RasterLease!float adjusted = status.value();
    bool writable;
    scope auto output = adjusted.tryWritableView(writable);
    if (!writable) return R.failure(ExposureCurvesError.invalidParameters);
    foreach (y; roi.y .. roi.y + roi.height)
    foreach (x; roi.x .. roi.x + roi.width)
    {
        ubyte weight;
        if (!mask.trySample(0, x, y, weight)) return R.failure(ExposureCurvesError.nonFiniteSample);
        const strength = cast(double)weight / 255.0;
        foreach (c; 0 .. source.planeCount)
        {
            T raw; float mapped;
            if (!source.trySample(c, x, y, raw) || !output.trySample(c, x - roi.x, y - roi.y, mapped))
                return R.failure(ExposureCurvesError.nonFiniteSample);
            double original;
            static if (is(T == ubyte)) original = cast(double)raw / 255.0;
            else static if (is(T == ushort)) original = cast(double)raw / 65535.0;
            else original = raw;
            if (affected[c]) mapped = cast(float)(original + strength * (mapped - original));
            if (!output.trySetSample(c, x - roi.x, y - roi.y, mapped)) return R.failure(ExposureCurvesError.nonFiniteSample);
        }
    }
    return rasterSuccess!ExposureCurvesError(adjusted);
}

/++
 Make one value brighter or darker by a number of stops: multiply it by 2^stops and clip the result to [0, 1].

 Params:
  input = Finite scalar input.
  settings = Finite stop adjustment in [-32,32].
  output = Receives the clipped sample; reset to NaN on entry and on early failure.

 The exposure functions call this once per sample, so it reports failure as a plain `bool`, without a reason, instead of a `Result`.

 Returns:
 `true` on success; `false` for invalid stops or a nonfinite input.
+/
bool tryExposure(double input, Exposure settings, out double output)
@safe pure nothrow @nogc
{
    if (!isFinite(settings.stops) || settings.stops < -32.0 || settings.stops > 32.0)
        return false;
    if (!isFinite(input)) return false;
    output = input * pow(2.0, settings.stops);
    if (output < 0.0) output = 0.0;
    if (output > 1.0) output = 1.0;
    return true;
}

/// Use a scalar as the UFCS receiver; the bool reports success and output holds the sample.
@safe pure nothrow @nogc unittest
{
    double output;
    const ok = 0.25.tryExposure(Exposure(1), output);
    assert(ok && output == 0.5);
}

/++
 Map one value through a curve that is defined by control points joined by straight lines.
 Inputs before the first point or after the last point take the output value of that end point.

 Params:
  input = Finite scalar to map.
  points = At least two finite control points in [0, 1] squared, with strictly increasing x. Borrowed only during the call.
  output = Receives the mapped sample; reset to NaN on entry and on early failure.

 The exposure functions call this once per sample, so it reports failure as a plain `bool` instead of a `Result`.

 Returns:
 `true` on success; `false` for an invalid input or invalid control points.
+/
bool tryCurve(double input, scope const(CurvePoint)[] points,
    out double output)
@safe pure nothrow @nogc
{
    if (!isFinite(input) || points.length < 2) return false;
    foreach (i, point; points)
    {
        if (!isFinite(point.x) || !isFinite(point.y) || point.x < 0 || point.x > 1 || point.y < 0 || point.y > 1 ||
            (i != 0 && point.x <= points[i - 1].x)) return false;
    }
    if (input <= points[0].x) { output = points[0].y; return true; }
    foreach (i; 1 .. points.length)
        if (input <= points[i].x)
        {
            const span = points[i].x - points[i - 1].x;
            const t = (input - points[i - 1].x) / span;
            output = points[i - 1].y + t * (points[i].y - points[i - 1].y);
            return true;
        }
    output = points[$ - 1].y;
    return true;
}

/// Map a scalar through explicit control points using UFCS.
@safe pure nothrow @nogc unittest
{
    CurvePoint[3] points = [CurvePoint(0, 0), CurvePoint(0.5, 0.75), CurvePoint(1, 1)];
    double output;
    const ok = 0.25.tryCurve(points[], output);
    assert(ok && output == 0.375);
}

unittest
{
    double value;
    assert(tryExposure(0.25, Exposure(1), value) && value == 0.5);
    auto identity = [CurvePoint(0, 0), CurvePoint(1, 1)];
    assert(tryCurve(0.25, identity, value) && value == 0.25);
    auto lift = [CurvePoint(0, 0.1), CurvePoint(1, 1)];
    assert(tryCurve(0, lift, value) && value == 0.1);
}

/++
 Preferred spelling of tryExposure; maps one scalar with the same out-parameter and boolean status contract.
+/
alias exposure = tryExposure;
/++
 Preferred spelling of tryCurve; maps one scalar with the same control-point and output contract.
+/
alias curves = tryCurve;
