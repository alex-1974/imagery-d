import imagery : Levels, tryLevelsOwned, gaussianBlur, ImageOpResult;
import imagery.raster_ops;
import imagery.ranges;
import imagery.analysis.feature_components;
import imagery.analysis.region_graph;
import imagery.analysis.feature_regions : Engine, Source, Sample, Feature, Value, Provenance;
import imagery.matching.features;
import imagery.matching.pair;
import imagery.analysis.rgb_histogram;
import imagery.pyramid.overview_selection;
import raster : RasterLease, OwnedByteResource, PlaneByteLayout, Region2D,
    tryAdoptMallocResource, tryImportOwnedRaster;
import core.stdc.stdlib : malloc, free;
import std.algorithm : filter, map;
import std.math : abs;
import std.stdio : writeln;

// Test setup: twelve fresh floats, initialized within bounds; raster-d validates
// the reversed-x layout and takes the complete allocation. No pointer escapes.
RasterLease!float fixture() @trusted
{
    auto memory = cast(float*)malloc(12 * float.sizeof);
    assert(memory !is null);
    foreach(y; 0 .. 3) foreach(x; 0 .. 4) memory[y*4 + 3-x] = 10*y+x;
    OwnedByteResource resource;
    if (!tryAdoptMallocResource(memory, 12 * float.sizeof, resource))
    { free(memory); assert(false); }
    RasterLease!float result;
    auto layout = [PlaneByteLayout(3 * float.sizeof, 4 * float.sizeof, -cast(long)float.sizeof)];
    assert(tryImportOwnedRaster!float(resource, layout, Region2D(0,0,4,3), result).ok);
    return result;
}

void rasterAndRanges() @safe
{
    auto source = fixture();
    const roi = Region2D(1,1,2,2);
    ImageSamples!(float, ImageRangeLifetime.retained) kept;
    assert(source.tryRetainImageSamples(0, roi, kept).hasValue);
    auto middle = kept.save[1 .. 3];
    assert(middle.front == 12 && middle.back == 21);
    assert(middle.region == roi);
    assert(middle.coordinates(0) == [2,1] && middle.coordinates(1) == [1,2]);
    auto oldLength = kept.length;
    assert(source.tryRetainImageSamples(9, roi, kept).hasError && kept.length == oldLength);
    float[1] shortBuffer = [-1.0f];
    auto known = kept.tryCopyImageSamples(shortBuffer[]);
    assert(known.hasError && shortBuffer[0] == -1);
    auto unknown = kept.filter!(v => v > 0).tryCopyImageSamples(shortBuffer[]);
    assert(unknown.hasError && shortBuffer[0] == 11);
    bool[1] selected = [true];
    auto limits = ImageOperationLimits(4096, 4096);
    auto normalized = source.view().tryGaussianBlurOwned(roi, selected[], .5f,
        ImageSampleDomain.normalized, limits);
    assert(normalized.hasError);
    auto blurred = source.view().tryGaussianBlurOwned(roi, selected[], .5f,
        ImageSampleDomain.raw, limits);
    auto whole = source.view().tryGaussianBlurOwned(Region2D(0,0,4,3), selected[], .5f,
        ImageSampleDomain.raw, limits);
    assert(blurred.hasValue && whole.hasValue);
    auto blurOwner = blurred.value();
    auto fullOwner = whole.value();
    float a,b;
    assert(blurOwner.view().trySample(0,0,0,a) && fullOwner.view().trySample(0,1,1,b));
    assert(abs(a-b) < 1e-6f);
    auto nearest = source.view().tryResizeNearestOwned(Region2D(1,1,2,1),3,1,limits);
    assert(nearest.hasValue);
    auto resized = nearest.value();
    assert(resized.view().trySample(0,1,0,a) && a == 12);
    auto tone = source.view().tryLevelsOwned(roi,selected[],Levels(0,32,1,0,1),16);
    assert(tone.hasValue);
    auto toned = tone.value();
    source = RasterLease!float.init;
    assert(kept.front == 11 && kept.back == 22);
    assert(toned.view().trySample(0,0,0,a) && a == 11.0f/32);
    assert(blurOwner.view().trySample(0,0,0,a));
    ImageOpResult emptyStatus;
    assert(!emptyStatus.hasValue && !emptyStatus.hasError);
}

