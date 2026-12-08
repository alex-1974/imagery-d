// Independent first-reader consumer, 2026-12-08. Public API only.
module app;
import imagery.watershed;
import imagery.threshold : ThresholdInput, ThresholdMissing, ThresholdSignal;
import imagery.mask_topology : MaskInput, DistanceOptions, DistancePlane,
    MaskConnectivity, tryDistanceTransformOwned;
import imagery.raster_ops : ImageOperationLimits, RasterImageError, ImageSampleDomain;
import raster : RasterLease, RasterView, OwnedByteResource, PlaneByteLayout,
    Region2D, tryAdoptMallocResource, tryImportOwnedRaster;
import core.stdc.stdlib : malloc, free;
import core.memory : GC;
import std.exception : enforce;
import std.math : isFinite;
import std.stdio : writeln;

private size_t checks;
void check(bool ok, string description) @safe
{
    ++checks;
    assert(ok, description); // All matrix cells deliberately retain assertions.
}

// POD fixture setup is the only trusted boundary; no library internals used.
RasterLease!T rasterOf(T)(size_t w, size_t h, size_t planes, const(T)[] values) @trusted
{
    enforce(values.length == w*h*planes);
    auto memory = cast(T*)malloc(values.length*T.sizeof);
    enforce(memory !is null);
    memory[0..values.length] = values[];
    OwnedByteResource resource;
    if (!tryAdoptMallocResource(memory, values.length*T.sizeof, resource))
    {
        free(memory);
        enforce(false, "fixture adoption");
    }
    auto layouts = new PlaneByteLayout[planes];
    foreach (p; 0..planes)
        layouts[p] = PlaneByteLayout(p*w*h*T.sizeof, w*T.sizeof, T.sizeof);
    RasterLease!T result;
    enforce(tryImportOwnedRaster!T(resource, layouts, Region2D(0,0,w,h), result).ok);
    return result;
}

T read(T)(scope RasterView!T view, size_t plane, size_t x, size_t y) @safe
{
    T value;
    check(view.trySample(plane,x,y,value), "public checked sample");
    return value;
}

void triple(scope RasterView!uint view, size_t x, size_t y,
    uint label, uint available, uint ridge) @safe
{
    check(read(view,WatershedPlane.label,x,y) == label, "label role");
    check(read(view,WatershedPlane.validity,x,y) == available, "availability role");
    check(read(view,WatershedPlane.ridge,x,y) == ridge, "ridge role");
}

ImageOperationLimits ample() @safe { return ImageOperationLimits(1_000_000,1_000_000); }

void defaults() @safe
{
    auto options = WatershedOptions.init;
    check(options.markerPlane == 0, "default marker plane");
    check(options.connectivity == MaskConnectivity.four, "default four neighbors");
    check(options.missing == ThresholdMissing.exclude, "default missing exclusion");
    check(options.lines == WatershedLinePolicy.none && WatershedLinePolicy.init == WatershedLinePolicy.none,
        "no implicit ridge construction");
    check(WatershedPlane.init == WatershedPlane.label, "default plane is not availability");
    check(RasterLease!uint.init.view.planeCount == 0, "init owner is not a successful output");
    check(ImageOperationLimits.init.maxResultBytes == 0 && ImageOperationLimits.init.maxWorkBytes == 0,
        "default caps are zero, not unlimited");
}

