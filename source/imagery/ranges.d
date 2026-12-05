/++
Traverse one image channel with Phobos algorithms while preserving its pixel
coordinates. Use `withImageSamples`, `withImageRows` or `withImageTiles` for a
synchronous borrow. Use the `tryRetainImage*` factories when iteration must
outlive the original lease variable. Import this module directly.

Samples are raw numeric values, not inferred RGB pixels. No color transfer,
alpha association or validity policy is applied. Traverse an explicit validity
plane separately when needed. These read-only adapters do not allocate or copy
pixel buffers. They use raster-d's checked accessors; spatial kernels should
continue to use prepared plane windows for throughput.

The example on `tryRetainImageSamples` shows UFCS borrowing for all three
traversals and retaining them beyond the original lease. The example on
`tryCopyImageSamples` combines Phobos map/filter with explicit output storage.
+/
module imagery.ranges;

import imagery.result : Result;
import std.algorithm.comparison : min;
import raster : RasterLease, RasterView, Region2D;

/// Choose callback-scoped borrowing or independently retained raster ownership.
enum ImageRangeLifetime : ubyte
{
    /// Valid only during the factory's synchronous callback.
    borrowed,
    /// Keeps the existing backing alive; copies retain it without copying pixels.
    retained
}

/// Why an image traversal could not be constructed. These are errors, not statuses.
enum ImageRangeError : ubyte
{
    /// The source has no usable planes or dimensions.
    invalidSource,
    /// The requested channel does not exist.
    invalidPlane,
    /// The ROI is outside the view or its sample count is unrepresentable.
    invalidRegion,
    /// A tile axis is zero.
    invalidTileShape,
    /// The synchronous callback is null.
    invalidConsumer,
    /// The caller's destination cannot hold the remaining input samples.
    bufferTooSmall
}

private enum supported(T) = is(T == ubyte) || is(T == ushort) ||
    is(T == float) || is(T == double);

private bool missingConsumer(C)(scope C consume) @safe
{
    static if (__traits(compiles, consume is null)) return consume is null;
    else return false;
}

private ImageRangeError validate(T)(scope RasterView!T source, size_t channel,
    Region2D roi, out bool ok) @safe nothrow @nogc
{
    if (!source.planeCount || !source.width || !source.height)
        return ImageRangeError.invalidSource;
    if (channel >= source.planeCount) return ImageRangeError.invalidPlane;
    if (roi.x > source.width || roi.y > source.height ||
        roi.width > source.width - roi.x || roi.height > source.height - roi.y ||
        (roi.height && roi.width > size_t.max / roi.height))
        return ImageRangeError.invalidRegion;
    ok = true;
    return ImageRangeError.init; // ignored on success
}

/++
Read a channel in row-major logical order, independently of physical strides.
This is a sized random-access range of value copies. `.init` is empty.
`save`, slices and ordinary copies have independent cursors. The original ROI
and channel remain available after iteration; `coordinates` locates an element
of the current slice in source-view-relative pixels.

Borrowed instances expire when the factory callback returns. Retained instances
share the complete existing raster-d backing, with its non-atomic ownership rules.
A small ROI can therefore retain the whole backing. They
do not grant exclusive access or freeze pixels against other writable aliases.
Keep the backing alive and stable while traversing it. Elements are never writable refs.

Params:
 T = Raw sample type: ubyte, ushort, float or double.
 lifetime = Whether this range borrows or retains its backing.
