// Independent first-reader consumer, 2026-12-07. Not copied from author tests.
module app;
import imagery.contours;
import imagery.contour_geometry : trySimplifyContoursOwned;
import imagery.mask_topology : MaskInput;
import imagery.threshold : ThresholdInput, ThresholdSignal, ThresholdMissing;
import imagery.raster_ops : RasterImageError, ImageSampleDomain;
import raster : RasterLease, OwnedByteResource, PlaneByteLayout, Region2D,
    tryAdoptMallocResource, tryImportOwnedRaster;
import core.stdc.stdlib : malloc, free;
import core.memory : GC;
import std.exception : enforce;
import std.math : isNaN, abs;
import std.stdio : writeln;

private size_t checks;
void check(bool condition, string message) @safe
{
    ++checks;
    assert(condition, message); // Deliberately debug builds; assertions must run.
}

// Only fixture allocation crosses a trusted boundary. All extraction/adaptation
// and assertions below use supported public APIs in @safe code.
RasterLease!T rasterOf(T)(size_t w, size_t h, size_t planes, const(T)[] values) @trusted
{
    enforce(values.length == w*h*planes);
    const bytes = values.length*T.sizeof;
    auto memory = cast(T*)malloc(bytes);
    enforce(memory !is null);
    memory[0..values.length] = values[];
    OwnedByteResource resource;
    if (!tryAdoptMallocResource(memory, bytes, resource))
    {
        free(memory);
        enforce(false, "fixture adoption failed");
    }
    auto layouts = new PlaneByteLayout[planes];
    foreach (p; 0..planes)
        layouts[p] = PlaneByteLayout(p*w*h*T.sizeof, w*T.sizeof, T.sizeof);
    RasterLease!T owner;
    enforce(tryImportOwnedRaster!T(resource, layouts, Region2D(0,0,w,h), owner).ok);
    return owner;
}

ContourLimits generous() @safe { return ContourLimits(1<<20, 1<<22, 10000, 1000); }

void defaults() @safe
{
    check(!ContourSet.init.isValid, "init is not an extraction");
    check(ContourSet.init.paths.length == 0, "init paths empty");
    check(isNaN(ContourVertex.init.x) && isNaN(ContourVertex.init.y), "NaN vertex sentinel");
    auto path = ContourPath.init;
    check(!path.closed && path.count == 0 && path.parent == size_t.max, "empty descriptor");
    check(isNaN(path.left) && isNaN(path.top) && isNaN(path.right) && isNaN(path.bottom), "undefined bounds");
    check(path.length == 0 && path.signedArea == 0, "empty metrics");
    check(ContourValidity.init == ContourValidity.notChecked, "validity is not success");
    check(ContourGeometry.init == ContourGeometry.pixelCells, "default geometry");
    check(IsolineComparison.init == IsolineComparison.greater, "strict default");
    check(IsolineConnectivity.init == IsolineConnectivity.four, "four default");
    check(IsolineOptions.init.level == 0 && IsolineOptions.init.missing == ThresholdMissing.exclude, "isoline defaults");
    auto limits = ContourLimits.init;
    check(limits.maxResultBytes == 0 && limits.maxWorkBytes == 0 &&
        limits.maxVertices == 0 && limits.maxPaths == 0 && limits.cancelled is null, "zero admission");
}

