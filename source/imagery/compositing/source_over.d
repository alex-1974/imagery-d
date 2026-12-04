/++
Place one normalized RGBA image or pixel over another using explicit alpha.
Use `sourceOver` for scalar RGBA values and `tryRgbaSourceOverOwned` for an
owned raster result. Declare whether RGB is straight or premultiplied and
choose a blend mode when needed.
+/
module imagery.compositing.source_over;

import imagery.result : Result, rasterSuccess;
import core.stdc.stdlib : malloc, free;
import raster : OwnedByteResource, PlaneByteLayout, RasterLease, RasterView,
    Region2D, tryAdoptMallocResource, tryImportOwnedRaster;
import std.math : isFinite;

/++
 Declare straight versus premultiplied RGB. `.init` selects straight; the operation does not infer association from sample values.
+/
enum AlphaAssociation : ubyte {
    /++ Unassociated RGB with independent alpha. +/
    straight,
    /++ RGB components already multiplied by alpha. +/
    premultiplied }
/++
 Choose the color blend applied before source-over. `.init` is normal.
+/
enum BlendMode : ubyte {
    /++ Use the source channel unchanged before compositing. +/
    normal,
    /++ Multiply source and destination channels. +/
    multiply,
    /++ One minus the product of inverse channels. +/
    screen,
    /++ Use the smaller channel. +/
    darken,
    /++ Use the larger channel. +/
    lighten }
/++
 Why a raster compositing call failed. The per-pixel functions report failure as a plain `bool`; only the raster functions return this value.
+/
enum SourceOverError : ubyte {
    /++ Invalid alpha or raster request/materialization parameters. +/
    invalidParameters,
    /++ A color component is nonfinite or outside [0,1]. +/
    nonFiniteSample }

/++
 Supply normalized red, green, blue and alpha. `.init` contains NaN fields and is not a valid pixel. Association is supplied separately.
+/
struct RgbaNormalized
{
    /// Finite normalized red component in [0,1].
    double r;
    /// Finite normalized green component in [0,1].
    double g;
    /// Finite normalized blue component in [0,1].
    double b;
    /// Finite alpha coverage in [0,1]; association is declared separately.
    double a;
}

/// Composite straight alpha and check the result before reading the output.
@safe unittest
{
    RgbaNormalized result;
    assert(sourceOver(RgbaNormalized(1,0,0,0.5),
        RgbaNormalized(0,0,1,1),AlphaAssociation.straight,result));
    assert(result.r==0.5 && result.b==0.5 && result.a==1);
    assert(!sourceOver(RgbaNormalized(1,0,0,2),
        RgbaNormalized(0,0,1,1),AlphaAssociation.straight,result));
}


/++
 Combine one color channel of the top pixel with the same channel of the pixel underneath, using a blend mode such as multiply or screen.
 This applies the blend formula only; it does not composite by alpha and does not validate its inputs.

 Params:
  source = Channel value of the top pixel, in the caller-selected color domain.
  destination = Channel value of the pixel underneath, in the same domain.
  mode = Normal, multiply, screen, darken or lighten.

 Returns:
 The chosen blend formula; normal and unknown modes return source.
+/
double blendChannel(double source, double destination, BlendMode mode)
@safe pure nothrow @nogc
{
    final switch (mode)
    {
        case BlendMode.normal: return source;
        case BlendMode.multiply: return source * destination;
        case BlendMode.screen: return 1.0 - (1.0 - source) * (1.0 - destination);
        case BlendMode.darken: return source < destination ? source : destination;
        case BlendMode.lighten: return source > destination ? source : destination;
    }
}

private bool inUnit(double value) @safe pure nothrow @nogc
{
    return isFinite(value) && value >= 0.0 && value <= 1.0;
}

