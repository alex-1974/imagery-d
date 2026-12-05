module app;

import imagery.ranges;
import raster : RasterLease, RasterView, OwnedByteResource, PlaneByteLayout,
    Region2D, tryAdoptMallocResource, tryImportOwnedRaster;
import core.memory : GC;
import core.stdc.stdlib : malloc;
import std.algorithm : map, filter, fold;
import std.array : array;
import std.exception : enforce;
import std.range : iota;
import std.range.primitives : isRandomAccessRange, isInputRange, isInfinite;
import std.stdio : writeln;
import std.meta : AliasSeq;

private T expected(T)(size_t channel, size_t x, size_t y) @safe pure nothrow @nogc
{ return cast(T)((channel * 47 + x * 3 + y * 11) % 211); }

private struct OnePassSamples
{
    float[] data;
    @property bool empty() const @safe { return data.length == 0; }
    @property float front() const @safe { return data[0]; }
    void popFront() @safe { data = data[1 .. $]; }
}
static assert(isInputRange!OnePassSamples);
static assert(!__traits(compiles, OnePassSamples.init.save));

// Test-only allocation boundary. All production traversal uses public raster APIs.
private RasterLease!T fixture(T)(size_t w, size_t h, bool interleaved,
    bool reverseX, bool reverseY) @trusted
{
    const step = interleaved ? 3 : 1;
    const row = w * step + 3;
    const plane = interleaved ? 0 : row * h + 5;
    const count = interleaved ? row * h : plane * 3;
    auto memory = cast(T*)malloc(count * T.sizeof);
    enforce(memory !is null);
    memory[0 .. count] = cast(T)0;
    PlaneByteLayout[3] layout;
    foreach (c; 0 .. 3)
    {
        const origin = (interleaved ? c : c * plane) +
            (reverseX ? (w - 1) * step : 0) + (reverseY ? (h - 1) * row : 0);
        const dx = (reverseX ? -cast(ptrdiff_t)step : cast(ptrdiff_t)step);
        const dy = (reverseY ? -cast(ptrdiff_t)row : cast(ptrdiff_t)row);
        layout[c] = PlaneByteLayout(origin * T.sizeof, dy * cast(ptrdiff_t)T.sizeof, dx * cast(ptrdiff_t)T.sizeof);
        foreach (y; 0 .. h) foreach (x; 0 .. w)
            memory[cast(ptrdiff_t)origin + cast(ptrdiff_t)x * dx + cast(ptrdiff_t)y * dy] = expected!T(c,x,y);
    }
    OwnedByteResource resource;
    enforce(tryAdoptMallocResource(memory, count * T.sizeof, resource));
    RasterLease!T owner;
    enforce(tryImportOwnedRaster!T(resource, layout[], Region2D(0,0,w,h), owner).ok);
    return owner;
}

