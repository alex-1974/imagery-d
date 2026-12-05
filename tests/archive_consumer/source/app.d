// This module is built in a DIFFERENT DUB project from a git-archive
// image-only source package. No module path references the source checkout.
module app;

import imagery.raster_ops;
import core.stdc.stdlib : malloc;
import std.math : sqrt;
import std.stdio : writeln;
import imagery : Result, Levels, LevelsError, tryLevelsOwned,
    RgbHistogram256, RgbHistogramError, tryRgbHistogram256,
    tryRgbCumulativeCounts, tryRgbPercentile, tryRgbPercentileStretchLut,
    tryRgbEqualizationLut, LuminanceStretchError,
    tryRgbLuminanceStretchOwned;
import raster : OwnedByteResource, PlaneByteLayout, RasterLease,
    RasterView, Region2D, tryAdoptMallocResource, tryImportOwnedRaster;
import imagery.ranges;
import std.algorithm : fold;

private void verify(bool ok, string message)
{
    if (!ok)
        throw new Exception("external archived consumer: " ~ message);
}

// We deliberately create image input using the separately installed
// raster-d API; no imagery-owned image buffer is manufactured.
private RasterLease!ubyte makeInput()
{
    enum length = 6;
    auto memory = cast(ubyte*) malloc(length);
    verify(memory !is null, "malloc RGB");
    OwnedByteResource owned;
    verify(tryAdoptMallocResource(memory, length, owned), "adopt RGB");
    const PlaneByteLayout[3] planes = [
        PlaneByteLayout(0, 6, 3),
        PlaneByteLayout(1, 6, 3),
        PlaneByteLayout(2, 6, 3)
    ];
    RasterLease!ubyte result;
    verify(tryImportOwnedRaster!ubyte(owned, planes[],
        Region2D(0, 0, 2, 1), result).ok, "import RGB");
    bool writable;
    {
        scope auto view = result.tryWritableView(writable);
        verify(writable, "writable image");
        verify(view.trySetSample(0, 0, 0, 0), "red0");
        verify(view.trySetSample(1, 0, 0, 64), "green0");
        verify(view.trySetSample(2, 0, 0, 255), "blue0");
        verify(view.trySetSample(0, 1, 0, 128), "red1");
        verify(view.trySetSample(1, 1, 0, 192), "green1");
        verify(view.trySetSample(2, 1, 0, 17), "blue1");
    }
    return result;
}

private RasterLease!ubyte makeMask()
{
    auto memory = cast(ubyte*)malloc(2);
    verify(memory !is null, "malloc mask");
    OwnedByteResource owned;
    verify(tryAdoptMallocResource(memory, 2, owned), "adopt mask");
    const PlaneByteLayout[1] planes = [PlaneByteLayout(0, 2, 1)];
    RasterLease!ubyte result;
    verify(tryImportOwnedRaster!ubyte(owned, planes[],
        Region2D(0, 0, 2, 1), result).ok, "import mask");
    bool writable;
    {
        scope auto view = result.tryWritableView(writable);
        verify(writable && view.trySetSample(0, 0, 0, 255) &&
            view.trySetSample(0, 1, 0, 0),
            "set mask full / zero");
    }
    return result;
}

// Compile the actual advertised API under @safe and DIP1000, using only
// the archived DUB dependency and separately installed raster-d package.
@safe private Result!(RasterLease!float, LevelsError) apply(
    scope RasterView!ubyte image, scope RasterView!ubyte mask,
    size_t budget)
{
    bool[3] chosen = [true, true, false];
    return tryLevelsOwned!ubyte(image, Region2D(0, 0, 2, 1),
        chosen[], Levels(0, 1, 2, 0, 1), mask, budget);
}

@safe private Result!(RasterLease!float, LevelsError) applyWithoutMask(
    scope RasterView!ubyte image, size_t budget)
{
    bool[3] chosen = [true, true, false];
    return tryLevelsOwned!ubyte(image, Region2D(0, 0, 2, 1),
        chosen[], Levels(0, 1, 2, 0, 1), budget);
}

@safe private Result!(RasterLease!float, LuminanceStretchError)
applyLuminance(scope RasterView!ubyte image, size_t budget)
{
    return tryRgbLuminanceStretchOwned!true(image,
        Region2D(0, 0, 2, 1), 0, 100, budget);
}

private bool close(float observed, float expected)
{
    auto difference = observed - expected;
    return difference >= -0.000004f && difference <= 0.000004f;
}