RasterLease!uint distancePipeline() @safe
{
    // Two 3x3 rectangular lobes connected by a two-pixel neck; not the guide fixture.
    auto pixels = new ubyte[8*5];
    foreach (y; 1..4) foreach (x; 0..8)
        if (x < 3 || x >= 5 || y == 2) pixels[y*8+x] = 9;
    auto seeds = new uint[2*8*5];
    seeds[0..40] = 999; // Decoy plane must be ignored completely.
    seeds[40+2*8+1] = 13;
    seeds[40+2*8+6] = uint.max;
    auto mask = rasterOf!ubyte(8,5,1,pixels);
    auto markers = rasterOf!uint(8,5,2,seeds);
    const roi = Region2D(0,0,8,5);
    auto distanceStatus = mask.view.tryDistanceTransformOwned(roi,MaskInput.init,
        DistanceOptions(1,1,true),ample());
    check(distanceStatus.hasValue, "distance preprocessor succeeds");
    auto height = distanceStatus.value();
    {
        bool writable;
        scope auto edit = height.tryWritableView(writable);
        check(writable, "owned distance supports explicit elevation editing");
        foreach (y; 0..5) foreach (x; 0..8)
        {
            double d;
            check(edit.trySample(DistancePlane.distance,x,y,d) && isFinite(d) && d >= 0,
                "finite nonnegative distance");
            check(edit.trySetSample(DistancePlane.distance,x,y,-d), "negative elevation");
        }
    }
    auto options = WatershedOptions.init;
    options.markerPlane = 1;
    auto status = height.view.tryMarkerWatershedOwned(markers.view,roi,
        ThresholdInput.init,options,ample(),mask.view);
    check(status.hasValue, "distance -> negative elevation -> explicit markers");
    auto output = status.value();
    check(output.view.width == 8 && output.view.height == 5 && output.view.planeCount == 3,
        "three separate uint planes");
    triple(output.view,1,2,13,1,0);
    triple(output.view,6,2,uint.max,1,0);
    foreach (y; 0..5) foreach (x; 0..8)
    {
        if (!pixels[y*8+x]) triple(output.view,x,y,0,0,0);
        else
        {
            const label = read(output.view,WatershedPlane.label,x,y);
            check(label == 13 || label == uint.max, "no-line mode completely covers seeded domain");
            check(read(output.view,WatershedPlane.validity,x,y) == 1, "available foreground");
            check(read(output.view,WatershedPlane.ridge,x,y) == 0, "no-line ridge plane stays zero");
        }
    }
    check(read(markers.view,1,6,2) == uint.max && read(markers.view,0,0,0) == 999,
        "uint max and ignored marker plane remain unchanged");
    check(read(mask.view,0,1,2) == 9, "domain input unchanged");
    return output; // Inputs and both Result carriers disappear before caller reads.
}

void plateauAndProtectedSeeds() @safe
{
    auto height = rasterOf!float(5,1,1,[float(0),0,0,0,0]);
    auto markers = rasterOf!uint(5,1,1,[uint(900),0,0,0,7]);
    const roi = Region2D(0,0,5,1);
    auto noLine = height.view.tryMarkerWatershedOwned(markers.view,roi,
        ThresholdInput.init,WatershedOptions.init,ample());
    check(noLine.hasValue, "flat no-line flood");
    auto membership = noLine.value();
    uint[5] expected = [900,900,900,7,7];
    foreach (x; 0..5) triple(membership.view,x,0,expected[x],1,0);
    auto options = WatershedOptions.init;
    options.lines = WatershedLinePolicy.blockConflicts;
    auto lines = height.view.tryMarkerWatershedOwned(markers.view,roi,
        ThresholdInput.init,options,ample());
    check(lines.hasValue, "procedural conflict barriers");
    auto barriers = lines.value();
    foreach (x; 0..5)
        if (x == 2) triple(barriers.view,x,0,0,1,1);
        else triple(barriers.view,x,0,expected[x],1,0);
    check(read(membership.view,0,2,0) == 900, "new result does not overwrite retained old owner");

    auto adjacentHeight = rasterOf!double(4,1,1,[0.0,0,0,0]);
    auto adjacent = rasterOf!uint(4,1,2,[uint(999),999,999,999, uint.max,17,0,0]);
    options.markerPlane = 1;
    auto protectedStatus = adjacentHeight.view.tryMarkerWatershedOwned(adjacent.view,
        Region2D(0,0,4,1),ThresholdInput.init,options,ample());
    check(protectedStatus.hasValue, "adjacent distinct seeds are legal");
    auto protectedOutput = protectedStatus.value();
    triple(protectedOutput.view,0,0,uint.max,1,0);
    triple(protectedOutput.view,1,0,17,1,0);
    triple(protectedOutput.view,2,0,17,1,0);
    check(read(adjacent.view,1,0,0) == uint.max, "protected max seed unchanged");
    {
        bool writable;
        scope auto edit = protectedOutput.tryWritableView(writable);
        check(writable && edit.trySetSample(WatershedPlane.label,0,0,123), "output is an independent writable owner");
    }
    check(read(adjacent.view,1,0,0) == uint.max, "output write cannot mutate marker source");
    triple(membership.view,0,0,900,1,0);
}