/++
 Put one pixel on top of another, taking the top pixel's transparency (alpha) into account, and return the combined pixel ("source-over" compositing).
 Colors are either straight (stored separately from alpha) or premultiplied (already multiplied by alpha); `association` says which. No transfer-function conversion occurs. For straight samples, RGB is divided by output alpha; zero output alpha yields transparent black. Premultiplied samples use source RGB plus destination RGB scaled by one minus source alpha. The operation validates component ranges but does not enforce RGB<=alpha for premultiplied samples. Only declared enum values are supported; unknown association values currently follow the straight branch.

 Params:
  source = Pixel placed on top; alpha and color components lie in [0, 1].
  destination = Pixel underneath; alpha and color components lie in [0, 1].
  association = Explicit straight or premultiplied alpha association; no automatic conversion.
  result = Output: the combined pixel; reset to `RgbaNormalized.init` on entry.

 This runs once per pixel, so it reports failure as a plain `bool`, without a reason, instead of a `Result` (see ADR 0028, hot paths).

 Returns:
 `true` on success. `false` when an alpha or a color component is nonfinite or outside [0,1]; the out result is then `RgbaNormalized.init`.
+/
bool trySourceOver(
    RgbaNormalized source,
    RgbaNormalized destination,
    AlphaAssociation association,
    out RgbaNormalized result)
@safe pure nothrow @nogc
{
    if (!inUnit(source.a) || !inUnit(destination.a) ||
        !inUnit(source.r) || !inUnit(source.g) || !inUnit(source.b) ||
        !inUnit(destination.r) || !inUnit(destination.g) || !inUnit(destination.b))
        return false;
    const inverse = 1.0 - source.a;
    const outA = source.a + destination.a * inverse;
    if (association == AlphaAssociation.premultiplied)
    {
        result = RgbaNormalized(
            source.r + destination.r * inverse,
            source.g + destination.g * inverse,
            source.b + destination.b * inverse, outA);
    }
    else
    {
        if (outA == 0.0) { result = RgbaNormalized(0, 0, 0, 0); return true; }
        result = RgbaNormalized(
            (source.r * source.a + destination.r * destination.a * inverse) / outA,
            (source.g * source.a + destination.g * destination.a * inverse) / outA,
            (source.b * source.a + destination.b * destination.a * inverse) / outA, outA);
    }
    return true;
}

/++
 Blend the color of the top pixel with the pixel underneath using a blend mode (for example multiply), then put it on top as `trySourceOver` does.
 Use `normal` for ordinary source-over. Association is explicit and is not changed automatically. The formulas operate in the supplied numeric space.

 Params:
  source = Normalized RGBA pixel placed on top.
  destination = Normalized RGBA pixel underneath.
  association = Straight or premultiplied representation.
  mode = How the colors are combined: normal, multiply, screen, darken or lighten.
  result = Output: the combined pixel; reset to `RgbaNormalized.init` on entry.

 Like `trySourceOver`, this runs once per pixel and reports failure as a plain `bool`.

 Returns:
 `true` on success; `false` for an invalid alpha or color component.
+/
bool tryBlendSourceOver(
    RgbaNormalized source, RgbaNormalized destination,
    AlphaAssociation association, BlendMode mode,
    out RgbaNormalized result)
@safe pure nothrow @nogc
{
    if (mode == BlendMode.normal)
        return trySourceOver(source, destination, association, result);
    RgbaNormalized blended = source;
    blended.r = blendChannel(source.r, destination.r, mode);
    blended.g = blendChannel(source.g, destination.g, mode);
    blended.b = blendChannel(source.b, destination.b, mode);
    return trySourceOver(blended, destination, association, result);
}

/++
 Put one pixel on top of another like `trySourceOver`, but leave out a pixel that is marked as missing.
 Validity is not alpha and is never inferred from the pixel values. An invalid source contributes nothing; when only one contributor is valid, that contributor is returned unchanged.

 Params:
  source = Pixel placed on top; alpha and color components lie in [0, 1].
  sourceValid = Whether the source sample is present, independently of alpha.
  destination = Pixel underneath; alpha and color components lie in [0, 1].
  destinationValid = Whether the destination sample is present, independently of alpha.
  association = Explicit straight or premultiplied alpha association; no automatic conversion.
  result = Output: the combined pixel.
  resultValid = Output: whether the result contains a valid contributor; reset to false on entry and may change before a later reported error.

 Like `trySourceOver`, this runs once per pixel and reports failure as a plain `bool`.

 Returns:
 `true` on success; `false` for an invalid alpha or color component of a valid contributor.
