# Use UFCS and image ranges

This guide describes additions on `develop` after v0.5.0. Use a checkout that
contains `imagery.ranges`; the published v0.5.0 tag does not contain that module.
See the [calling-form matrix](../public-calling-forms.md) for existing APIs.

UFCS changes the spelling of a free-function call. For example,
`source.gaussianBlur(width, height, sigma, destination)` calls the same function
as `gaussianBlur(source, width, height, sigma, destination)`. Its return value
is a status; the image pixels are written to `destination`. Check that status
before running the next image operation.

Ranges support iteration. `graph.regions()`, `graph.edges()`, neighbor lists and
the channel arrays in `FeaturePlanes32` already work with Phobos algorithms.
The new adapters traverse an explicitly selected raw channel in source-view
pixel coordinates. They preserve logical row order across planar, interleaved
and signed-stride layouts. They do not infer RGB, alpha, color encoding or
sample validity. Use a separate validity range and `zip` when needed.

| Need | Use | Lifetime |
| --- | --- | --- |
| Inspect one channel | `view.withImageSamples(...)` | Callback only |
| Process rows | `view.withImageRows(...)` | Callback and all derived rows expire together |
| Process clipped rectangles | `view.withImageTiles(...)` | Callback and all derived tiles expire together |
| Keep a traversal independently | `owner.tryRetainImageSamples/Rows/Tiles(...)` | Copies retain the existing backing |
| Feed a lazy pointwise range to dense storage | `input.tryCopyImageSamples(destination)` | Destination belongs to caller |

All three traversal types are sized random-access ranges. Their `.init` is
empty. Copies, `save` and slices have independent positions. `region` remains
the original ROI of that range; `coordinates(i)` on a sample range gives the
source-view-relative coordinate of a remaining element. A row/tile element has
its own rectangular `region`. These are pixel coordinates, not global image
coordinates or a geographic reference system.

Traversal does not allocate or copy pixels. Retained traversal shares
raster-d's non-atomic ownership and grants no exclusivity: keep the pixels
alive and stable against other writers. A small retained ROI still keeps the complete
source backing alive. Read-only elements are values, not writable refs.
An invalid factory request leaves retained output unchanged and does not call
a borrowed consumer. Consumer exceptions propagate.

The complete program below creates a tiny raster only to demonstrate setup.
An application normally already has a raster-d lease from decoding or another
owned operation. The allocation helper is test/example setup, not another
imagery ownership mechanism.

```d
import imagery : gaussianBlur;
import imagery.ranges;
import raster : RasterLease, OwnedByteResource, PlaneByteLayout, Region2D,
    tryAdoptMallocResource, tryImportOwnedRaster;
import core.stdc.stdlib : malloc;
import std.algorithm : map, fold;
import std.array : array;
import std.range : iota;
import std.exception : enforce;

RasterLease!float exampleRaster() @trusted
{
    auto memory = cast(float*)malloc(4 * float.sizeof);
    enforce(memory !is null);
    memory[0 .. 4] = [0.0f, 0.25f, 0.5f, 1.0f];
    OwnedByteResource resource;
    enforce(tryAdoptMallocResource(memory, 4 * float.sizeof, resource));
    PlaneByteLayout[1] layout = [PlaneByteLayout(0, 2 * float.sizeof, float.sizeof)];
    RasterLease!float owner;
    enforce(tryImportOwnedRaster!float(resource, layout[], Region2D(0,0,2,2), owner).ok);
    return owner;
}

void main() @safe
{
    auto owner = exampleRaster();
    const roi = Region2D(0,0,2,2);
    {
        scope auto view = owner.view();
        double sum = 0;
        auto inspected = view.withImageSamples(0, roi,
            (scope ImageSamples!float samples) @safe {
                sum = samples.map!(v => cast(double)v).fold!"a+b"(0.0);
                auto snapshot = samples.map!(v => v * 2).array;
                assert(snapshot == [0, 0.5f, 1, 2]);
            });
        assert(inspected.hasValue && sum == 1.75);
        auto tiled = view.withImageTiles(0, roi, 1, 2,
            (scope ImageTiles!float tiles) @safe {
                assert(tiles.length == 2);
                auto right = tiles.back;
                assert(right.region == Region2D(1,0,1,2));
                assert(right.front == 0.25f && right.back == 1.0f);
            });
        assert(tiled.hasValue);
    }
    ImageSamples!(float, ImageRangeLifetime.retained) kept;
    auto retained = owner.tryRetainImageSamples(0, roi, kept);
    assert(retained.hasValue);
    owner = RasterLease!float.init;
    assert(kept.back == 1.0f); // the traversal retains the existing backing

    float[4] dense;
    auto pointwise = iota(0,4).map!(i => cast(float)i / 3);
    auto copied = pointwise.tryCopyImageSamples(dense[]);
    assert(copied.hasValue && copied.value() == 4);
    float[] blurred = new float[4];
    auto status = dense[].gaussianBlur(2,2,1.0f,blurred);
    assert(status.hasValue);
}
```

`tryCopyImageSamples` accepts finite input ranges of matching sample type.
Known insufficient length fails before writing. Unknown-length input, such as
a filtered range, may fill a prefix before `bufferTooSmall`; input exceptions
may also leave a prefix. It never writes beyond capacity or implicitly narrows
samples. Statically infinite ranges are rejected. The destination must not
overwrite unread input.

Image neighborhoods still require geometry and random access. Gaussian blur
does not accept an arbitrary single-pass range, and its status cannot be used
as the next filter's pixel input. Use dense slices, raster views or prepared
workers for those operations. Range traversal uses checked raster accessors;
it is a convenience boundary rather than a replacement for optimized plane
loops. The [composition decision](../adr/0029-image-ranges-and-composition.md)
compares those choices and records the measured costs.
