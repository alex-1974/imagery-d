# Compose typed raster operations

These are **develop additions after v0.5.0**. Import `imagery.raster_ops`
directly for the owned Gaussian and nearest adapters. Keep using existing
slice/workspace entry points when you already control packed working storage.
The [contract matrix](../raster-operator-contracts.md) lists admitted types,
masks, domains and unsupported combinations.

A raster view supplies geometry and storage layout. It does not declare color,
alpha or validity. In this example the caller declares four linear RGB/straight
alpha channels, processes RGB numerically and preserves alpha by selecting only
the first three planes. Unsigned samples are explicitly normalized. For encoded
sRGB, these numeric channel operations do not secretly decode transfer functions;
convert with color-d first when linear-light filtering is required.

The complete program uses a layout reversed along both axes and
returns an image that outlives every input and intermediate. An application
normally obtains its initial raster-d owner from decoding or its own storage.

```d
import imagery.raster_ops;
import imagery.presentation.levels : tryLevelsOwned, Levels;
import raster : RasterLease, OwnedByteResource, PlaneByteLayout, Region2D,
    tryAdoptMallocResource, tryImportOwnedRaster;
import core.stdc.stdlib : malloc;
import std.exception : enforce;
import std.math : abs;

// Example setup only: the application declares these bytes as linear RGB
// and straight alpha. The operators infer neither role from plane count.
RasterLease!ubyte inputRaster() @trusted
{
    auto memory = cast(ubyte*)malloc(24);
    enforce(memory !is null);
    foreach (y; 0 .. 2) foreach (x; 0 .. 3)
    {
        const offset = (1-y)*12 + (2-x)*4;
        memory[offset .. offset+4] = [cast(ubyte)(32+x*48), 96, 160, 128];
    }
    OwnedByteResource resource;
    enforce(tryAdoptMallocResource(memory, 24, resource));
    PlaneByteLayout[4] layout;
    foreach (c; 0 .. 4) layout[c] = PlaneByteLayout(20+c, -12, -4);
    RasterLease!ubyte image;
    enforce(tryImportOwnedRaster!ubyte(resource, layout[], Region2D(0,0,3,2), image).ok);
    return image;
}

void main() @safe
{
    RasterLease!float result;
    {
        auto input = inputRaster();
        const roi = Region2D(0,0,3,2);
        bool[4] rgbOnly = [true, true, true, false];
        auto limits = ImageOperationLimits(4096, 4096);
        auto blurResult = input.view().tryGaussianBlurOwned(roi, rgbOnly[], 1.0f,
            ImageSampleDomain.normalized, limits);
        enforce(blurResult.hasValue);
        auto blurred = blurResult.value();
        auto toneResult = blurred.view().tryLevelsOwned(roi, rgbOnly[],
            Levels(0,1,2,0,1), limits.maxResultBytes);
        enforce(toneResult.hasValue);
        auto toned = toneResult.value();
        auto resizeResult = toned.view().tryResizeNearestOwned(roi, 2, 1, limits);
        enforce(resizeResult.hasValue);
        result = resizeResult.value();
    }
    scope auto view = result.view();
    float alpha;
    enforce(view.width == 2 && view.height == 1 && view.planeCount == 4);
    enforce(view.trySample(3,1,0,alpha) && abs(alpha - 128.0f/255) < 1e-7f);
}
```

Each Result is checked separately. UFCS does not turn a status or Result into
an image receiver. Extract a named raster owner before borrowing its view;
this also respects the documented [owning Result limits](../result-ownership.md).

A selection mask for Gaussian is a full-source, single-plane byte raster:
0 preserves the converted original, 255 applies the blur, and intermediate
bytes blend the two. A separate validity mask marks source availability;
zero anywhere in a selected channel's required halo rejects this strict
operation. Nearest checks only the samples it selects. No automatic exclusion,
NoData sentinel, alpha inference or interpolation of a validity mask occurs.

The Gaussian ROI uses neighbors from the source outside the ROI and replicates
only at source boundaries. Owned output starts at (0,0), corresponding to the
ROI origin. Nearest then maps pixel centers over that ROI's complete cell extent.
Source storage stays unchanged; every successful output has independent storage.
Budget failures and cancellation return no partial owner. Allocation/query
exceptions can still propagate. Payload budgets are not process RSS limits.