+/
struct ImageSamples(T, ImageRangeLifetime lifetime = ImageRangeLifetime.borrowed)
if (supported!T && (lifetime == ImageRangeLifetime.borrowed || lifetime == ImageRangeLifetime.retained))
{
private:
    static if (lifetime == ImageRangeLifetime.retained)
        RasterLease!T owner;
    else
        RasterView!T source;
    Region2D area;
    size_t plane;
    size_t first;
    size_t last;

    T sample(size_t index) @safe nothrow @nogc
    {
        const x = area.x + index % area.width;
        const y = area.y + index / area.width;
        T value;
        static if (lifetime == ImageRangeLifetime.retained)
        {
            scope auto view = owner.view();
            const ok = view.trySample(plane, x, y, value);
            assert(ok, "retained image range invariant");
        }
        else
        {
            const ok = source.trySample(plane, x, y, value);
            assert(ok, "borrowed image range invariant");
        }
        return value;
    }

public:
    /++ Inspect whether the traversal is exhausted.
     Returns:
     True when no elements remain; true for the default range.
    +/
    @property bool empty() const @safe pure nothrow @nogc { return first == last; }
    /++ Count the remaining traversal elements.
     Returns:
     Number of samples, rows or tiles remaining in the current slice.
    +/
    @property size_t length() const @safe pure nothrow @nogc { return last - first; }
    /++ Locate the original traversal rectangle.
     Returns:
     Source-view-relative ROI, preserved by iteration and slicing.
    +/
    @property Region2D region() const @safe pure nothrow @nogc { return area; }
    /++ Identify the channel being traversed.
     Returns:
     Zero-based raw source-plane number.
    +/
    @property size_t channel() const @safe pure nothrow @nogc { return plane; }
    /++ Read the first remaining element. Requires a nonempty range.
     Returns:
     A value copy or rectangular sample range with the same lifetime policy.
    +/
    @property T front() @safe nothrow @nogc { assert(!empty); return sample(first); }
    /++ Read the last remaining element. Requires a nonempty range.
     Returns:
     A value copy or rectangular sample range with the same lifetime policy.
    +/
    @property T back() @safe nothrow @nogc { assert(!empty); return sample(last - 1); }
    /// Advance the front cursor. Requires a nonempty range.
    void popFront() @safe nothrow @nogc { assert(!empty); ++first; }
    /// Advance the back cursor. Requires a nonempty range.
    void popBack() @safe nothrow @nogc { assert(!empty); --last; }
    /++ Read a remaining element by index. Requires index less than length.
     Params:
      index = Offset from the current front, in samples.
     Returns: A value copy in the source numeric domain.
    +/
    T opIndex(size_t index) @safe nothrow @nogc
    { assert(index < length); return sample(first + index); }

    static if (lifetime == ImageRangeLifetime.borrowed)
    {
        /++ Save an independent traversal cursor.
         Returns:
         A copy preserving the borrow or retaining the same backing, without pixel copies.
        +/
        @property ImageSamples save() return scope @safe nothrow @nogc { return this; }
        /++ Slice this traversal without changing its original ROI metadata.
         Params:
          begin = First included offset from the current front.
          end = First excluded offset, at most length; begin must not exceed end.
         Returns: A cursor sharing the same callback borrow.
        +/
        ImageSamples opSlice(size_t begin, size_t end) return scope @safe nothrow @nogc
        {
            assert(begin <= end && end <= length);
            auto result = this;
            result.first = first + begin;
            result.last = first + end;
            return result;
        }
    }
    else
    {
        /++ Save an independent traversal cursor.
         Returns:
         A copy preserving the borrow or retaining the same backing, without pixel copies.
        +/
        @property ImageSamples save() @safe nothrow @nogc { return this; }
        /++ Slice this traversal and independently retain the backing.
         Params:
          begin = First included offset from the current front.
          end = First excluded offset, at most length; begin must not exceed end.
         Returns: An independently positioned retained range, without pixel copies.
        +/
        ImageSamples opSlice(size_t begin, size_t end) @safe nothrow @nogc
        {
            assert(begin <= end && end <= length);
            auto result = this;
            result.first = first + begin;
            result.last = first + end;
            return result;
        }
    }
    /++ Support the end position in a range slice.
     Returns:
     The current length, used for `$`.
    +/
    size_t opDollar() const @safe pure nothrow @nogc { return length; }
    /++ Locate a remaining element in source-view-relative pixel coordinates.
     Params:
      index = Offset from the current front, less than length.
     Returns: The [x, y] coordinate; not a CRS or global image coordinate.
    +/
    size_t[2] coordinates(size_t index) const @safe pure nothrow @nogc
    {
        assert(index < length);
        const offset = first + index;
        return [area.x + offset % area.width, area.y + offset / area.width];
    }
}

/// Inspect range categories without creating or retaining a raster.
@safe unittest
{
    import std.range.primitives : isRandomAccessRange, hasLength;
    static assert(isRandomAccessRange!(ImageSamples!float));
    static assert(hasLength!(ImageSamples!float));
    ImageSamples!float samples;
    assert(samples.empty && samples.length == 0);
    assert(samples.save[0 .. $].empty);
    static assert(!__traits(compiles, samples.front = 1.0f));
}

/++
Visit a channel's samples during this synchronous call. The consumer may use
Phobos algorithms or explicitly materialize a snapshot; it must not retain the
range. Empty contained ROIs yield empty ranges and still invoke the consumer.