+/
bool tryValidityAwareSourceOver(
    RgbaNormalized source, bool sourceValid,
    RgbaNormalized destination, bool destinationValid,
    AlphaAssociation association,
    out RgbaNormalized result, out bool resultValid)
@safe pure nothrow @nogc
{
    if (!sourceValid && !destinationValid)
    {
        result = RgbaNormalized(0, 0, 0, 0);
        resultValid = false;
        return true;
    }
    if (!sourceValid) { result = destination; resultValid = true; return true; }
    if (!destinationValid) { result = source; resultValid = true; return true; }
    resultValid = true;
    return trySourceOver(source, destination, association, result);
}

private bool ownedBytes(size_t bytes, ref OwnedByteResource owner)
@trusted nothrow @nogc
{
    auto p = malloc(bytes);
    if (p is null) return false;
    if (!tryAdoptMallocResource(p, bytes, owner)) { free(p); return false; }
    return true;
}

/++
 Put a region of one RGBA8 image on top of another and return the combined region as a new raster that owns its pixels.
 Inputs are borrowed for this call. Association is explicit; the operation normalizes byte samples and does not perform a color transfer conversion. The result is replaced only after all requested pixels have been produced; a reported failure leaves the previous result unchanged. See `trySourceOver` for the scalar math and `tryValidityAwareSourceOver` for contributor selection.

 Params:
  source = Borrowed RGBA8 raster view with the pixels placed on top.
  destination = Borrowed RGBA8 raster view with the pixels underneath, of the same grid as `source`.
  roi = Nonempty half-open source-pixel rectangle, fully contained in the input.
  association = Explicit straight or premultiplied alpha association; no automatic conversion.
  maxResultBytes = Maximum size of the new pixel data in bytes, not counting allocator overhead.

 Returns:
 The new RGBA8 raster, or `SourceOverError.invalidParameters` for an invalid request or a failed allocation, or `nonFiniteSample` when a sample cannot be read or written.

 Throws:
 Metadata allocation exceptions may propagate.
+/
Result!(RasterLease!ubyte, SourceOverError) tryRgbaSourceOverOwned(
    scope RasterView!ubyte source,
    scope RasterView!ubyte destination,
    Region2D roi,
    AlphaAssociation association,
    size_t maxResultBytes)
@safe
{
    alias R = Result!(RasterLease!ubyte, SourceOverError);
    return tryRgbaSourceOverOwnedMode(source, destination, roi,
        association, BlendMode.normal, maxResultBytes);
}

/++
 Put a region of one RGBA8 image on top of another like `tryRgbaSourceOverOwned`, after combining the colors with a blend mode such as multiply.
 Inputs are borrowed for this call. Association is explicit; the operation normalizes byte samples and does not perform a color transfer conversion. The result is replaced only after all requested pixels have been produced; a reported failure leaves the previous result unchanged. See `trySourceOver` for the scalar math and `tryValidityAwareSourceOver` for contributor selection.

 Params:
  source = Borrowed RGBA8 raster view with the pixels placed on top.
  destination = Borrowed RGBA8 raster view with the pixels underneath, of the same grid as `source`.
  roi = Nonempty half-open source-pixel rectangle, fully contained in the input.
  association = Explicit straight or premultiplied alpha association; no automatic conversion.
  mode = How the colors are combined: normal, multiply, screen, darken or lighten.
  maxResultBytes = Maximum size of the new pixel data in bytes, not counting allocator overhead.

 Returns:
 The new RGBA8 raster, or `SourceOverError.invalidParameters` for an invalid request or a failed allocation, or `nonFiniteSample` when a sample cannot be read or written.

 Throws:
 Metadata allocation exceptions may propagate.
+/
Result!(RasterLease!ubyte, SourceOverError) tryRgbaSourceOverOwnedMode(
    scope RasterView!ubyte source,
    scope RasterView!ubyte destination,
    Region2D roi,
    AlphaAssociation association,
    BlendMode mode,
    size_t maxResultBytes)