ContourSet cellsAndLabels() @safe
{
    // Domain is a 4x4 annulus at a nonzero offset in a larger raster.
    auto bytes = new ubyte[7*6];
    auto ids = new uint[7*6];
    foreach (y; 1..5) foreach (x; 2..6)
    {
        const rim = x == 2 || x == 5 || y == 1 || y == 4;
        bytes[y*7+x] = rim ? 17 : 0; // Any nonzero byte, not only 255.
        ids[y*7+x] = rim ? 11 : 29;  // A different label fills the hole.
    }
    auto source = rasterOf!ubyte(7,6,1,bytes);
    auto labels = rasterOf!uint(7,6,1,ids);
    const roi = Region2D(2,1,4,4);
    auto result = source.view.tryMaskContoursOwned(roi, MaskInput.init, generous());
    check(result.hasValue, "mask extraction");
    auto rings = result.value();
    check(rings.isValid && rings.sourceRegion == roi && rings.scalarLevel == 0, "domain metadata");
    check(rings.geometry == ContourGeometry.pixelCells && rings.paths.length == 2, "two cell rings");
    double area, perimeter;
    area = 0; perimeter = 0; // D floating .init is NaN.
    size_t exterior = size_t.max, hole = size_t.max;
    foreach (i, p; rings.paths)
    {
        auto v = rings.vertices[p.first..p.first+p.count];
        check(p.closed && v[0] == v[$-1] && p.label == 1, "closed synthetic label");
        check(p.validity == ContourValidity.notChecked, "extraction is not geometric validation");
        check(p.sourceSignedArea == p.signedArea && p.sourceLength == p.length, "source metrics");
        check(v[0].y == p.top, "lowest row start");
        area += p.signedArea; perimeter += p.length;
        if (p.hole) hole = i; else exterior = i;
    }
    check(area == 12 && perimeter == 24, "independent cell count and boundary edge count");
    check(exterior != size_t.max && hole != size_t.max, "shell and hole");
    check(rings.paths[hole].parent == exterior && rings.paths[exterior].parent == size_t.max, "same-label nesting");
    check(rings.paths[exterior].signedArea == 16 && rings.paths[hole].signedArea == -4, "directed areas");
    check(rings.paths[exterior].left == 1.5 && rings.paths[exterior].top == .5 &&
        rings.paths[exterior].right == 5.5 && rings.paths[exterior].bottom == 4.5, "source-view half edges");
    check(rings.paths[exterior].touchesDomainEdge && !rings.paths[hole].touchesDomainEdge, "ROI edge flags");
    check(rings.payloadBytes == rings.vertices.length*ContourVertex.sizeof + rings.paths.length*ContourPath.sizeof, "payload accounting");
    auto labeled = labels.view.tryLabelContoursOwned(roi,0,generous());
    check(labeled.hasValue, "label extraction");
    auto set = labeled.value();
    check(set.paths.length == 3, "shared label boundaries retained twice");
    bool foundInner;
    foreach (p; set.paths) if (p.label == 29)
    {
        foundInner = true;
        check(!p.hole && p.signedArea == 4 && p.parent == size_t.max, "different label has its own hierarchy");
    }
    check(foundInner, "original positive label retained");
    ubyte sample;
    check(source.view.trySample(0,2,1,sample) && sample == 17, "source unchanged");
    return rings; // Both source owners and Result carriers die here.
}

void masksAndFailures() @safe
{
    auto source = rasterOf!ubyte(1,1,2,[ubyte(42),0]);
    auto validity = rasterOf!ubyte(1,1,1,[ubyte(0)]);
    const roi = Region2D(0,0,1,1);
    auto available = source.view.tryMaskContoursOwned(roi,MaskInput.init,generous());
    check(available.hasValue && available.value().paths.length == 1, "no implicit alpha or second-plane validity");
    auto excluded = source.view.tryMaskContoursOwned(roi,MaskInput(0,1),generous());
    check(excluded.hasValue, "unavailable is excluded");
    auto empty = excluded.value();
    check(empty.isValid && empty.paths.length == 0 && empty.sourceRegion == roi, "valid empty differs from init");
    auto external = source.view.tryMaskContoursOwned(roi,MaskInput.init,generous(),validity.view);
    check(external.hasValue && external.value().paths.length == 0, "external availability combined");
    auto combined = source.view.tryMaskContoursOwned(roi,MaskInput(0,1),generous(),validity.view);
    check(combined.hasValue && combined.value().paths.length == 0, "both availability inputs accepted");
    auto invalidMask = source.view.tryMaskContoursOwned(roi,MaskInput.init,generous(),source.view);
    check(invalidMask.hasError && invalidMask.error() == RasterImageError.invalidMask, "full-source one-plane mask required");
    auto noBudget = source.view.tryMaskContoursOwned(roi,MaskInput.init,ContourLimits.init);
    check(noBudget.hasError && noBudget.error() == RasterImageError.budgetExceeded, "default admission fails");
    foreach (which; 0..4)
    {
        auto cap = generous();
        final switch (which)
        {
            case 0: cap.maxResultBytes = 1; break;
            case 1: cap.maxWorkBytes = 1; break;
            case 2: cap.maxVertices = 4; break; // Single cell requires five stored vertices.
            case 3: cap.maxPaths = 0; break;
        }
        auto limited = source.view.tryMaskContoursOwned(roi,MaskInput.init,cap);
        check(limited.hasError && limited.error() == RasterImageError.budgetExceeded, "explicit cap fails without value");
    }
    auto wrongRegion = source.view.tryMaskContoursOwned(Region2D(1,0,1,1),MaskInput.init,generous());
    check(wrongRegion.hasError && wrongRegion.error() == RasterImageError.invalidRegion, "invalid ROI");
    auto stopped = generous();
    stopped.cancelled = () @safe { return true; };
    auto cancelled = source.view.tryMaskContoursOwned(roi,MaskInput.init,stopped);
    check(cancelled.hasError && cancelled.error() == RasterImageError.cancelled, "cooperative cancellation status");
    auto throwing = generous();
    throwing.cancelled = () @safe { throw new Exception("reader-query"); };
    bool escaped;
    try { auto unused = source.view.tryMaskContoursOwned(roi,MaskInput.init,throwing); }
    catch (Exception e) { escaped = e.msg == "reader-query"; }
    check(escaped, "query exceptions propagate");
    check(available.value().paths.length == 1, "prior result survives failures");

    auto unknown = rasterOf!ubyte(3,3,2,[ubyte(1),1,1,1,1,1,1,1,1, 1,1,1,1,0,1,1,1,1]);
    auto around = unknown.view.tryMaskContoursOwned(Region2D(0,0,3,3),MaskInput(0,1),generous());
    check(around.hasValue && around.value().paths.length == 2, "missing cell forms exclusion");
    bool unknownBoundary;
    foreach (p; around.value().paths) if (p.hole) unknownBoundary = p.touchesUnavailable;
    check(unknownBoundary, "unavailable is not observed background");
}