void noDataAndCoordinates() @safe
{
    auto height = rasterOf!float(5,1,1,[float(1),float.nan,1,1,1]);
    auto seeds = rasterOf!uint(5,1,1,[uint(11),0,0,0,0]);
    const roi = Region2D(0,0,5,1);
    auto exclude = height.view.tryMarkerWatershedOwned(seeds.view,roi,
        ThresholdInput.init,WatershedOptions.init,ample());
    check(exclude.hasValue, "NaN excluded by default");
    auto available = exclude.value();
    triple(available.view,0,0,11,1,0);
    triple(available.view,1,0,0,0,0);
    triple(available.view,2,0,0,1,0); // Distinguishes unseeded from NoData/ridge.
    auto options = WatershedOptions.init; options.missing = ThresholdMissing.reject;
    auto reject = height.view.tryMarkerWatershedOwned(seeds.view,roi,
        ThresholdInput.init,options,ample());
    check(reject.hasError && reject.error() == RasterImageError.invalidSample, "reject invalid observations");
    auto onMissing = rasterOf!uint(5,1,1,[uint(11),23,0,0,0]);
    auto seededMissing = height.view.tryMarkerWatershedOwned(onMissing.view,roi,
        ThresholdInput.init,WatershedOptions.init,ample());
    check(seededMissing.hasError && seededMissing.error() == RasterImageError.invalidSample,
        "positive seed cannot disappear on excluded support");
    auto outside = height.view.tryMarkerWatershedOwned(onMissing.view,Region2D(2,0,3,1),
        ThresholdInput.init,options,ample());
    check(outside.hasValue, "seeds and missing observations outside ROI are outside this run");
    triple(outside.value().view,0,0,0,1,0);

    auto finite = rasterOf!float(3,1,1,[float(0),0,0]);
    auto explicitMarkers = rasterOf!uint(3,1,1,[uint(11),0,0]);
    auto mask = rasterOf!ubyte(3,1,1,[ubyte(1),0,1]);
    auto masked = finite.view.tryMarkerWatershedOwned(explicitMarkers.view,Region2D(0,0,3,1),
        ThresholdInput.init,WatershedOptions.init,ample(),mask.view);
    check(masked.hasValue, "explicit byte availability is independent of elevation");
    triple(masked.value().view,1,0,0,0,0);
    triple(masked.value().view,2,0,0,1,0);

    auto diagonal = rasterOf!double(2,2,1,[0.0,double.nan,double.nan,0]);
    auto diagonalSeeds = rasterOf!uint(2,2,1,[uint(31),0,0,0]);
    foreach (neighbors; [MaskConnectivity.four,MaskConnectivity.eight])
    {
        auto policy = WatershedOptions.init; policy.connectivity = neighbors;
        auto result = diagonal.view.tryMarkerWatershedOwned(diagonalSeeds.view,Region2D(0,0,2,2),
            ThresholdInput.init,policy,ample());
        check(result.hasValue, "explicit connectivity");
        triple(result.value().view,1,1,neighbors == MaskConnectivity.four ? 0 : 31,1,0);
    }

    auto largeHeight = rasterOf!ushort(5,3,1,new ushort[15]);
    auto offsetIds = new uint[30];offsetIds[15+1*5+2] = 4321;
    auto offsetMarkers = rasterOf!uint(5,3,2,offsetIds);
    options = WatershedOptions.init; options.markerPlane = 1;
    auto cropped = largeHeight.view.tryMarkerWatershedOwned(offsetMarkers.view,Region2D(1,1,3,1),
        ThresholdInput.init,options,ample());
    check(cropped.hasValue && cropped.value().view.width == 3 && cropped.value().view.height == 1,
        "ROI output dimensions");
    foreach (x; 0..3) triple(cropped.value().view,x,0,4321,1,0);
}

void elevationStorage(T)() @safe
{
    auto height = rasterOf!T(3,1,1,[T(0),T(1),T(2)]);
    auto seed = rasterOf!uint(3,1,1,[uint.max,0,0]);
    auto result = height.view.tryMarkerWatershedOwned(seed.view,Region2D(0,0,3,1),
        ThresholdInput.init,WatershedOptions.init,ample());
    check(result.hasValue, "supported elevation sample type");
    triple(result.value().view,2,0,uint.max,1,0);
}

void measurements() @safe
{
    auto normalized = rasterOf!ubyte(2,1,1,[ubyte(0),255]);
    auto ids = rasterOf!uint(2,1,1,[uint(73),0]);
    ThresholdInput input; input.domain = ImageSampleDomain.normalized;
    auto result = normalized.view.tryMarkerWatershedOwned(ids.view,Region2D(0,0,2,1),
        input,WatershedOptions.init,ample());
    check(result.hasValue, "normalized unsigned measurement");
    triple(result.value().view,1,0,73,1,0);
    auto rgb = rasterOf!float(2,1,3,[float(0),1,0,1,0,1]);
    foreach (signal; [ThresholdSignal.linearLuminance,ThresholdSignal.srgbLuminance])
    {
        input = ThresholdInput.init; input.signal = signal;
        auto luminance = rgb.view.tryMarkerWatershedOwned(ids.view,Region2D(0,0,2,1),
            input,WatershedOptions.init,ample());
        check(luminance.hasValue, "declared RGB luminance input");
        triple(luminance.value().view,1,0,73,1,0);
    }
}