Params:
 T = Supported numeric sample type, inferred from source.
 Consumer = Callable accepting a scoped ImageSamples!T value.
 source = Borrowed read-only view; keep its backing alive and stable during the callback.
 channel = Zero-based plane number; no channel role is inferred.
 roi = Contained rectangle relative to source, in pixels.
 consume = Synchronous void callback, called once after validation succeeds.

Returns: Success, or ImageRangeError before the callback is called.
Throws: Exceptions from consume propagate. No backing pixels are changed here.
+/
Result!(void, ImageRangeError) withImageSamples(T, Consumer)(scope RasterView!T source,
    size_t channel, Region2D roi, scope Consumer consume) @safe
if (supported!T && is(typeof(consume(ImageSamples!T.init)) == void))
{
    alias R = Result!(void, ImageRangeError);
    if (missingConsumer(consume)) return R.failure(ImageRangeError.invalidConsumer);
    bool ok;
    const error = validate(source, channel, roi, ok);
    if (!ok) return R.failure(error);
    scope ImageSamples!T samples;
    samples.source = source;
    samples.area = roi;
    samples.plane = channel;
    samples.last = roi.width * roi.height;
    consume(samples);
    return R.success();
}

/// An invalid source reports its reason without visiting the consumer.
@safe unittest
{
    bool called;
    const status = RasterView!ubyte.init.withImageSamples(0, Region2D(0, 0, 1, 1),
        (scope ImageSamples!ubyte samples) { called = true; });
    assert(status.hasError && status.error() == ImageRangeError.invalidSource);
    assert(!called);
}

/++
Retain an existing raster backing for independently traversable samples.
Copies of the output keep that backing alive without copying pixels. The
factory allocates nothing. On failure the previous output is unchanged.

Params:
 T = Supported numeric sample type, inferred from source.
 source = Lease copied into the completed range; ownership remains non-atomic.
 channel = Zero-based channel number.
 roi = Contained source-view-relative rectangle, including empty rectangles.
 output = Range replaced on success; its previous value survives failure.

Returns: Success, or ImageRangeError for an invalid source, channel or ROI.
+/
Result!(void, ImageRangeError) tryRetainImageSamples(T)(RasterLease!T source,
    size_t channel, Region2D roi, ref ImageSamples!(T, ImageRangeLifetime.retained) output)
@safe nothrow @nogc if (supported!T)
{
    alias R = Result!(void, ImageRangeError);
    bool ok;
    scope auto view = source.view();
    const error = validate(view, channel, roi, ok);
    if (!ok) return R.failure(error);
    ImageSamples!(T, ImageRangeLifetime.retained) candidate;
    candidate.owner = source;
    candidate.area = roi;
    candidate.plane = channel;
    candidate.last = roi.width * roi.height;
    output = candidate;
    return R.success();
}

/// Borrow samples, rows and tiles with UFCS, then retain traversal beyond the original owner.
@system unittest
{
    import core.stdc.stdlib : malloc;
    import raster : OwnedByteResource, PlaneByteLayout,
        tryAdoptMallocResource, tryImportOwnedRaster;
    import std.algorithm : fold;

    // Create a three-sample caller-owned raster for the example.
    auto memory = cast(float*)malloc(3 * float.sizeof);
    assert(memory !is null);
    memory[0 .. 3] = [1.0f, 2.0f, 3.0f];
    OwnedByteResource backing;
    assert(tryAdoptMallocResource(memory, 3 * float.sizeof, backing));
    PlaneByteLayout[1] layout = [PlaneByteLayout(0, 3 * float.sizeof, float.sizeof)];
    RasterLease!float image;
    const roi = Region2D(0, 0, 3, 1);
    assert(tryImportOwnedRaster!float(backing, layout[], roi, image).ok);
    backing = OwnedByteResource.init; // image now owns the fixture's only lease

    {
        scope auto view = image.view();
        const samples = view.withImageSamples(0, roi,
            (scope ImageSamples!float values) { assert(values.fold!"a+b"(0.0f) == 6); });
        assert(samples.hasValue);
        const rows = view.withImageRows(0, roi,
            (scope ImageRows!float values) { assert(values.length == 1 && values.front.length == 3); });
        assert(rows.hasValue);
        const tiles = view.withImageTiles(0, roi, 2, 1,
            (scope ImageTiles!float values) { assert(values.length == 2 && values.back.length == 1); });
        assert(tiles.hasValue); // no borrowed value escapes these callbacks
    }

    ImageSamples!(float, ImageRangeLifetime.retained) output;
    ImageRows!(float, ImageRangeLifetime.retained) rows;
    ImageTiles!(float, ImageRangeLifetime.retained) tiles;
    assert(output.empty);
    const keptSamples = image.tryRetainImageSamples(0, roi, output);
    const keptRows = image.tryRetainImageRows(0, roi, rows);
    const keptTiles = image.tryRetainImageTiles(0, roi, 2, 1, tiles);
    assert(keptSamples.hasValue && keptRows.hasValue && keptTiles.hasValue);
    image = RasterLease!float.init;
    assert(output.save.fold!"a+b"(0.0f) == 6);
    assert(rows.front[1] == 2 && tiles.back.front == 3);

    const failed = RasterLease!float.init.tryRetainImageSamples(0, roi, output);
    assert(failed.hasError && output.length == 3); // failed setup preserves output
}