void ramp(T)() @safe
{
    auto values = new T[5*4];
    foreach (y; 0..4) foreach (x; 0..5) values[y*5+x] = cast(T)x;
    auto source = rasterOf!T(5,4,1,values);
    IsolineOptions options; options.level = 2.5;
    auto result = source.view.tryIsolinesOwned(Region2D(1,1,3,3),ThresholdInput.init,options,generous());
    check(result.hasValue, "typed ramp isoline");
    auto curves = result.value();
    check(curves.geometry == ContourGeometry.scalarLevel && curves.scalarLevel == 2.5, "scalar metadata");
    check(curves.paths.length == 1, "one ramp curve");
    auto p = curves.paths[0];
    auto v = curves.vertices[p.first..p.first+p.count];
    check(!p.closed && p.parent == size_t.max && p.label == 1 && p.signedArea == 0, "open curve semantics");
    check(p.length == 2 && p.touchesDomainEdge && p.validity == ContourValidity.notChecked, "ramp metrics and flags");
    foreach (point; v) check(point.x == 2.5, "linear interpolation in source coordinates");
    check(v[0].y == 3 && v[$-1].y == 1, "high east side lies to the right");
}

void scalarPolicies() @safe
{
    auto source = rasterOf!float(4,3,1,[float(0),float.nan,2,3, 0,1,2,3, 0,1,2,3]);
    IsolineOptions options; options.level = 1.5;
    const roi = Region2D(0,0,4,3);
    auto exclude = source.view.tryIsolinesOwned(roi,ThresholdInput.init,options,generous());
    check(exclude.hasValue && exclude.value().paths.length == 1, "exclude omits affected cells");
    check(exclude.value().paths[0].touchesUnavailable && exclude.value().paths[0].length == 1, "missing endpoint flagged");
    options.missing = ThresholdMissing.reject;
    auto reject = source.view.tryIsolinesOwned(roi,ThresholdInput.init,options,generous());
    check(reject.hasError && reject.error() == RasterImageError.invalidSample, "reject nonfinite observation");
    auto shortRow = source.view.tryIsolinesOwned(Region2D(0,0,4,1),ThresholdInput.init,options,generous());
    check(shortRow.hasError && shortRow.error() == RasterImageError.invalidSample, "even one-row domains validate samples");
    auto finite = rasterOf!ubyte(2,2,1,[ubyte(0),255,0,255]);
    ThresholdInput normalized; normalized.domain = ImageSampleDomain.normalized;
    options = IsolineOptions.init; options.level = .5;
    auto norm = finite.view.tryIsolinesOwned(Region2D(0,0,2,2),normalized,options,generous());
    check(norm.hasValue && norm.value().vertices[0].x == .5, "normalized unsigned measurement units");
    auto rgb = rasterOf!float(2,2,3,[float(0),1,0,1, 0,1,0,1, 0,1,0,1]);
    foreach (signal; [ThresholdSignal.linearLuminance, ThresholdSignal.srgbLuminance])
    {
        ThresholdInput input; input.signal = signal;
        auto lum = rgb.view.tryIsolinesOwned(Region2D(0,0,2,2),input,options,generous());
        check(lum.hasValue && abs(lum.value().vertices[0].x-.5) < 1e-12, "declared RGB luminance");
    }
    auto saddle = rasterOf!double(2,2,1,[1.0,0,0,1]);
    foreach (high; [IsolineConnectivity.four, IsolineConnectivity.eight])
    {
        options.high = high;
        auto result = saddle.view.tryIsolinesOwned(Region2D(0,0,2,2),ThresholdInput.init,options,generous());
        check(result.hasValue && result.value().paths.length == 2, "both explicit saddle policies usable");
    }
    auto flat = rasterOf!double(2,2,1,[.5,.5,.5,.5]);
    foreach (comparison; [IsolineComparison.greater, IsolineComparison.greaterEqual])
    {
        options.comparison = comparison;
        auto result = flat.view.tryIsolinesOwned(Region2D(0,0,2,2),ThresholdInput.init,options,generous());
        check(result.hasValue && result.value().paths.length == 0, "constant equality plateau emits no path");
    }
}