private size_t check(T)() @safe
{
    size_t checked;
    foreach (interleaved; [false,true]) foreach (reverseX; [false,true]) foreach (reverseY; [false,true])
    {
        auto owner = fixture!T(8,5,interleaved,reverseX,reverseY);
        const roi = Region2D(1,1,6,3);
        foreach (channel; 0 .. 3)
        {
            scope auto view = owner.view();
            const before = GC.stats().allocatedInCurrentThread;
            auto status = view.withImageSamples(channel, roi,
                (scope ImageSamples!T samples) @safe nothrow @nogc {
                    assert(samples.region == roi && samples.channel == channel && samples.length == 18);
                    auto saved = samples.save;
                    samples.popFront(); samples.popBack();
                    assert(samples.length == 16 && saved.length == 18);
                    assert(saved[2 .. $-1].coordinates(0) == [3UL,1UL]);
                    assert(saved.back == expected!T(channel,6,3));
                    foreach (i; 0 .. saved.length)
                    {
                        assert(saved[i] == expected!T(channel,roi.x+i%roi.width,roi.y+i/roi.width));
                        assert(saved.coordinates(i) == [roi.x+i%roi.width,roi.y+i/roi.width]);
                        ++checked;
                    }
                    const sum = saved.map!(v=>cast(double)v).filter!(v=>v>=0).fold!"a+b"(0.0);
                    double reference;
                    reference = 0;
                    foreach (y; 1 .. 4) foreach (x; 1 .. 7) reference += expected!T(channel,x,y);
                    assert(sum == reference);
                });
            assert(status.hasValue);
            assert(GC.stats().allocatedInCurrentThread == before);

            assert(view.withImageRows(channel,roi,(scope ImageRows!T rows) @safe {
                assert(rows.length == 3 && rows.region == roi);
                auto tail = rows[1 .. $];
                assert(tail.front.region == Region2D(1,2,6,1));
                foreach (row; rows)
                    foreach (v; row) { assert(v >= 0); ++checked; }
            }).hasValue);
            assert(view.withImageTiles(channel,roi,4,2,(scope ImageTiles!T tiles) @safe {
                assert(tiles.length == 4);
                assert(tiles[0].region == Region2D(1,1,4,2));
                assert(tiles.back.region == Region2D(5,3,2,1));
                size_t covered;
                foreach (tile; tiles) foreach (i; 0 .. tile.length)
                {
                    const p = tile.coordinates(i);
                    assert(tile[i] == expected!T(channel,p[0],p[1]));
                    ++covered; ++checked;
                }
                assert(covered == 18);
            }).hasValue);

            bool roiOk;
            scope auto child = view.tryRoi(Region2D(1,1,6,3),roiOk);
            assert(roiOk);
            assert(child.withImageSamples(channel,Region2D(1,1,2,1),
                (scope ImageSamples!T samples) @safe {
                    assert(samples.front == expected!T(channel,2,2));
                    assert(samples.coordinates(0) == [1UL,1UL]);
                }).hasValue);
        }

        ImageSamples!(T,ImageRangeLifetime.retained) kept;
        ImageRows!(T,ImageRangeLifetime.retained) rows;
        ImageTiles!(T,ImageRangeLifetime.retained) tiles;
        const beforeRetain = GC.stats().allocatedInCurrentThread;
        assert(owner.tryRetainImageSamples(2,roi,kept).hasValue);
        assert(owner.tryRetainImageRows(2,roi,rows).hasValue);
        assert(owner.tryRetainImageTiles(2,roi,4,2,tiles).hasValue);
        auto independent = tiles.back;
        auto saved = kept.save[1 .. $-1];
        assert(GC.stats().allocatedInCurrentThread == beforeRetain);
        owner = RasterLease!T.init;
        tiles = typeof(tiles).init;
        rows.popFront(); kept.popBack();
        assert(independent.front == expected!T(2,5,3));
        assert(saved.front == expected!T(2,2,1) && saved.length == 16);
        assert(rows.front.front == expected!T(2,1,2));
        const preserved = kept.front;
        assert(tryRetainImageSamples(RasterLease!T.init,0,roi,kept).hasError);
        assert(kept.front == preserved);
        auto prior=kept.save;
        auto replacement=fixture!T(8,5,!interleaved,!reverseX,!reverseY);
        assert(replacement.tryRetainImageSamples(0,roi,kept).hasValue);
        replacement=RasterLease!T.init;
        assert(kept.front==expected!T(0,1,1) && prior.front==preserved);
    }
    return checked;
}

private void invalidAndCollect() @safe
{
    auto owner = fixture!float(3,2,false,false,false);
    scope auto view = owner.view();
    void delegate(scope ImageSamples!float) @safe missing;
    assert(view.withImageSamples(0,Region2D(0,0,1,1),missing).error()==ImageRangeError.invalidConsumer);
    size_t visits;
    auto visit = (scope ImageSamples!float values) @safe { ++visits; assert(values.empty); };
    assert(view.withImageSamples(0,Region2D(3,2,0,0),visit).hasValue && visits==1);
    assert(view.withImageSamples(3,Region2D(0,0,1,1),visit).error()==ImageRangeError.invalidPlane);
    assert(view.withImageSamples(0,Region2D(size_t.max,0,1,1),visit).error()==ImageRangeError.invalidRegion);
    assert(visits==1);
    assert(view.withImageRows(0,Region2D(3,2,0,0),
        (scope ImageRows!float rows) @safe { assert(rows.empty); }).hasValue);
    assert(view.withImageTiles(0,Region2D(0,0,3,2),size_t.max,size_t.max,
        (scope ImageTiles!float tiles) @safe {
            assert(tiles.length==1 && tiles.front.region==Region2D(0,0,3,2));
        }).hasValue);
    assert(view.withImageTiles(0,Region2D(0,0,3,2),0,1,
        (scope ImageTiles!float tiles) @safe { ++visits; }).error()==ImageRangeError.invalidTileShape);
    assert(visits==1);
    bool propagated;
    try { const status = view.withImageSamples(0,Region2D(0,0,1,1),(scope ImageSamples!float values) @safe {
        throw new Exception("range consumer control");
    }); } catch (Exception e) { propagated=true; }
    assert(propagated);

    float[4] output = 99;
    auto values = iota(0,4).map!(i=>cast(float)i);
    auto count = values.tryCopyImageSamples(output[]);
    assert(count.hasValue && count.value()==4 && output[]==[0,1,2,3]);
    float[1] shortOutput = 99;
    assert(values.tryCopyImageSamples(shortOutput[]).hasError && shortOutput[0]==99);
    assert(values.filter!(v=>v>0).tryCopyImageSamples(shortOutput[]).hasError && shortOutput[0]==1);
    auto onePass=OnePassSamples([1.0f,2.0f,3.0f]);
    output[]=99;
    auto onePassCount=onePass.tryCopyImageSamples(output[]);
    assert(onePassCount.hasValue && onePassCount.value()==3 && output[]==[1,2,3,99]);
    static assert(!__traits(compiles, values.tryCopyImageSamples((ubyte[4]).init[])));
    assert(view.withImageSamples(0,Region2D(0,0,3,2),(scope ImageSamples!float samples) @safe {
        auto snapshot=samples.map!(v=>v*2).array;
        assert(snapshot.length==6 && snapshot[1]==6);
    }).hasValue);

    // Raw ranges do not reinterpret nonfinite values as NoData, or lose -0.
    {
        bool writableOk;
        scope auto writable=owner.tryWritableView(writableOk);
        assert(writableOk);
        assert(writable.trySetSample(0,0,0,-0.0f));
        assert(writable.trySetSample(0,1,0,float.nan));
        assert(writable.trySetSample(0,2,0,float.infinity));
    }
    import std.math : signbit,isNaN;
    assert(view.withImageSamples(0,Region2D(0,0,3,1),
        (scope ImageSamples!float values) @safe {
            float[3] raw;
            assert(values.tryCopyImageSamples(raw[]).hasValue);
            assert(raw[0]==0 && signbit(raw[0]) && isNaN(raw[1]) && raw[2]==float.infinity);
        }).hasValue);
}