/++
Read successive rows of one channel, from top to bottom.
Each element is an ImageSamples range with its own source-view-relative ROI.
Edge tiles are clipped to the original ROI. No pixels are copied. This is a
sized random-access range. The default is empty; copies and slices have
independent cursors and preserve their borrow or retention policy.

Params:
 T = Raw numeric sample type, with the same choices as ImageSamples.
 lifetime = Callback-scoped borrowing or retained raster ownership.
+/
struct ImageRows(T, ImageRangeLifetime lifetime = ImageRangeLifetime.borrowed)
if (supported!T && (lifetime == ImageRangeLifetime.borrowed || lifetime == ImageRangeLifetime.retained))
{
private:
    ImageSamples!(T, lifetime) samples;
    size_t first;
    size_t last;

public:
    /++ Inspect whether the traversal is exhausted.
     Returns:
     True when no elements remain; true for the default range.
    +/
    @property bool empty() const @safe pure nothrow @nogc { return first == last; }
    /++ Count the remaining traversal elements.
     Returns:
     Number of samples, rows or tiles remaining in the current slice.
    +/
    @property size_t length() const @safe pure nothrow @nogc { return last - first; }
    /++ Locate the original traversal rectangle.
     Returns:
     Source-view-relative ROI, preserved by iteration and slicing.
    +/
    @property Region2D region() const @safe pure nothrow @nogc { return samples.area; }
    /++ Identify the channel being traversed.
     Returns:
     Zero-based raw source-plane number.
    +/
    @property size_t channel() const @safe pure nothrow @nogc { return samples.plane; }
    /// Advance the front cursor. Requires a nonempty range.
    void popFront() @safe nothrow @nogc { assert(!empty); ++first; }
    /// Advance the back cursor. Requires a nonempty range.
    void popBack() @safe nothrow @nogc { assert(!empty); --last; }
    /++ Support the end position in a range slice.
     Returns:
     The current length, used for `$`.
    +/
    size_t opDollar() const @safe pure nothrow @nogc { return length; }
    static if (lifetime == ImageRangeLifetime.borrowed)
    {
        /++ Read the first remaining element. Requires a nonempty range.
         Returns:
         A value copy or rectangular sample range with the same lifetime policy.
        +/
        @property ImageSamples!(T, lifetime) front() return scope @safe nothrow @nogc
        { return this[0]; }
        /++ Read the last remaining element. Requires a nonempty range.
         Returns:
         A value copy or rectangular sample range with the same lifetime policy.
        +/
        @property ImageSamples!(T, lifetime) back() return scope @safe nothrow @nogc
        { return this[length - 1]; }
        /++ Save an independent traversal cursor.
         Returns:
         A copy preserving the borrow or retaining the same backing, without pixel copies.
        +/
        @property ImageRows save() return scope @safe nothrow @nogc { return this; }
        /++ Read a row or tile by offset from the current front.
         Params:
      index = Element offset, less than length.
         Returns: An independently positioned ImageSamples range for that rectangle.
        +/
        ImageSamples!(T, lifetime) opIndex(size_t index) return scope @safe nothrow @nogc
        {
        assert(index < length);
        const absolute = first + index;
        auto result = samples;
        result.area = Region2D(samples.area.x, samples.area.y + absolute,
            samples.area.width, 1);
        result.first = 0;
        result.last = result.area.width * result.area.height;
        return result;
        }
        /++ Slice this traversal without changing its original ROI metadata.
         Params:
          begin = First included element offset from the current front.
          end = First excluded offset, at most length; begin must not exceed end.
         Returns: An independent cursor with the same lifetime capability.
        +/
        ImageRows opSlice(size_t begin, size_t end) return scope @safe nothrow @nogc
        {
            assert(begin <= end && end <= length);
            auto result = this;
            result.first = first + begin;
            result.last = first + end;
            return result;
        }
    }
    else
    {
        /++ Read the first remaining element. Requires a nonempty range.
         Returns:
         A value copy or rectangular sample range with the same lifetime policy.
        +/
        @property ImageSamples!(T, lifetime) front() @safe nothrow @nogc
        { return this[0]; }
        /++ Read the last remaining element. Requires a nonempty range.
         Returns:
         A value copy or rectangular sample range with the same lifetime policy.
        +/
        @property ImageSamples!(T, lifetime) back() @safe nothrow @nogc
        { return this[length - 1]; }
        /++ Save an independent traversal cursor.
         Returns:
         A copy preserving the borrow or retaining the same backing, without pixel copies.
        +/
        @property ImageRows save() @safe nothrow @nogc { return this; }
        /++ Read a row or tile by offset from the current front.
         Params:
      index = Element offset, less than length.
         Returns: An independently positioned ImageSamples range for that rectangle.
        +/
        ImageSamples!(T, lifetime) opIndex(size_t index) @safe nothrow @nogc
        {
        assert(index < length);
        const absolute = first + index;
        auto result = samples;
        result.area = Region2D(samples.area.x, samples.area.y + absolute,
            samples.area.width, 1);
        result.first = 0;
        result.last = result.area.width * result.area.height;
        return result;
        }
        /++ Slice this traversal without changing its original ROI metadata.
         Params:
          begin = First included element offset from the current front.
          end = First excluded offset, at most length; begin must not exceed end.
         Returns: An independent cursor with the same lifetime capability.
        +/
        ImageRows opSlice(size_t begin, size_t end) @safe nothrow @nogc
        {
            assert(begin <= end && end <= length);
            auto result = this;
            result.first = first + begin;
            result.last = first + end;
            return result;
        }
    }
}