void componentsAndGraph() @safe
{
    const extent = Region2D(10,20,4,2);
    auto staging = new uint[8];
    uint[] published = [77u];
    uint commits, aborts;
    bool fail = true;
    ComponentReader pixels = (Region2D row, scope ComponentSample[] values) @safe {
        if(fail && row.y == 21) throw new Exception("reader failure");
        foreach(i, ref value; values)
        {
            value = ComponentSample.init;
            value.color = [1.0,0,0];
            value.state = row.x+i == 11 ? ComponentSample.State.excluded : ComponentSample.State.candidate;
        }
    };
    ComponentTransaction tx;
    tx.store.read = (Region2D row, scope uint[] values) @safe {
        auto start = (row.y-20)*4 + row.x-10;
        values[] = staging[start .. start+values.length];
    };
    tx.store.write = (Region2D row, scope const(uint)[] values) @safe {
        auto start = (row.y-20)*4 + row.x-10;
        staging[start .. start+values.length] = values[];
    };
    tx.commit = () @safe nothrow { published = staging; ++commits; };
    tx.abort = () @safe nothrow { ++aborts; };
    auto rejected = extent.tryLabelComponentsTransactional(pixels,tx,ComponentPolicy.init,16,2,componentScratchBytes(16));
    assert(rejected.hasError && rejected.error == ComponentError.callbackFailure);
    assert(commits == 0 && aborts == 1 && published == [77u]);
    fail = false;
    auto accepted = extent.tryLabelComponentsTransactional(pixels,tx,ComponentPolicy.init,16,2,componentScratchBytes(16));
    assert(accepted.hasValue && commits == 1 && aborts == 1);
    assert(published[0] != 0 && published[1] == 0 && published[2] == published[3]);
    RegionGraphRequest q;
    q.extent = extent;
    q.blockEdge = 2;
    q.maxRegions = 16;
    q.maxEdges = 16;
    q.maxWorkBytes = q.maxResultBytes = 1_000_000;
    q.provenance = RegionGraphProvenance(ComponentProvenance("probe","1","grid"),"mask","scalar","none","none");
    auto built = q.tryBuildRegionGraph(tx.store.read, pixels);
    assert(built.hasValue);
    auto graph = built.value();
    assert(graph.valid && graph.regions.length == 2 && graph.edges.length == 0);
    RegionDescriptor descriptor;
    assert(graph.tryRegion(published[0],descriptor));
    assert(descriptor.statistics.pixels == 2 && descriptor.statistics.bounds == Region2D(10,20,1,2));
    assert(descriptor.centroid == [.5,1.0]);
    staging[] = 0;
    assert(graph.regions.length == 2 && descriptor.statistics.pixels == 2);
}

void featuresAndMatching() @safe
{
    Source source;
    source.identity="probe"; source.revision="1"; source.grid="grid";
    source.band="value"; source.unit="relative"; source.width=4; source.height=3;
    source.read = (Region2D region, scope Sample[] values) @safe {
        foreach(i, ref v; values) v = Sample(2,[0,0,0],(region.x+i%region.width)!=1);
    };
    Engine engine;
    uint callbacks;
    engine.run(source,Region2D(0,0,4,3),Feature.luminance,2,
        (Region2D tile, scope const(Value)[] values, Provenance provenance) @safe {
            ++callbacks;
            foreach(i,v; values) assert(v.valid == (tile.x+i%tile.width != 1));
        });
    assert(callbacks == 4);
    LocalKeypoint[8] qp, op;
    float[8*128] descriptors = 0;
    foreach(i;0 .. 8)
    {
        double x = 5+(i%4)*10, y=5+(i/4)*30;
        qp[i]=LocalKeypoint(x,y,1,0,1);
        op[i]=LocalKeypoint(x+10,y+20,1,0,1);
        descriptors[i*128+i]=1;
    }
    LocalFeatures query, original;
    auto limits=MatchLimits(1_000_000,1_000_000,1000);
    assert(qp[].tryLocalFeaturesOwned(descriptors[],Region2D(0,0,40,40),"public-import-probe",limits,query).hasValue);
    assert(op[].tryLocalFeaturesOwned(descriptors[],Region2D(0,0,80,80),"public-import-probe",limits,original).hasValue);
    PairEvidence evidence;
    assert(query.tryMatchLocalFeatures(original,PairParameters.init,limits,evidence).hasValue);
    assert(evidence.outcome == PairOutcome.matched && evidence.inlierCount == 8);
    assert(abs(evidence.scale-1)<1e-12 && abs(evidence.translationX-10)<1e-12 && abs(evidence.translationY-20)<1e-12);
    limits.maxComparisons=1;
    auto rejected=query.tryMatchLocalFeatures(original,PairParameters.init,limits,evidence);
    assert(rejected.hasError && evidence.outcome == PairOutcome.matched && evidence.inlierCount == 8);
    RgbHistogram256 h;
    h.includedPixels=1;
    foreach(c;0 .. 3) h.bins[c][64]=1;
    auto matched=h.tryRgbHistogramMatchingLut(h);
    assert(matched.hasValue && matched.value()[0][123]==123);
    OverviewLevel[3] pyramid=[OverviewLevel(100,80),OverviewLevel(50,40),OverviewLevel(25,20)];
    auto chosen=pyramid[].trySelectOverviewLevel(40,30);
    assert(chosen.hasValue && chosen.value().index == 1);
}

void main() @safe
{
    rasterAndRanges();
    componentsAndGraph();
    featuresAndMatching();
    writeln("core consumer probes passed");
}