private void callingFormParity() @safe
{
    import imagery : gaussianBlur,dilate,ImageOpError,tryExposure,Exposure,
        tryLevelsOwned,Levels,tryRgbHistogram256;
    float[] source=[0,0.25f,0.5f,1],ordinary=new float[4],ufcs=new float[4];
    const a=gaussianBlur(source,2,2,1,ordinary);
    const b=source.gaussianBlur(2,2,1,ufcs);
    assert(a.hasValue && b.hasValue && ordinary==ufcs);
    ordinary[]=99;ufcs[]=99;
    const badA=gaussianBlur(source,3,2,1,ordinary);
    const badB=source.gaussianBlur(3,2,1,ufcs);
    assert(badA.error()==ImageOpError.invalidSize && badB.error()==badA.error());
    assert(ordinary==ufcs && ordinary[0]==99);
    ubyte[] mask=[1,0,0,0],outA=new ubyte[4],outB=new ubyte[4];
    assert(dilate(mask,2,2,1,outA).hasValue && mask.dilate(2,2,1,outB).hasValue && outA==outB);
    double scalarA,scalarB;
    assert(tryExposure(.25,Exposure(1),scalarA) && .25.tryExposure(Exposure(1),scalarB));
    assert(scalarA==scalarB);
    auto owner=fixture!ubyte(3,2,true,true,false);
    scope auto view=owner.view();const roi=Region2D(0,0,3,2);
    const ha=tryRgbHistogram256(view,roi),hb=view.tryRgbHistogram256(roi);
    assert(ha.hasValue && hb.hasValue);
    const firstHistogram=ha.value(),secondHistogram=hb.value();
    assert(firstHistogram.bins==secondHistogram.bins);
    bool[3] channels=[true,false,true];
    auto la=tryLevelsOwned(view,roi,channels[],Levels(0,1,1,0,1),72);
    auto lb=view.tryLevelsOwned(roi,channels[],Levels(0,1,1,0,1),72);
    assert(la.hasValue && lb.hasValue);
    auto first=la.value(),second=lb.value();
    foreach(c;0..3)foreach(y;0..2)foreach(x;0..3)
    {
        float va,vb;
        assert(first.view().trySample(c,x,y,va) && second.view().trySample(c,x,y,vb) && va==vb);
    }
}

void main(string[] args) @safe
{
    if(args.length==2 && args[1]=="--bench") {
        import bench : compositionEvidence,traversalEvidence;
        import std.json : JSONValue;
        auto report=compositionEvidence();
        report["range_adapter"]=traversalEvidence(fixture!float(512,512,true,true,false),512,512);
        writeln(report.toString());return;
    }
    bool assertionsActive;
    bool enableAssertions() @safe { assertionsActive=true; return true; }
    assert(enableAssertions());
    enforce(assertionsActive,"Use debug or optimized-checks for the functional range consumer");
    size_t count;
    static foreach (T; AliasSeq!(ubyte,ushort,float,double)) count += check!T();
    {
        auto owner=fixture!float(3,2,true,true,true);
        ImageRows!(float,ImageRangeLifetime.retained) rows;
        assert(owner.tryRetainImageRows(0,Region2D(0,0,3,2),rows).hasValue);
        auto collected=rows.array;
        owner=RasterLease!float.init;
        rows=typeof(rows).init;
        assert(collected.length==2 && collected[1].back==expected!float(0,2,1));
    }
    invalidAndCollect();
    callingFormParity();
    writeln("IMAGE_RANGES=PASS checks=",count," types=4 layouts=8; retained/borrowed; zero traversal/setup GC; lazy input");
}