/// Default traversals are empty and advertise the checked Phobos categories.
@safe unittest
{
    import std.range.primitives : isRandomAccessRange;
    static assert(isRandomAccessRange!(ImageRows!float));
    static assert(isRandomAccessRange!(ImageRows!(float, ImageRangeLifetime.retained)));
    ImageRows!float rows;
    assert(rows.empty && rows.save[0 .. $].empty);
}

/++
Visit rows of one channel during this synchronous call.
No range or element may outlive the callback. Empty contained ROIs yield an
empty traversal and still invoke the consumer once.

Params:
 T = Supported numeric sample type, inferred from source.
 Consumer = Callable accepting a scoped ImageRows!T value.
 source = Borrowed read-only view; keep its backing alive and stable during the callback.
 channel = Zero-based raw plane number.
 roi = Contained rectangle relative to source, in pixels.
 consume = Synchronous void callback invoked only after validation.

Returns: Success, or ImageRangeError before any callback invocation.
Throws: Exceptions from consume propagate. No backing pixels are changed here.
+/
Result!(void, ImageRangeError) withImageRows(T, Consumer)(scope RasterView!T source,
    size_t channel, Region2D roi, scope Consumer consume) @safe
if (supported!T && is(typeof(consume(ImageRows!T.init)) == void))
{
    alias R = Result!(void, ImageRangeError);
    if (missingConsumer(consume)) return R.failure(ImageRangeError.invalidConsumer);
    bool ok;
    const error = validate(source, channel, roi, ok);
    if (!ok) return R.failure(error);
    scope ImageRows!T blocks;
    blocks.samples.source = source;
    blocks.samples.area = roi;
    blocks.samples.plane = channel;
    blocks.samples.last = roi.width * roi.height;
    blocks.last = roi.empty ? 0 : roi.height;
    consume(blocks);
    return R.success();
}

/++
Retain an existing raster backing for independently traversable rows.
Copies and returned elements share that backing without copying pixels.
The factory allocates nothing and preserves output on failure.

Params:
 T = Supported numeric sample type, inferred from source.
 source = Lease copied into the completed traversal; ownership is non-atomic.
 channel = Zero-based raw plane number.
 roi = Contained source-view-relative rectangle, including empty rectangles.
 output = Traversal replaced on success; unchanged on failure.