void adaptation(ContourSet original) @safe
{
    auto result = original.trySimplifyContoursOwned(.01,generous());
    version (ReaderGeometry)
    {
        check(result.hasValue, "geometry adapter enabled and succeeds");
        auto reduced = result.value();
        check(reduced.geometry == ContourGeometry.simplified && reduced.paths.length == original.paths.length, "simplified model");
        check(reduced.vertices.length < original.vertices.length, "collinear vertices reduced");
        foreach (i, p; reduced.paths)
        {
            check(p.validity == ContourValidity.valid && p.closed, "individual square ring validation");
            check(p.parent == original.paths[i].parent && p.label == original.paths[i].label, "extraction provenance retained");
            check(p.sourceLength == original.paths[i].length && p.sourceSignedArea == original.paths[i].signedArea, "original metrics retained");
            foreach (point; reduced.vertices[p.first..p.first+p.count])
            {
                bool found;
                foreach (sourcePoint; original.vertices) if (point == sourcePoint) found = true;
                check(found, "ordered-source subset contains only source points");
            }
        }
        auto again = reduced.trySimplifyContoursOwned(.01,generous());
        check(again.hasError && again.error() == RasterImageError.invalidParameter, "repeat simplification rejected");
        auto negative = original.trySimplifyContoursOwned(-1,generous());
        check(negative.hasError && negative.error() == RasterImageError.invalidParameter, "negative tolerance rejected");
    }
    else check(result.hasError && result.error() == RasterImageError.invalidParameter, "no-io adapter is explicitly disabled");
    auto init = ContourSet.init.trySimplifyContoursOwned(.01,generous());
    check(init.hasError && init.error() == RasterImageError.invalidParameter, "init cannot be adapted");
    check(original.geometry == ContourGeometry.pixelCells, "adaptation leaves original unchanged");
}

void main() @safe
{
    defaults();
    auto retained = cellsAndLabels();
    auto vertices = retained.vertices;
    auto paths = retained.paths;
    auto copy = retained;
    retained = ContourSet.init;
    GC.collect();
    check(copy.isValid && paths.length == 2 && vertices.length == 26, "immutable data outlives owners, results and set copy");
    masksAndFailures();
    ramp!ubyte(); ramp!ushort(); ramp!float(); ramp!double();
    scalarPolicies();
    adaptation(copy);
    version (ReaderGeometry) enum mode = "geometry";
    else enum mode = "no-io";
    writeln("PASS independent contours reader: ", mode, ", ", checks, " checks; frontend=", __VERSION__);
}