void limitsAndErrors() @safe
{
    auto height = rasterOf!double(3,1,1,[0.0,0,0]);
    auto markers = rasterOf!uint(3,1,1,[uint(5),0,0]);
    const roi = Region2D(0,0,3,1);
    // Exact documented explicit payloads on this x86_64 platform: 12*n and 37*n.
    auto exact = ImageOperationLimits(36,111);
    auto result = height.view.tryMarkerWatershedOwned(markers.view,roi,
        ThresholdInput.init,WatershedOptions.init,exact);
    check(result.hasValue, "exact documented result/work payload admission");
    auto retained = result.value();
    foreach (cap; [ImageOperationLimits.init,ImageOperationLimits(35,111),ImageOperationLimits(36,110)])
    {
        auto failed = height.view.tryMarkerWatershedOwned(markers.view,roi,
            ThresholdInput.init,WatershedOptions.init,cap);
        check(failed.hasError && failed.error() == RasterImageError.budgetExceeded, "insufficient caps have no output value");
    }
    auto cancelledLimits = ample();
    cancelledLimits.cancelled = () @safe { return true; };
    auto cancelled = height.view.tryMarkerWatershedOwned(markers.view,roi,
        ThresholdInput.init,WatershedOptions.init,cancelledLimits);
    check(cancelled.hasError && cancelled.error() == RasterImageError.cancelled, "cooperative cancellation result");
    auto throwing = ample();
    throwing.cancelled = () @safe { throw new Exception("reader-query"); };
    bool propagated;
    try { auto unused = height.view.tryMarkerWatershedOwned(markers.view,roi,
        ThresholdInput.init,WatershedOptions.init,throwing); }
    catch (Exception e) { propagated = e.msg == "reader-query"; }
    check(propagated, "query exceptions propagate independently of Result");
    auto wrong = WatershedOptions.init; wrong.markerPlane = 1;
    auto badPlane = height.view.tryMarkerWatershedOwned(markers.view,roi,ThresholdInput.init,wrong,ample());
    check(badPlane.hasError && badPlane.error() == RasterImageError.invalidChannels, "bad marker plane");
    wrong = WatershedOptions.init; wrong.lines = cast(WatershedLinePolicy)255;
    auto badPolicy = height.view.tryMarkerWatershedOwned(markers.view,roi,ThresholdInput.init,wrong,ample());
    check(badPolicy.hasError && badPolicy.error() == RasterImageError.invalidParameter, "unsupported policy");
    auto shortMarkers = rasterOf!uint(2,1,1,[uint(5),0]);
    auto mismatch = height.view.tryMarkerWatershedOwned(shortMarkers.view,roi,
        ThresholdInput.init,WatershedOptions.init,ample());
    check(mismatch.hasError && mismatch.error() == RasterImageError.invalidParameter, "markers require full-source matching dimensions");
    auto wrongMask = rasterOf!ubyte(3,1,2,[ubyte(1),1,1,1,1,1]);
    auto invalidMask = height.view.tryMarkerWatershedOwned(markers.view,roi,
        ThresholdInput.init,WatershedOptions.init,ample(),wrongMask.view);
    check(invalidMask.hasError && invalidMask.error() == RasterImageError.invalidMask, "external mask has one plane");
    auto invalidSource = RasterView!double.init.tryMarkerWatershedOwned(markers.view,roi,
        ThresholdInput.init,WatershedOptions.init,ample());
    check(invalidSource.hasError && invalidSource.error() == RasterImageError.invalidSource, "init source rejected");
    auto invalidRoi = height.view.tryMarkerWatershedOwned(markers.view,Region2D(3,0,1,1),
        ThresholdInput.init,WatershedOptions.init,ample());
    check(invalidRoi.hasError && invalidRoi.error() == RasterImageError.invalidRegion, "outside ROI rejected");
    triple(retained.view,1,0,5,1,0);
    check(read(height.view,0,1,0) == 0 && read(markers.view,0,0,0) == 5, "failure paths preserve inputs");
}

void main() @safe
{
    defaults();
    auto retained = distancePipeline();
    GC.collect();
    triple(retained.view,1,2,13,1,0);
    triple(retained.view,6,2,uint.max,1,0);
    plateauAndProtectedSeeds();
    noDataAndCoordinates();
    elevationStorage!ubyte(); elevationStorage!ushort();
    elevationStorage!float(); elevationStorage!double();
    measurements();
    limitsAndErrors();
    triple(retained.view,6,2,uint.max,1,0);
    writeln("PASS independent watershed reader: ",checks," checks; frontend=",__VERSION__);
}