Returns: Success, or ImageRangeError for an invalid source, channel, ROI.
+/
Result!(void, ImageRangeError) tryRetainImageRows(T)(RasterLease!T source,
    size_t channel, Region2D roi, ref ImageRows!(T, ImageRangeLifetime.retained) output)
@safe nothrow @nogc if (supported!T)
{
    alias R = Result!(void, ImageRangeError);
    ImageRows!(T, ImageRangeLifetime.retained) candidate;
    const status = tryRetainImageSamples(source, channel, roi, candidate.samples);
    if (status.hasError) return status;
    candidate.last = roi.empty ? 0 : roi.height;
    output = candidate;
    return R.success();
}

/++
Read successive rectangular tiles of one channel in row-major tile order.
Each element is an ImageSamples range with its own source-view-relative ROI.
Edge tiles are clipped to the original ROI. No pixels are copied. This is a
sized random-access range. The default is empty; copies and slices have
independent cursors and preserve their borrow or retention policy.

Params:
 T = Raw numeric sample type, with the same choices as ImageSamples.
 lifetime = Callback-scoped borrowing or retained raster ownership.
+/
struct ImageTiles(T, ImageRangeLifetime lifetime = ImageRangeLifetime.borrowed)
if (supported!T && (lifetime == ImageRangeLifetime.borrowed || lifetime == ImageRangeLifetime.retained))
{
private:
    ImageSamples!(T, lifetime) samples;
    size_t first;
    size_t last;
    size_t tileWidth;
    size_t tileHeight;
    size_t columns;

public:
    /++ Inspect whether the traversal is exhausted.
     Returns:
     True when no elements remain; true for the default range.
    +/
    @property bool empty() const @safe pure nothrow @nogc { return first == last; }
    /++ Count the remaining traversal elements.
     Returns:
     Number of samples, rows or tiles remaining in the current slice.
    +/
    @property size_t length() const @safe pure nothrow @nogc { return last - first; }
    /++ Locate the original traversal rectangle.
     Returns:
     Source-view-relative ROI, preserved by iteration and slicing.
    +/
    @property Region2D region() const @safe pure nothrow @nogc { return samples.area; }
    /++ Identify the channel being traversed.
     Returns:
     Zero-based raw source-plane number.
    +/
    @property size_t channel() const @safe pure nothrow @nogc { return samples.plane; }
    /// Advance the front cursor. Requires a nonempty range.
    void popFront() @safe nothrow @nogc { assert(!empty); ++first; }
    /// Advance the back cursor. Requires a nonempty range.
    void popBack() @safe nothrow @nogc { assert(!empty); --last; }
    /++ Support the end position in a range slice.
     Returns:
     The current length, used for `$`.
    +/
    size_t opDollar() const @safe pure nothrow @nogc { return length; }
    static if (lifetime == ImageRangeLifetime.borrowed)
    {
        /++ Read the first remaining element. Requires a nonempty range.
         Returns:
         A value copy or rectangular sample range with the same lifetime policy.
        +/
        @property ImageSamples!(T, lifetime) front() return scope @safe nothrow @nogc
        { return this[0]; }
        /++ Read the last remaining element. Requires a nonempty range.
         Returns:
         A value copy or rectangular sample range with the same lifetime policy.
        +/
        @property ImageSamples!(T, lifetime) back() return scope @safe nothrow @nogc
        { return this[length - 1]; }
        /++ Save an independent traversal cursor.
         Returns:
         A copy preserving the borrow or retaining the same backing, without pixel copies.
        +/
        @property ImageTiles save() return scope @safe nothrow @nogc { return this; }
        /++ Read a row or tile by offset from the current front.
         Params:
      index = Element offset, less than length.
         Returns: An independently positioned ImageSamples range for that rectangle.
        +/
        ImageSamples!(T, lifetime) opIndex(size_t index) return scope @safe nothrow @nogc
        {
        assert(index < length);
        const absolute = first + index;
        auto result = samples;
        const column = absolute % columns, row = absolute / columns;
        const x = column * tileWidth, y = row * tileHeight;
        result.area = Region2D(samples.area.x + x, samples.area.y + y,
            min(tileWidth, samples.area.width - x), min(tileHeight, samples.area.height - y));
        result.first = 0;
        result.last = result.area.width * result.area.height;
        return result;
        }
        /++ Slice this traversal without changing its original ROI metadata.
         Params:
          begin = First included element offset from the current front.
          end = First excluded offset, at most length; begin must not exceed end.
         Returns: An independent cursor with the same lifetime capability.
        +/
        ImageTiles opSlice(size_t begin, size_t end) return scope @safe nothrow @nogc
        {
            assert(begin <= end && end <= length);
            auto result = this;
            result.first = first + begin;
            result.last = first + end;
            return result;
        }
    }
    else
    {
        /++ Read the first remaining element. Requires a nonempty range.
         Returns:
         A value copy or rectangular sample range with the same lifetime policy.
        +/
        @property ImageSamples!(T, lifetime) front() @safe nothrow @nogc
        { return this[0]; }
        /++ Read the last remaining element. Requires a nonempty range.
         Returns:
         A value copy or rectangular sample range with the same lifetime policy.
        +/
        @property ImageSamples!(T, lifetime) back() @safe nothrow @nogc
        { return this[length - 1]; }
        /++ Save an independent traversal cursor.
         Returns:
         A copy preserving the borrow or retaining the same backing, without pixel copies.
        +/
        @property ImageTiles save() @safe nothrow @nogc { return this; }
        /++ Read a row or tile by offset from the current front.
         Params:
      index = Element offset, less than length.
         Returns: An independently positioned ImageSamples range for that rectangle.
        +/
        ImageSamples!(T, lifetime) opIndex(size_t index) @safe nothrow @nogc
        {
        assert(index < length);
        const absolute = first + index;
        auto result = samples;
        const column = absolute % columns, row = absolute / columns;
        const x = column * tileWidth, y = row * tileHeight;
        result.area = Region2D(samples.area.x + x, samples.area.y + y,
            min(tileWidth, samples.area.width - x), min(tileHeight, samples.area.height - y));
        result.first = 0;
        result.last = result.area.width * result.area.height;
        return result;
        }
        /++ Slice this traversal without changing its original ROI metadata.
         Params:
          begin = First included element offset from the current front.
          end = First excluded offset, at most length; begin must not exceed end.
         Returns: An independent cursor with the same lifetime capability.
        +/
        ImageTiles opSlice(size_t begin, size_t end) @safe nothrow @nogc
        {
            assert(begin <= end && end <= length);
            auto result = this;
            result.first = first + begin;
            result.last = first + end;
            return result;
        }
    }
}