void main()
{
    static assert(Result!(RasterLease!float, LevelsError).init.isEmpty);
    auto input = makeInput();
    auto selection = makeMask();
    const histogramStatus = tryRgbHistogram256(input.view(), Region2D(0, 0, 2, 1));
    verify(histogramStatus.hasValue, "archived RGB histogram");
    const RgbHistogram256 histogram = histogramStatus.value();
    verify(histogram.includedPixels == 2 && histogram.excludedPixels == 0 &&
        histogram.bins[0][0] == 1 && histogram.bins[0][128] == 1 &&
        histogram.bins[1][64] == 1 && histogram.bins[1][192] == 1 &&
        histogram.bins[2][255] == 1 && histogram.bins[2][17] == 1 &&
        histogram.mean == [64.0, 128.0, 136.0],
        "archived independent RGB bins and means");
    const cumulativeResult = tryRgbCumulativeCounts(histogram);
    const percentileResult = tryRgbPercentile(histogram, 50);
    verify(cumulativeResult.hasValue &&
        cumulativeResult.value()[0][127] == 1 &&
        cumulativeResult.value()[0][255] == 2 &&
        percentileResult.hasValue &&
        percentileResult.value() == [0, 64, 17],
        "archived RGB cumulative and percentile API");
    const stretch = tryRgbPercentileStretchLut(histogram, 0, 100);
    verify(stretch.hasValue, "archived RGB percentile stretch LUT built");
    ubyte[256][3] lut = stretch.value();
    verify(lut[0][0] == 0 && lut[0][128] == 255 &&
        lut[1][64] == 0 && lut[1][192] == 255 &&
        lut[2][17] == 0 && lut[2][255] == 255,
        "archived RGB percentile stretch LUT");
    const equalized = tryRgbEqualizationLut(histogram);
    verify(equalized.hasValue, "archived RGB equalization LUT built");
    lut = equalized.value();
    verify(lut[0][0] == 0 && lut[0][127] == 0 && lut[0][128] == 255 &&
        lut[1][64] == 0 && lut[1][192] == 255 &&
        lut[2][17] == 0 && lut[2][255] == 255,
        "archived RGB equalization LUT");
    const selectedStatus = tryRgbHistogram256(input.view(), Region2D(0, 0, 2, 1),
        selection.view());
    verify(selectedStatus.hasValue, "archived selection histogram call");
    const RgbHistogram256 selected = selectedStatus.value();
    verify(selected.includedPixels == 1 && selected.excludedPixels == 1 &&
        selected.mean == [0.0, 64.0, 255.0],
        "archived binary selection histogram");
    enum size_t exact = 2 * 1 * 3 * float.sizeof;
    auto firstCall = apply(input.view(), selection.view(), exact);
    verify(firstCall.hasValue, "external full-budget masked call");
    RasterLease!float output = firstCall.value();
    {
        scope auto view = output.view();
        verify(view.width == 2 && view.height == 1 &&
            view.planeCount == 3, "ROI-sized RGB float owner");
        float red, green, blue, secondRed, secondBlue;
        verify(view.trySample(0, 0, 0, red) &&
            view.trySample(1, 0, 0, green) &&
            view.trySample(2, 0, 0, blue) &&
            view.trySample(0, 1, 0, secondRed) &&
            view.trySample(2, 1, 0, secondBlue), "sample output");
        verify(close(red, 0.0f) &&
            close(green, cast(float)sqrt(64.0 / 255.0)) &&
            close(blue, 1.0f), "unmasked RGB gamma + channel passthrough");
        verify(close(secondRed, cast(float)(128.0 / 255.0)) &&
            close(secondBlue, cast(float)(17.0 / 255.0)),
            "zero-weight second pixel passthrough");
    }
    // A failed call must not disturb a result the caller already owns.
    const overBudget = apply(input.view(), selection.view(), exact - 1);
    verify(overBudget.hasError &&
        overBudget.error() == LevelsError.resultExceedsBudget,
        "budget failure");
    {
        scope auto view = output.view();
        float remain;
        verify(view.trySample(1, 0, 0, remain) &&
            close(remain, cast(float)sqrt(64.0/255.0)),
            "prior owner preserved");
    }
    auto unmaskedCall = applyWithoutMask(input.view(), exact);
    verify(unmaskedCall.hasValue, "externally importable unmasked overload");
    output = unmaskedCall.value();
    {
        scope auto view = output.view();
        float second;
        verify(view.trySample(0, 1, 0, second) &&
            close(second, cast(float)sqrt(128.0 / 255.0)),
            "nonmasked gamma2 on second pixel");
    }
    auto luminanceStatus = applyLuminance(input.view(), exact);
    verify(luminanceStatus.hasValue,
        "externally importable color-d luminance stretch");
    RasterLease!float luminanceOutput = luminanceStatus.value();
    {
        scope auto view = luminanceOutput.view();
        verify(view.width == 2 && view.height == 1 && view.planeCount == 3,
            "archived luminance output shape");
        float first, second;
        verify(view.trySample(2, 0, 0, first) && first == 0.0f &&
            view.trySample(0, 1, 0, second) && second >= 0.0f &&
            second <= 1.0f,
            "archived XYZ-D65-Y lower endpoint and normalized output");
    }
    ulong rangeSum;
    auto borrowed = input.view().withImageSamples(0, Region2D(0,0,2,1),
        (scope ImageSamples!ubyte values) @safe { rangeSum=values.fold!"a+b"(0UL); });
    verify(borrowed.hasValue && rangeSum==128,"archived image-range import and UFCS");
    ImageSamples!(ubyte,ImageRangeLifetime.retained) kept;
    verify(input.tryRetainImageSamples(0,Region2D(0,0,2,1),kept).hasValue,"archived retained range");
    ubyte[2] collected;
    auto copied=kept.tryCopyImageSamples(collected[]);
    verify(copied.hasValue && copied.value()==2 && collected[]==[0,128],"archived range collection");
    bool[3] rgbOnly = [true, true, true];
    auto blurredStatus = input.view().tryGaussianBlurOwned(Region2D(0,0,2,1),
        rgbOnly[], 0.75f, ImageSampleDomain.normalized, ImageOperationLimits(1024,4096));
    verify(blurredStatus.hasValue,"archived typed Gaussian");
    auto blurred = blurredStatus.value();
    auto resizedStatus = blurred.view().tryResizeNearestOwned(Region2D(0,0,2,1),
        1,1,ImageOperationLimits(1024,0));
    verify(resizedStatus.hasValue,"archived typed nearest");
    auto resized = resizedStatus.value();
    verify(resized.view().width==1&&resized.view().planeCount==3,"archived operator shape");
    writeln("M3_LEVELS_ARCHIVED_EXTERNAL=PASS; archived-package DUB, raster operators, image ranges, " ~
        "@safe masked/unmasked, RGB histogram/LUTs and color-d luminance stretch");
}
