// Bounded #220 coverage supplement: public types, planning, callbacks, worker.
module app;
import imagery.analysis.feature_regions : Source, Sample, Value, Feature,
    Provenance, Engine, describeFeature, resolveFeaturePlan, runFeatureView;
import imagery.analysis.feature_contracts : FeatureUnit;
import imagery.analysis.feature_worker32 : Float32FeatureWorker, FeaturePlanes32;
import raster : RasterLease, OwnedByteResource, PlaneByteLayout, Region2D,
    RasterPlaneWindow, tryAdoptMallocResource, tryImportOwnedRaster, withPlane;
import core.stdc.stdlib : malloc, free;
import std.exception : enforce;
import std.stdio : writeln;

RasterLease!float fixture() @trusted
{
    auto memory = cast(float*)malloc(4*float.sizeof);
    enforce(memory !is null);
    memory[0..4] = [3.0f,5,7,9];
    OwnedByteResource backing;
    if (!tryAdoptMallocResource(memory,4*float.sizeof,backing))
    { free(memory); enforce(false); }
    RasterLease!float owner;
    enforce(tryImportOwnedRaster!float(backing,[PlaneByteLayout(0,8,4)],
        Region2D(0,0,2,2),owner).ok);
    return owner;
}

void coreAndPlanning() @safe
{
    assert(!Sample.init.valid && !Value.init.valid && !Value.init.orientationValid);
    assert(Feature.init == Feature.luminance);
    assert(Provenance.init.identity.length == 0 && Source.init.read is null);
    auto description = Feature.gradient.describeFeature();
    assert(description.channels[0].unit == FeatureUnit.sourcePerPixel);
    auto plan = [Feature.gradient,Feature.gradient].resolveFeaturePlan();
    size_t gradientCount;
    foreach (f; plan) if (f == Feature.gradient) ++gradientCount;
    assert(gradientCount == 1);
    bool rejected;
    try { auto unused = describeFeature(cast(Feature)int.max); }
    catch (Exception) { rejected = true; }
    assert(rejected);

    Source source;
    source.width = source.height = 2;
    source.identity = "coverage-only"; source.revision = "r1";
    source.grid = "pixels"; source.band = "height"; source.unit = "m";
    source.read = (Region2D r, scope Sample[] values) @safe {
        foreach (i, ref sample; values)
        {
            const x = r.x+i%r.width, y = r.y+i/r.width;
            sample = Sample(5+x+10*y,[0,0,0],x != 1 || y != 0);
        }
    };
    Engine engine;
    Value[] copied;
    Provenance provenance;
    engine.runFeatureView(source,Region2D(0,0,2,2),[Feature.luminance],2,
        (Region2D tile,scope const(Value)[] values,Provenance origin) @safe {
            assert(tile == Region2D(0,0,2,2));
            copied = values.dup; // Retain a copy; never retain the callback borrow.
            provenance = origin;
        });
    assert(copied.length == 4 && copied[0].valid && !copied[1].valid);
    assert(copied[0].channels[0] == 5 && copied[3].channels[0] == 16);
    assert(provenance.identity == source.identity && provenance.revision == "r1");
    assert(provenance.unit == "m" && provenance.extent == Region2D(0,0,2,2));

    engine.reservePlanar();
    float[] compact;
    ubyte[] valid;
    engine.runPlanar(source,Region2D(0,0,2,2),Feature.luminance,2,
        (Region2D tile,scope const FeaturePlanes32 planes,Provenance origin) @safe {
            assert(planes.width == 2 && planes.height == 2);
            compact = planes.channels[0].dup;
            valid = planes.validity.dup;
        });
    assert(compact.length == 4 && compact[0] == 5 && compact[3] == 16);
    assert(valid[0] == 1 && valid[1] == 0);
    source.read = null;
    assert(copied[3].channels[0] == 16 && compact[3] == 16);
}

void workerBorrowAndFailure() @safe
{
    auto owner = fixture();
    auto view = owner.view;
    Float32FeatureWorker worker;
    worker.prepare(Feature.luminance,2,2);
    assert(worker.halo == 0 && worker.scratchBytes != 0);
    FeaturePlanes32 result;
    assert(result.width == 0 && result.validity.length == 0);
    assert(withPlane(view,0,(scope ref const RasterPlaneWindow!float input) @safe nothrow @nogc {
        auto status = worker.tryEvaluate(input,Region2D(0,0,2,2),result);
        assert(status.hasValue && result.validity[0] == 1);
        assert(result.channels[0][0] == 3 && result.channels[0][3] == 9);
        auto previous = result;
        auto failed = worker.tryEvaluate(input,Region2D(0,0,3,2),result);
        assert(failed.hasError && result.width == 0 && result.validity.length == 0);
        assert(previous.channels[0][0] == 3 && previous.validity[0] == 1);
    }));
}

void main() @safe
{
    coreAndPlanning();
    workerBorrowAndFailure();
    writeln("PASS #220 public core/planning/entry-point/worker supplement; frontend=",__VERSION__);
}