/// Default traversals are empty and advertise the checked Phobos categories.
@safe unittest
{
    import std.range.primitives : isRandomAccessRange;
    static assert(isRandomAccessRange!(ImageTiles!float));
    static assert(isRandomAccessRange!(ImageTiles!(float, ImageRangeLifetime.retained)));
    ImageTiles!float rows;
    assert(rows.empty && rows.save[0 .. $].empty);
}

/++
Visit clipped rectangular tiles of one channel during this synchronous call.
No range or element may outlive the callback. Empty contained ROIs yield an
empty traversal and still invoke the consumer once.

Params:
 T = Supported numeric sample type, inferred from source.
 Consumer = Callable accepting a scoped ImageTiles!T value.
 source = Borrowed read-only view; keep its backing alive and stable during the callback.
 channel = Zero-based raw plane number.
 roi = Contained rectangle relative to source, in pixels.
 tileWidth = Positive tile width, in pixels.
 tileHeight = Positive tile height, in pixels.
 consume = Synchronous void callback invoked only after validation.

Returns: Success, or ImageRangeError before any callback invocation.
Throws: Exceptions from consume propagate. No backing pixels are changed here.
+/
Result!(void, ImageRangeError) withImageTiles(T, Consumer)(scope RasterView!T source,
    size_t channel, Region2D roi, size_t tileWidth, size_t tileHeight, scope Consumer consume) @safe
if (supported!T && is(typeof(consume(ImageTiles!T.init)) == void))
{
    alias R = Result!(void, ImageRangeError);
    if (missingConsumer(consume)) return R.failure(ImageRangeError.invalidConsumer);
    bool ok;
    const error = validate(source, channel, roi, ok);
    if (!ok) return R.failure(error);
    if (!tileWidth || !tileHeight) return R.failure(ImageRangeError.invalidTileShape);
    scope ImageTiles!T blocks;
    blocks.samples.source = source;
    blocks.samples.area = roi;
    blocks.samples.plane = channel;
    blocks.samples.last = roi.width * roi.height;
    blocks.tileWidth = tileWidth;
    blocks.tileHeight = tileHeight;
    blocks.columns = roi.empty ? 0 : 1 + (roi.width - 1) / tileWidth;
    blocks.last = roi.empty ? 0 : blocks.columns * (1 + (roi.height - 1) / tileHeight);
    consume(blocks);
    return R.success();
}