@safe
{
    alias R = Result!(RasterLease!ubyte, SourceOverError);
    if (source.planeCount != 4 || destination.planeCount != 4 ||
        source.width == 0 || source.height == 0 ||
        destination.width != source.width || destination.height != source.height)
        return R.failure(SourceOverError.invalidParameters);
    if (roi.width == 0 || roi.height == 0 || roi.x > source.width ||
        roi.y > source.height || roi.width > source.width - roi.x ||
        roi.height > source.height - roi.y)
        return R.failure(SourceOverError.invalidParameters);
    if (roi.width > size_t.max / roi.height ||
        roi.width * roi.height > size_t.max / 4)
        return R.failure(SourceOverError.invalidParameters);
    const bytes = roi.width * roi.height * 4;
    if (bytes > maxResultBytes) return R.failure(SourceOverError.invalidParameters);
    OwnedByteResource owner;
    if (!ownedBytes(bytes, owner)) return R.failure(SourceOverError.invalidParameters);
    PlaneByteLayout[4] layouts;
    foreach (c; 0 .. 4) layouts[c] = PlaneByteLayout(c,
        cast(ptrdiff_t)(roi.width * 4), 4);
    RasterLease!ubyte temporary;
    if (!tryImportOwnedRaster!ubyte(owner, layouts[],
        Region2D(0, 0, roi.width, roi.height), temporary).ok)
        return R.failure(SourceOverError.invalidParameters);
    bool writable;
    scope auto output = temporary.tryWritableView(writable);
    if (!writable) return R.failure(SourceOverError.invalidParameters);
    foreach (y; roi.y .. roi.y + roi.height)
    foreach (x; roi.x .. roi.x + roi.width)
    {
        RgbaNormalized s, d, composited;
        ubyte sr, sg, sb, sa, dr, dg, db, da;
        if (!source.trySample(0, x, y, sr) || !source.trySample(1, x, y, sg) ||
            !source.trySample(2, x, y, sb) || !source.trySample(3, x, y, sa) ||
            !destination.trySample(0, x, y, dr) || !destination.trySample(1, x, y, dg) ||
            !destination.trySample(2, x, y, db) || !destination.trySample(3, x, y, da))
            return R.failure(SourceOverError.nonFiniteSample);
        s = RgbaNormalized(sr / 255.0, sg / 255.0, sb / 255.0, sa / 255.0);
        d = RgbaNormalized(dr / 255.0, dg / 255.0, db / 255.0, da / 255.0);
        if (!tryBlendSourceOver(s, d, association, mode, composited))
            return R.failure(SourceOverError.nonFiniteSample);
        if (!output.trySetSample(0, x - roi.x, y - roi.y, cast(ubyte)(composited.r * 255.0 + 0.5)) ||
            !output.trySetSample(1, x - roi.x, y - roi.y, cast(ubyte)(composited.g * 255.0 + 0.5)) ||
            !output.trySetSample(2, x - roi.x, y - roi.y, cast(ubyte)(composited.b * 255.0 + 0.5)) ||
            !output.trySetSample(3, x - roi.x, y - roi.y, cast(ubyte)(composited.a * 255.0 + 0.5)))
            return R.failure(SourceOverError.nonFiniteSample);
    }
    return rasterSuccess!SourceOverError(temporary);
}

/++
 Put a region of one RGBA8 image on top of another like `tryRgbaSourceOverOwnedMode`, leaving out pixels that two validity rasters mark as missing.
 Inputs are borrowed for this call. Association is explicit; the operation normalizes byte samples and does not perform a color transfer conversion. The result is replaced only after all requested pixels have been produced; a reported failure leaves the previous result unchanged. See `trySourceOver` for the scalar math and `tryValidityAwareSourceOver` for contributor selection.

 Params:
  source = Borrowed RGBA8 raster view with the pixels placed on top.
  destination = Borrowed RGBA8 raster view with the pixels underneath, of the same grid as `source`.
  sourceValidity = Single-plane byte validity raster matching the source grid; nonzero is valid.
  destinationValidity = Single-plane byte validity raster matching the destination grid; nonzero is valid.
  roi = Nonempty half-open source-pixel rectangle, fully contained in the input.
  association = Explicit straight or premultiplied alpha association; no automatic conversion.
  mode = How the colors are combined: normal, multiply, screen, darken or lighten.
  maxResultBytes = Maximum size of the new pixel data in bytes, not counting allocator overhead.

 Returns:
 The new RGBA8 raster, or `SourceOverError.invalidParameters` for an invalid request or a failed allocation, or `nonFiniteSample` when a sample cannot be read or written.

 Throws:
 Metadata allocation exceptions may propagate.
