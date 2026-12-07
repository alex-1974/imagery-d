/++
Copy raster regions into dense arrays for image processing. Use `tryReadPlane`
for one sample plane and `tryReadValidity` for a separate validity mask. Keep
the source owner alive while its raster view is borrowed.
+/
module imagery.analysis.raster_adapters;

import imagery.result : Result;
import raster : RasterView, Region2D;

/++
 Why a raster adapter could not copy samples.
+/
enum RasterAdapterError : ubyte {
    /++ Source shape, identity or sample descriptor is invalid. +/
    invalidSource,
    /++ The requested pixel rectangle is empty or outside the source extent. +/
    invalidRegion,
    /++ A requested plane is absent or has an invalid layout. +/
    invalidPlane,
    /++ A raster sample could not be read or written. +/
    sampleFailure,
    /++ The caller-provided destination has insufficient capacity. +/
    bufferTooSmall
}

private bool contains(Region2D r, size_t w, size_t h) @safe pure nothrow @nogc {
    return r.width != 0 && r.height != 0 && r.x <= w && r.y <= h &&
        r.width <= w-r.x && r.height <= h-r.y;
}

/++
 Copy one color plane (or one rectangle of it) from a raster view into a plain array, row by row.
 Use this to hand raster samples to functions that take a simple row-major array. The view takes care of the physical memory layout; you own the destination array.

 Params:
  source = Raster view to read from. Borrowed during the call.
  plane = Zero-based number of the plane to read, for example 0 for red in an RGB raster.
  roi = Nonempty rectangle in source pixels, fully inside the raster.
  destination = Output: the samples in row-major order, `roi.width * roi.height` of them. The array must already be that long; it is not resized.

 Returns:
 Success, or a `RasterAdapterError` that names the failure. The size, plane, region and buffer checks run before the first write; after `sampleFailure` the destination may be partly written.
+/
Result!(void, RasterAdapterError) tryReadPlane(T)(scope RasterView!T source, size_t plane,
    Region2D roi, ref T[] destination) @safe
if (is(T == ubyte) || is(T == ushort) || is(T == float) || is(T == double)) {
    alias R = Result!(void, RasterAdapterError);
    if (source.planeCount == 0 || source.width == 0 || source.height == 0)
        return R.failure(RasterAdapterError.invalidSource);
    if (plane >= source.planeCount) return R.failure(RasterAdapterError.invalidPlane);
    if (!contains(roi, source.width, source.height)) return R.failure(RasterAdapterError.invalidRegion);
    if (destination.length < roi.width * roi.height) return R.failure(RasterAdapterError.bufferTooSmall);
    foreach (y; 0 .. roi.height) foreach (x; 0 .. roi.width) {
        T value;
        if (!source.trySample(plane, roi.x + x, roi.y + y, value))
            return R.failure(RasterAdapterError.sampleFailure);
        destination[y * roi.width + x] = value;
    }
    return R.success();
}

/// Read a public raster view into a dense caller-owned plane.
@system unittest
{
    import core.stdc.stdlib : malloc;
    import raster : OwnedByteResource,PlaneByteLayout,RasterLease,Region2D,
        tryAdoptMallocResource,tryImportOwnedRaster;
    auto memory=cast(ubyte*)malloc(2);
    assert(memory !is null);
    memory[0]=7; memory[1]=9;
    OwnedByteResource owner;
    assert(tryAdoptMallocResource(memory,2,owner));
    PlaneByteLayout[1] layouts;
    foreach(c;0..1) layouts[c]=PlaneByteLayout(c,2,1);
    RasterLease!ubyte input;
    assert(tryImportOwnedRaster!ubyte(owner,layouts[],Region2D(0,0,2,1),input).ok);
    ubyte[] dense=new ubyte[2];
    assert(input.view.tryReadPlane!ubyte(0,Region2D(0,0,2,1),dense).hasValue);
    assert(dense==[7,9]);
}


/++
 Read a validity plane (which pixels contain data) from a raster view into a plain byte array.
 In raster-d a nonzero sample marks a valid pixel. The output canonicalizes every nonzero byte to 1 and preserves zero as 0. This
 is binary availability, not graded editing coverage; original nonzero byte
 magnitudes such as 128 or 255 are not preserved.

 Params:
  source = Single-plane byte raster; a nonzero sample marks a valid pixel. Borrowed during the call.
  roi = Nonempty rectangle in source pixels, fully inside the raster.
  destination = Output: the validity bytes in row-major order, `roi.width * roi.height` of them. The array must already be that long.

 Returns:
 Success, or a `RasterAdapterError` that names the failure; the same reasons as `tryReadPlane`, and `invalidPlane` when the raster does not have exactly one plane.
+/
Result!(void, RasterAdapterError) tryReadValidity(scope RasterView!ubyte source, Region2D roi,
    ref ubyte[] destination) @safe {
    alias R = Result!(void, RasterAdapterError);
    if (source.planeCount != 1) return R.failure(RasterAdapterError.invalidPlane);
    const status = tryReadPlane!ubyte(source, 0, roi, destination);
    if (status.hasError) return status;
    foreach (ref v; destination[0 .. roi.width * roi.height]) v = v == 0 ? 0 : 1;
    return R.success();
}