/++
Retain an existing raster backing for independently traversable tiles.
Copies and returned elements share that backing without copying pixels.
The factory allocates nothing and preserves output on failure.

Params:
 T = Supported numeric sample type, inferred from source.
 source = Lease copied into the completed traversal; ownership is non-atomic.
 channel = Zero-based raw plane number.
 roi = Contained source-view-relative rectangle, including empty rectangles.
 tileWidth = Positive tile width, in pixels.
 tileHeight = Positive tile height, in pixels.
 output = Traversal replaced on success; unchanged on failure.

Returns: Success, or ImageRangeError for an invalid source, channel, ROI or tile shape.
+/
Result!(void, ImageRangeError) tryRetainImageTiles(T)(RasterLease!T source,
    size_t channel, Region2D roi, size_t tileWidth, size_t tileHeight,
    ref ImageTiles!(T, ImageRangeLifetime.retained) output)
@safe nothrow @nogc if (supported!T)
{
    alias R = Result!(void, ImageRangeError);
    ImageTiles!(T, ImageRangeLifetime.retained) candidate;
    const status = tryRetainImageSamples(source, channel, roi, candidate.samples);
    if (status.hasError) return status;
    if (!tileWidth || !tileHeight) return R.failure(ImageRangeError.invalidTileShape);
    candidate.tileWidth = tileWidth;
    candidate.tileHeight = tileHeight;
    candidate.columns = roi.empty ? 0 : 1 + (roi.width - 1) / tileWidth;
    candidate.last = roi.empty ? 0 : candidate.columns * (1 + (roi.height - 1) / tileHeight);
    output = candidate;
    return R.success();
}

/++
Copy a finite sample range into caller-owned dense storage. Use a Phobos map or
filter before this call for pointwise processing without an intermediate array.
No numeric conversion, validity inference or image resampling is performed.
The input and destination must not overlap in a way that overwrites unread input.

When input length is known, insufficient capacity fails before writing. Otherwise
the operation writes a prefix and stops at destination capacity; bufferTooSmall
then leaves that prefix written. Remaining destination elements are unchanged.
Traversal is bounded by the destination capacity even for a range whose actual
termination cannot be known beforehand. Statically infinite ranges are rejected.

Params:
 R = Finite InputRange whose element type matches T after removing qualifiers.
 T = Raw numeric destination type: ubyte, ushort, float or double.
 input = Range cursor copied for traversal; single-pass sources may share state.
 destination = Writable sample capacity; only the copied prefix is changed.

Returns: Number of copied samples, or ImageRangeError.bufferTooSmall.
Throws: Exceptions from input traversal propagate after any completed prefix.
+/
Result!(size_t, ImageRangeError) tryCopyImageSamples(R, T)(R input,
    scope T[] destination) @safe
if (supported!T && std.range.primitives.isInputRange!R &&
    !std.range.primitives.isInfinite!R &&
    is(std.traits.Unqual!(std.range.primitives.ElementType!R) == T))
{
    alias Out = Result!(size_t, ImageRangeError);
    static if (std.range.primitives.hasLength!R)
        if (input.length > destination.length)
            return Out.failure(ImageRangeError.bufferTooSmall);
    size_t written;
    for (; !input.empty; input.popFront())
    {
        if (written == destination.length)
            return Out.failure(ImageRangeError.bufferTooSmall);
        destination[written++] = input.front;
    }
    return Out.success(written);
}

/// A lazy pointwise range can feed a fixed destination without allocating pixels.
@safe unittest
{
    import std.algorithm : map, filter;
    import std.range : iota;
    float[4] destination;
    auto values = iota(0, 4).map!(i => cast(float)(i * 2));
    const copied = values.tryCopyImageSamples(destination[]);
    assert(copied.hasValue && copied.value() == 4);
    assert(destination[] == [0, 2, 4, 6]);
    auto selected = values.filter!(v => v > 1);
    float[1] shortOutput;
    assert(selected.tryCopyImageSamples(shortOutput[]).hasError);
    assert(shortOutput[0] == 2); // unknown-length filter: the written prefix remains
}

private import std.range.primitives;
private import std.traits;