+/
Result!(RasterLease!ubyte, SourceOverError) tryRgbaSourceOverOwnedValidity(
    scope RasterView!ubyte source, scope RasterView!ubyte destination,
    scope RasterView!ubyte sourceValidity, scope RasterView!ubyte destinationValidity,
    Region2D roi, AlphaAssociation association, BlendMode mode,
    size_t maxResultBytes)
@safe
{
    alias R = Result!(RasterLease!ubyte, SourceOverError);
    if (sourceValidity.planeCount != 1 || destinationValidity.planeCount != 1 ||
        sourceValidity.width != source.width || sourceValidity.height != source.height ||
        destinationValidity.width != source.width || destinationValidity.height != source.height)
        return R.failure(SourceOverError.invalidParameters);
    auto status = tryRgbaSourceOverOwnedMode(source, destination, roi, association, mode, maxResultBytes);
    if (status.hasError) return R.failure(status.error());
    RasterLease!ubyte result = status.value();
    bool writable;
    scope auto output = result.tryWritableView(writable);
    if (!writable) return R.failure(SourceOverError.invalidParameters);
    foreach (y; roi.y .. roi.y + roi.height)
    foreach (x; roi.x .. roi.x + roi.width)
    {
        ubyte sv, dv;
        if (!sourceValidity.trySample(0, x, y, sv) || !destinationValidity.trySample(0, x, y, dv))
            return R.failure(SourceOverError.nonFiniteSample);
        if (sv != 0 && dv != 0) continue;
        if (sv == 0 && dv == 0)
        {
            foreach (c; 0 .. 4) if (!output.trySetSample(c, x - roi.x, y - roi.y, 0)) return R.failure(SourceOverError.nonFiniteSample);
            continue;
        }
        auto validView = sv != 0 ? source : destination;
        foreach (c; 0 .. 4)
        {
            ubyte value;
            if (!validView.trySample(c, x, y, value) || !output.trySetSample(c, x - roi.x, y - roi.y, value))
                return R.failure(SourceOverError.nonFiniteSample);
        }
    }
    return rasterSuccess!SourceOverError(result);
}

unittest
{
    RgbaNormalized result;
    assert(trySourceOver(RgbaNormalized(1, 0, 0, 1),
        RgbaNormalized(0, 0, 1, 1), AlphaAssociation.straight, result));
    assert(result.r == 1 && result.b == 0 && result.a == 1);
    assert(trySourceOver(RgbaNormalized(1, 1, 1, 0),
        RgbaNormalized(0.2, 0.3, 0.4, 0), AlphaAssociation.straight, result));
    assert(result.a == 0);
    assert(blendChannel(0.25, 0.5, BlendMode.multiply) == 0.125);
    assert(blendChannel(0.25, 0.5, BlendMode.screen) == 0.625);
    assert(blendChannel(0.25, 0.5, BlendMode.darken) == 0.25);
    assert(blendChannel(0.25, 0.5, BlendMode.lighten) == 0.5);
    bool resultValid;
    assert(tryValidityAwareSourceOver(RgbaNormalized(1, 0, 0, 1), false,
        RgbaNormalized(0.2, 0.3, 0.4, 1), true, AlphaAssociation.straight,
        result, resultValid) && resultValid && result.r == 0.2);
    assert(tryValidityAwareSourceOver(RgbaNormalized.init, false,
        RgbaNormalized.init, false, AlphaAssociation.straight,
        result, resultValid) && !resultValid);
}

/++
 Preferred spelling of trySourceOver; shares its association and out-parameter contract.
+/
alias sourceOver = trySourceOver;
/++
 Preferred spelling of tryBlendSourceOver; shares its blend and error contract.
+/
alias blendSourceOver = tryBlendSourceOver;
/++
 Preferred spelling of tryValidityAwareSourceOver; validity is independent of alpha.
+/
alias validityAwareSourceOver = tryValidityAwareSourceOver;
