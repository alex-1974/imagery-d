/++
Orient images exactly or map them onto an explicit output pixel grid. Use
`tryOrientOwned` for flips and quarter turns, and `tryPrepareWarp` followed by
`tryWarpOwned` for rotation, affine or projective transforms. Results own raster-d
storage; callers retain the returned grid origin as metadata.

Coordinates: Matrices map source integer pixel centers forward to target world
centers. Rendering uses the inverse map. No geographic CRS or alignment is
inferred. Color, alpha, validity, border and reconstruction footprint are explicit.
+/
module imagery.transform;

import imagery.raster_ops : ImageOperationLimits, RasterImageError, allocateRaster,
    payload, preflight, validAt;
import imagery.result : Result, rasterSuccess;
import imagery.resize : ResizeFilter, ResizeOptions, ResizePixels, ResizeValidity,
    ResizeClip, Sum, decode, writePixel, optionsValid, kernel;
import imagery.convolution : FilterBorder, mapped;
import raster : RasterView, RasterLease, Region2D;
import std.algorithm : min, max;
import std.math : abs, ceil, floor, isFinite, sin, cos, fmod;

@safe:
private alias Status = Result!(void, RasterImageError);
private enum supported(T) = is(T == ubyte) || is(T == ushort) || is(T == float) || is(T == double);
private enum maxExtent = 1UL << 30;
private enum maxCoordinate = 0x1p50;

/// Exact orientation; `.init` copies without changing orientation.
enum ImageOrientation : ubyte
{
    /// Keep source row/column order.
    identity,
    /// Reverse columns.
    flipX,
    /// Reverse rows.
    flipY,
    /// Reverse rows and columns.
    rotate180,
    /// Exchange rows and columns.
    transpose,
    /// Turn 90 degrees clockwise in the usual downward-y image grid.
    clockwise90,
    /// Turn 90 degrees counterclockwise.
    counterclockwise90,
    /// Exchange axes and reverse both output axes.
    transverse
}

/++
Copy a source region with exact orientation, preserving every plane and sample.
Use this for EXIF-style orientation and exact quarter turns, including floating
NaN payloads and signed zero. Output dimensions exchange for transposed modes.

Params:
    T = u8, u16, f32 or f64 sample storage.
    source = Borrowed source; backing must stay stable during the call.
    roi = Nonempty full-source region; orientation applies to this region.
    orientation = Integer permutation, default identity when explicitly initialized.
    limits = Owned pixel budget and synchronous cancellation; no scratch arrays.
Returns: An independent interleaved owner, or an error without a partial owner.
The source is unchanged; output coordinates start at zero.
Throws: Metadata allocation and cancellation-query exceptions propagate.
+/
Result!(RasterLease!T, RasterImageError) tryOrientOwned(T)(scope RasterView!T source,
    Region2D roi, ImageOrientation orientation, scope ImageOperationLimits limits)
if (supported!T)
{
    alias R = Result!(RasterLease!T, RasterImageError);
    const check = preflight(source, roi, RasterView!ubyte.init);
    if (check.hasError) return R.failure(check.error());
    if (cast(uint)orientation > ImageOrientation.max) return R.failure(RasterImageError.invalidParameter);
    const swap = orientation >= ImageOrientation.transpose;
    const w = swap ? roi.height : roi.width, h = swap ? roi.width : roi.height;
    size_t bytes;
    if (!payload(w, h, source.planeCount, T.sizeof, bytes)) return R.failure(RasterImageError.invalidParameter);
    if (bytes > limits.maxResultBytes) return R.failure(RasterImageError.budgetExceeded);
    if (cancelled(limits)) return R.failure(RasterImageError.cancelled);
    RasterLease!T owner;
    if (!allocateRaster(w, h, source.planeCount, bytes, owner)) return R.failure(RasterImageError.allocationFailed);
    bool writable; scope auto destination = owner.tryWritableView(writable);
    if (!writable) return R.failure(RasterImageError.sampleFailure);
    foreach (y; 0 .. h)
    {
        if (cancelled(limits)) return R.failure(RasterImageError.cancelled);
        foreach (x; 0 .. w)
        {
            size_t sx = x, sy = y;
            final switch (orientation)
            {
                case ImageOrientation.identity: break;
                case ImageOrientation.flipX: sx = roi.width - 1 - x; break;
                case ImageOrientation.flipY: sy = roi.height - 1 - y; break;
                case ImageOrientation.rotate180: sx = roi.width - 1 - x; sy = roi.height - 1 - y; break;
                case ImageOrientation.transpose: sx = y; sy = x; break;
                case ImageOrientation.clockwise90: sx = y; sy = roi.height - 1 - x; break;
                case ImageOrientation.counterclockwise90: sx = roi.width - 1 - y; sy = x; break;
                case ImageOrientation.transverse: sx = roi.width - 1 - y; sy = roi.height - 1 - x; break;
            }
            foreach (c; 0 .. source.planeCount)
            {
                T value;
                if (!source.trySample(c, roi.x + sx, roi.y + sy, value) ||
                    !destination.trySetSample(c, x, y, value)) return R.failure(RasterImageError.sampleFailure);
            }
        }
    }
    if (cancelled(limits)) return R.failure(RasterImageError.cancelled);
    return rasterSuccess!RasterImageError(owner);
}

/// Orient a borrowed raster through UFCS, then retain and inspect its independent owner.
@system unittest
{
    import imagery.transform;
    import imagery.raster_ops : ImageOperationLimits;
    import raster : RasterView,RasterLease,Region2D,OwnedByteResource,PlaneByteLayout,tryAdoptMallocResource,tryImportOwnedRaster;
    import core.stdc.stdlib : malloc,free;
    import std.exception : enforce;
    auto memory=cast(ubyte*)malloc(6);enforce(memory !is null);
    memory[0..6]=[ubyte(10),20,30,40,50,60];
    OwnedByteResource backing;
    if(!tryAdoptMallocResource(memory,6,backing)){free(memory);enforce(false);}
    RasterLease!ubyte source;
    enforce(tryImportOwnedRaster!ubyte(backing,[PlaneByteLayout(0,3,1)],Region2D(0,0,3,2),source).ok);
    auto result=source.view.tryOrientOwned(Region2D(0,0,3,2),
        ImageOrientation.clockwise90,ImageOperationLimits(1024,0));
    enforce(result.hasValue);auto output=result.value();ubyte value;
    enforce(output.view.width==2&&output.view.height==3);
    enforce(output.view.trySample(0,0,0,value)&&value==40);
    auto missing=RasterView!ubyte.init.tryOrientOwned(Region2D(0,0,1,1),
        ImageOrientation.identity,ImageOperationLimits(1024,0));
    enforce(missing.hasError);
}

/// Forward homogeneous pixel-center mapping. `.init` is the identity.
struct ImageHomography
{
    /// Row-major coefficients; divide the first two row products by the third.
    double[9] matrix = [1., 0, 0, 0, 1, 0, 0, 0, 1];
}

/++
Describe an exact orientation as a full-source-to-local-output matrix and grid.
Use the matrix to update external pixel-grid metadata alongside tryOrientOwned.
Params:
    roi = Nonempty source region, origin/extents at most 2^30.
    orientation = Exact axis permutation/reflection.
    output = Reset to identity on entry; receives the forward pixel-center map.
    grid = Reset to empty on entry; receives output dimensions and zero origin.
Returns: Success, invalidRegion for unusable geometry, or invalidParameter for
an unknown orientation. No allocation, sampling or CRS transformation occurs.
+/
Result!(void, RasterImageError) tryOrientationGeometry(Region2D roi, ImageOrientation orientation,
    out ImageHomography output, out WarpGrid grid) pure nothrow @nogc
{
    if (!roi.width || !roi.height || roi.width > maxExtent || roi.height > maxExtent ||
        roi.x > maxExtent - roi.width || roi.y > maxExtent - roi.height) return Status.failure(RasterImageError.invalidRegion);
    if (cast(uint)orientation > ImageOrientation.max) return Status.failure(RasterImageError.invalidParameter);
    const x = cast(double)roi.x, y = cast(double)roi.y;
    const right = x + roi.width - 1, bottom = y + roi.height - 1;
    final switch (orientation)
    {
        case ImageOrientation.identity: output.matrix = [1.,0,-x,0,1,-y,0,0,1]; break;
        case ImageOrientation.flipX: output.matrix = [-1.,0,right,0,1,-y,0,0,1]; break;
        case ImageOrientation.flipY: output.matrix = [1.,0,-x,0,-1,bottom,0,0,1]; break;
        case ImageOrientation.rotate180: output.matrix = [-1.,0,right,0,-1,bottom,0,0,1]; break;
        case ImageOrientation.transpose: output.matrix = [0.,1,-y,1,0,-x,0,0,1]; break;
        case ImageOrientation.clockwise90: output.matrix = [0.,-1,bottom,1,0,-x,0,0,1]; break;
        case ImageOrientation.counterclockwise90: output.matrix = [0.,1,-y,-1,0,right,0,0,1]; break;
        case ImageOrientation.transverse: output.matrix = [0.,-1,bottom,-1,0,right,0,0,1]; break;
    }
    grid = orientation >= ImageOrientation.transpose ? WarpGrid(roi.height,roi.width) : WarpGrid(roi.width,roi.height);
    return Status.success();
}

/// Carry exact orientation geometry alongside the newly owned raster.
@safe unittest
{
    ImageHomography forward; WarpGrid grid;
    assert(Region2D(4,7,3,2).tryOrientationGeometry(ImageOrientation.clockwise90,forward,grid).hasValue);
    assert(grid.width == 2 && grid.height == 3 && forward.matrix[2] == 8);
}

/++
Construct a clockwise image rotation around an explicit source/target center.
Params:
    radians = Finite angle; positive turns clockwise on a downward-y image grid.
    centerX = Finite rotation-center x in pixel-center units.
    centerY = Finite rotation-center y in pixel-center units.
    output = Reset to identity on entry; receives the finite forward matrix on success.
Returns: Success, or invalidParameter if input or matrix arithmetic is nonfinite.
+/
Result!(void, RasterImageError) tryRotationHomography(double radians, double centerX, double centerY, out ImageHomography output)
pure nothrow @nogc
{
    if (!isFinite(radians) || !isFinite(centerX) || !isFinite(centerY)) return Status.failure(RasterImageError.invalidParameter);
    const c = cos(radians), s = sin(radians);
    ImageHomography value;
    value.matrix = [c, -s, centerX - c * centerX + s * centerY,
        s, c, centerY - s * centerX - c * centerY, 0., 0, 1];
    foreach (v; value.matrix) if (!isFinite(v)) return Status.failure(RasterImageError.invalidParameter);
    output = value; return Status.success();
}

/// A zero-angle rotation is the identity around every finite center.
@safe unittest
{
    ImageHomography rotation;
    assert(tryRotationHomography(0, 2, 3, rotation).hasValue);
    assert(rotation.matrix == ImageHomography.init.matrix);
}

/// Output centers are (originX+x, originY+y); `.init` has no usable dimensions.
struct WarpGrid
{
    /// Positive width, at most 2^30 pixels.
    size_t width;
    /// Positive height, at most 2^30 pixels.
    size_t height;
    /// Finite first-center x; absolute value must not exceed 2^50.
    double originX = 0;
    /// Finite first-center y; absolute value must not exceed 2^50.
    double originY = 0;
}

/// Geometry preparation request; `.init` is invalid because source is empty.
struct WarpRequest
{
    /// Forward full-source pixel-center map; identity by default.
    ImageHomography forward;
    /// Full-source region whose cells define the sampling/expansion domain.
    Region2D source;
    /// Explicit fixed canvas; ignored when expand is true.
    WarpGrid grid;
    /// Expand transformed source cell corners onto an outward-rounded integer grid.
    bool expand;
}

/// Validated immutable geometry; `.init` is invalid. Copies contain no borrowed data.
struct WarpPlan
{
private:
    double[9] inverse;
    ImageHomography forwardValue;
    Region2D region;
    WarpGrid canvas;
    bool ready;
    this(double[9] inverse, ImageHomography forward, Region2D region, WarpGrid canvas)
    pure nothrow @nogc
    { this.inverse = inverse; forwardValue = forward; this.region = region; this.canvas = canvas; ready = true; }
public:
    /// Returns: Whether successful preparation established this value.
    bool initialized() const pure nothrow @nogc { return ready; }
    /// Returns: Target geometry, including the origin callers must retain as metadata.
    WarpGrid grid() const pure nothrow @nogc { return canvas; }
    /// Returns: Forward source-to-world mapping; `.init` reports identity but is not prepared.
    ImageHomography forward() const pure nothrow @nogc { return forwardValue; }
    /// Returns: Source region retained as geometry only; no source pixels are retained.
    Region2D sourceRegion() const pure nothrow @nogc { return region; }
}

private bool cancelled(scope ImageOperationLimits limits)
{ return limits.cancelled !is null && limits.cancelled(); }
private bool gridValid(WarpGrid g) pure nothrow @nogc
{ return g.width && g.height && g.width <= maxExtent && g.height <= maxExtent &&
    isFinite(g.originX) && isFinite(g.originY) && abs(g.originX) <= maxCoordinate && abs(g.originY) <= maxCoordinate; }
private bool point(scope const(double)[] m, double x, double y, out double u, out double v)
pure nothrow @nogc
{
    const w = m[6] * x + m[7] * y + m[8];
    if (!isFinite(w) || w == 0) return false;
    u = (m[0] * x + m[1] * y + m[2]) / w;
    v = (m[3] * x + m[4] * y + m[5]) / w;
    return isFinite(u) && isFinite(v);
}
private bool invert(ImageHomography m, out double[9] inverse) pure nothrow @nogc
{
    double[6][3] a;
    foreach (r; 0 .. 3) foreach (c; 0 .. 6) a[r][c] = c < 3 ? m.matrix[r * 3 + c] : c - 3 == r ? 1 : 0;
    foreach (col; 0 .. 3)
    {
        size_t pivot = col;
        foreach (r; col + 1 .. 3) if (abs(a[r][col]) > abs(a[pivot][col])) pivot = r;
        if (a[pivot][col] == 0 || !isFinite(a[pivot][col])) return false;
        auto temporary = a[col]; a[col] = a[pivot]; a[pivot] = temporary;
        const divisor = a[col][col];
        foreach (ref v; a[col]) { v /= divisor; if (!isFinite(v)) return false; }
        foreach (r; 0 .. 3) if (r != col)
        {
            const factor = a[r][col];
            foreach (c; 0 .. 6) { a[r][c] -= factor * a[col][c]; if (!isFinite(a[r][c])) return false; }
        }
    }
    foreach (r; 0 .. 3) foreach (c; 0 .. 3) inverse[r * 3 + c] = a[r][c + 3];
    return true;
}

/++
Prepare backward mapping and an explicit fixed or expanded output canvas.
Expanded bounds use source pixel-cell corners (x-.5,y-.5), reject a projective
horizon crossing the closed extent and round outwards to integer centers.
Floating corner arithmetic can add an edge pixel near exact integer bounds;
use exact orientation for quarter turns. Preparation uses scalar stack only.

Params:
    request = Finite nonsingular forward matrix, source region and target geometry.
    output = Previous plan is preserved on failure; replaced on success.
Returns: Success, invalidRegion for empty/unrepresentable source, otherwise
invalidParameter for singular/nonfinite/unrepresentable geometry or arithmetic.
No epsilon classifies matrix singularity. Finite intermediate arithmetic must fit.
+/
Result!(void, RasterImageError) tryPrepareWarp(scope WarpRequest request, ref WarpPlan output) pure nothrow @nogc
{
    const r = request.source;
    if (!r.width || !r.height || r.width > maxExtent || r.height > maxExtent ||
        r.x > maxExtent - r.width || r.y > maxExtent - r.height) return Status.failure(RasterImageError.invalidRegion);
    foreach (v; request.forward.matrix) if (!isFinite(v)) return Status.failure(RasterImageError.invalidParameter);
    double[9] inverse;
    if (!invert(request.forward, inverse)) return Status.failure(RasterImageError.invalidParameter);
    auto grid = request.grid;
    if (request.expand)
    {
        double lowX = double.infinity, lowY = double.infinity, highX = -double.infinity, highY = -double.infinity;
        double lowW = double.infinity, highW = -double.infinity;
        foreach (y; [r.y - .5, r.y + r.height - .5]) foreach (x; [r.x - .5, r.x + r.width - .5])
        {
            const w = request.forward.matrix[6] * x + request.forward.matrix[7] * y + request.forward.matrix[8];
            lowW = min(lowW, w); highW = max(highW, w);
            double u, v;
            if (!point(request.forward.matrix[], x, y, u, v)) return Status.failure(RasterImageError.invalidParameter);
            lowX = min(lowX, u); lowY = min(lowY, v); highX = max(highX, u); highY = max(highY, v);
        }
        if (lowW <= 0 && highW >= 0) return Status.failure(RasterImageError.invalidParameter);
        grid.originX = floor(lowX + .5); grid.originY = floor(lowY + .5);
        const w = ceil(highX + .5) - grid.originX, h = ceil(highY + .5) - grid.originY;
        if (!isFinite(w) || !isFinite(h) || w <= 0 || h <= 0 || w > maxExtent || h > maxExtent)
            return Status.failure(RasterImageError.invalidParameter);
        grid.width = cast(size_t)w; grid.height = cast(size_t)h;
    }
    if (!gridValid(grid)) return Status.failure(RasterImageError.invalidParameter);
    output = WarpPlan(inverse, request.forward, r, grid); return Status.success();
}

/// Prepare identity geometry and retain its grid origin for external metadata.
@safe unittest
{
    WarpRequest request; request.source = Region2D(4, 7, 3, 2); request.expand = true;
    WarpPlan plan; assert(request.tryPrepareWarp(plan).hasValue);
    assert(plan.initialized && plan.grid.width == 3 && plan.grid.height == 2);
    assert(plan.grid.originX == 4 && plan.grid.originY == 7);
    auto old = plan; request.forward.matrix[] = 0;
    assert(request.tryPrepareWarp(plan).hasError && plan.grid.originX == old.grid.originX);
}

/// Sampling interpretation; `.init` uses raw bilinear sampling with zero outside fill.
struct WarpOptions
{
    /// Nearest/bilinear/bicubic/Lanczos3; area is a resize-only cell integrator.
    ResizeFilter filter = ResizeFilter.bilinear;
    /// Explicit numeric/color/alpha, clipping and strict/excluding availability policy.
    ResizeOptions samples;
    /// Source-region boundary extension; default constant fill.
    FilterBorder border = FilterBorder.constant;
    /// Empty means zero in every plane; otherwise exactly one finite raw storage-unit value per plane.
    const(double)[] outsideValues;
    /// Source-space reconstruction widening, finite [1,32]; nearest requires 1.
    double footprintX = 1;
    /// Vertical widening, finite [1,32]; caller chooses antialiasing footprint.
    double footprintY = 1;
}

/// Noncopyable reusable per-pixel scratch; `.init` is empty and ready for first use.
struct WarpWorkspace
{
private:
    double[] sample, output, fill;
    Sum[] sums;
    double[] weights;
    @disable this(this);
    @disable this(double[], double[], double[], Sum[], double[]);
public:
    /// Returns: Retained explicit array payload, excluding metadata/allocator overhead and unreachable GC blocks.
    size_t payloadBytes() const pure nothrow @nogc
    { return (sample.length + output.length + fill.length + weights.length) * double.sizeof + sums.length * Sum.sizeof; }
}

private bool reserve(ref WarpWorkspace workspace, size_t count, size_t taps, size_t budget)
{
    if (count > size_t.max / (3 * double.sizeof + Sum.sizeof)) return false;
    const n = max(count, max(workspace.sample.length, max(workspace.output.length, max(workspace.fill.length, workspace.sums.length))));
    if (n > size_t.max / (3 * double.sizeof + Sum.sizeof)) return false;
    const t=max(taps,workspace.weights.length);
    size_t bytes = n * (3 * double.sizeof + Sum.sizeof);
    if(t>(size_t.max-bytes)/double.sizeof)return false;
    bytes+=t*double.sizeof;
    const old = workspace.payloadBytes;
    // Conservative old+new overlap for any growth; no allocator/RSS promise.
    if (bytes > budget || ((n > workspace.sample.length || t > workspace.weights.length) && old > budget - bytes)) return false;
    if (n > workspace.sample.length)
    { workspace.sample = new double[n]; workspace.output = new double[n]; workspace.fill = new double[n]; workspace.sums = new Sum[n]; }
    if(t>workspace.weights.length)workspace.weights=new double[t];
    return true;
}

private Result!(RasterLease!T, RasterImageError) render(T, ResizePixels pixels)(scope RasterView!T source,
    scope WarpPlan plan, scope WarpOptions options, scope ImageOperationLimits limits,
    ref WarpWorkspace workspace, Region2D window, scope RasterView!ubyte validity) if (supported!T)
{
    alias R = Result!(RasterLease!T, RasterImageError);
    if (!plan.ready) return R.failure(RasterImageError.invalidParameter);
    const checked = preflight(source, plan.region, validity);
    if (checked.hasError) return R.failure(checked.error());
    if (!optionsValid(options.samples, options.filter, source.planeCount) ||
        cast(uint)options.filter > ResizeFilter.max || options.filter == ResizeFilter.area ||
        cast(uint)options.border > FilterBorder.max ||
        !isFinite(options.footprintX) || !isFinite(options.footprintY) ||
        options.footprintX < 1 || options.footprintX > 32 || options.footprintY < 1 || options.footprintY > 32 ||
        (options.filter == ResizeFilter.nearest && (options.footprintX != 1 || options.footprintY != 1)))
        return R.failure(RasterImageError.invalidParameter);
    if (options.outsideValues.length && options.outsideValues.length != source.planeCount) return R.failure(RasterImageError.invalidChannels);
    if (!window.width && !window.height) window = Region2D(0, 0, plan.canvas.width, plan.canvas.height);
    if (!window.width || !window.height || window.x > plan.canvas.width || window.y > plan.canvas.height ||
        window.width > plan.canvas.width - window.x || window.height > plan.canvas.height - window.y)
        return R.failure(RasterImageError.invalidRegion);
    size_t bytes;
    if (!payload(window.width, window.height, source.planeCount, T.sizeof, bytes)) return R.failure(RasterImageError.invalidParameter);
    if (bytes > limits.maxResultBytes) return R.failure(RasterImageError.budgetExceeded);
    const lanes = pixels == ResizePixels.numeric ? source.planeCount : 4;
    const radius = options.filter == ResizeFilter.nearest ? .5 : options.filter == ResizeFilter.bilinear ? 1. : options.filter == ResizeFilter.bicubic ? 2. : 3.;
    const taps=options.filter==ResizeFilter.nearest?1:cast(size_t)ceil(2*radius*options.footprintX)+1;
    if (!reserve(workspace, lanes, taps, limits.maxWorkBytes)) return R.failure(RasterImageError.budgetExceeded);
    auto sample = workspace.sample[0 .. lanes], output = workspace.output[0 .. lanes], fill = workspace.fill[0 .. lanes];
    fill[] = 0;
    static if (pixels != ResizePixels.numeric) if (source.planeCount == 3) fill[3] = 1;
    foreach (c; 0 .. source.planeCount)
    {
        const v = options.outsideValues.length ? options.outsideValues[c] : 0;
        if (!isFinite(v)) return R.failure(RasterImageError.invalidParameter);
        static if (pixels != ResizePixels.numeric && (is(T == ubyte) || is(T == ushort))) fill[c] = v / T.max;
        else fill[c] = v;
    }
    // Fill is declared in double storage units; do not quantize fractional
    // unsigned constants through the u8 source-sample decoding table.
    if (!decode!(double, pixels)(fill)) return R.failure(RasterImageError.invalidParameter);
    if (cancelled(limits)) return R.failure(RasterImageError.cancelled);
    RasterLease!T owner;
    if (!allocateRaster(window.width, window.height, source.planeCount, bytes, owner)) return R.failure(RasterImageError.allocationFailed);
    bool writable; scope auto destination = owner.tryWritableView(writable);
    if (!writable) return R.failure(RasterImageError.sampleFailure);
    foreach (y; 0 .. window.height)
    {
        if (cancelled(limits)) return R.failure(RasterImageError.cancelled);
        foreach (x; 0 .. window.width)
        {
            double sx, sy;
            bool outside = !point(plan.inverse[], plan.canvas.originX + window.x + x, plan.canvas.originY + window.y + y, sx, sy);
            if (outside && options.border != FilterBorder.constant) return R.failure(RasterImageError.invalidParameter);
            sx -= plan.region.x; sy -= plan.region.y;
            if (!outside && options.border == FilterBorder.constant)
                outside = sx < -radius * options.footprintX || sy < -radius * options.footprintY ||
                    sx > plan.region.width - 1 + radius * options.footprintX || sy > plan.region.height - 1 + radius * options.footprintY;
            if (!outside && options.border == FilterBorder.replicate)
            { sx = max(-radius * options.footprintX, min(plan.region.width - 1 + radius * options.footprintX, sx));
              sy = max(-radius * options.footprintY, min(plan.region.height - 1 + radius * options.footprintY, sy)); }
            if (!outside && (abs(sx) > maxCoordinate || abs(sy) > maxCoordinate)) return R.failure(RasterImageError.invalidParameter);
            static if(pixels==ResizePixels.numeric)
            {
                if(!outside&&options.filter==ResizeFilter.nearest&&options.samples.clipping==ResizeClip.automatic)
                {
                    size_t ix,iy;
                    const insideX=mapped(cast(long)floor(sx+.5),plan.region.width,options.border,ix);
                    const insideY=mapped(cast(long)floor(sy+.5),plan.region.height,options.border,iy);
                    if(insideX&&insideY)
                    {
                        ix+=plan.region.x;iy+=plan.region.y;
                        if(!validAt(validity,ix,iy))return R.failure(RasterImageError.invalidSample);
                        foreach(c;0..source.planeCount)
                        {
                            T value;
                            if(!source.trySample(c,ix,iy,value))return R.failure(RasterImageError.sampleFailure);
                            static if(is(T==float)||is(T==double))if(!isFinite(value))return R.failure(RasterImageError.invalidSample);
                            if(!destination.trySetSample(c,x,y,value))return R.failure(RasterImageError.sampleFailure);
                        }
                        continue;
                    }
                }
            }
            if (outside) output[] = fill[];
            else
            {
                workspace.sums[0 .. lanes] = Sum.init;
                double mass = 0;
                const nearest = options.filter == ResizeFilter.nearest;
                const left = nearest ? cast(long)floor(sx + .5) : cast(long)ceil(sx - radius * options.footprintX);
                const right = nearest ? left : cast(long)floor(sx + radius * options.footprintX);
                const top = nearest ? cast(long)floor(sy + .5) : cast(long)ceil(sy - radius * options.footprintY);
                const bottom = nearest ? top : cast(long)floor(sy + radius * options.footprintY);
                const width=cast(size_t)(right-left+1);
                if(width>workspace.weights.length)return R.failure(RasterImageError.invalidParameter);
                foreach(i;0..width)workspace.weights[i]=nearest?1.:kernel(options.filter,(sx-(left+cast(long)i))/options.footprintX);
                foreach (vy; top .. bottom + 1)
                {
                    if (cancelled(limits)) return R.failure(RasterImageError.cancelled);
                    const wy = nearest ? 1. : kernel(options.filter, (sy - vy) / options.footprintY);
                    if (wy == 0) continue;
                    foreach (vx; left .. right + 1)
                    {
                        const coefficient = wy * workspace.weights[cast(size_t)(vx-left)];
                        if (coefficient == 0) continue;
                        size_t ix, iy;
                        const insideX = mapped(vx, plan.region.width, options.border, ix);
                        const insideY = mapped(vy, plan.region.height, options.border, iy);
                        if (!insideX || !insideY) sample[] = fill[];
                        else
                        {
                            ix += plan.region.x; iy += plan.region.y;
                            if (!validAt(validity, ix, iy))
                            {
                                if (options.samples.validity == ResizeValidity.exclude) continue;
                                return R.failure(RasterImageError.invalidSample);
                            }
                            static if (pixels != ResizePixels.numeric) if (source.planeCount == 3) sample[3] = 1;
                            foreach (c; 0 .. source.planeCount)
                            {
                                T v;
                                if (!source.trySample(c, ix, iy, v)) return R.failure(RasterImageError.sampleFailure);
                                static if (pixels != ResizePixels.numeric && (is(T == ubyte) || is(T == ushort))) sample[c] = cast(double)v / T.max;
                                else sample[c] = v;
                            }
                            if (!decode!(T, pixels)(sample)) return R.failure(RasterImageError.invalidSample);
                        }
                        mass += coefficient;
                        foreach (c; 0 .. lanes)
                        {
                            static if(is(T==double)&&pixels==ResizePixels.numeric)workspace.sums[c].add(sample[c], coefficient);
                            else workspace.sums[c].addOrdinary(sample[c], coefficient);
                        }
                    }
                }
                if (mass == 0 || !isFinite(mass)) return R.failure(RasterImageError.invalidSample);
                foreach (c; 0 .. lanes) output[c] = workspace.sums[c].value(mass);
            }
            if (!writePixel!(T, pixels)(output, options.samples, destination, x, y)) return R.failure(RasterImageError.invalidSample);
        }
    }
    if (cancelled(limits)) return R.failure(RasterImageError.cancelled);
    return rasterSuccess!RasterImageError(owner);
}

/++
Sample a prepared geometric transform into an independent raster owner.
Use explicit source-space footprints for minification; they widen separable
reconstruction kernels and are not an automatic projective EWA filter. Nearest
rounds halfway toward the higher source index. Borders extend the prepared source
region, not the whole backing raster. Constant fill is available independently
of source validity. Nonfinite numeric samples are errors even with exclude;
exclude only renormalizes unavailable observations for positive filters.

Params:
    T = u8, u16, f32 or f64 storage.
    source = Borrowed stable pixels; geometry must contain plan.sourceRegion.
    plan = Prepared immutable source-to-output geometry.
    options = Explicit sampling/color/alpha/border/footprint policies and borrowed fill.
    limits = New owner and retained/growth-overlap working-payload budgets.
    workspace = Noncopyable per-call scratch; one active call, may change on failure.
    window = Target-grid ROI; empty width and height selects the complete canvas.
    validity = Optional one-plane full-source nonzero availability mask.
Returns: Owned output with origin zero, or an error without a partial owner.
The external origin is plan.grid.origin plus window origin. All source/mask/fill
backing must stay stable throughout the synchronous call. The source is unchanged.
Arithmetic is binary64; inverse support indices must be within negative/positive 2^50 after
constant/replicate border shortcuts. Unsupported coordinate arithmetic fails.
Throws: Working/metadata allocation and cancellation-query exceptions propagate.
Cancellation is checked per row, kernel row and final publication; no real-time
interruption or total-process memory bound is promised.
+/
Result!(RasterLease!T, RasterImageError) tryWarpOwned(T)(scope RasterView!T source,
    scope WarpPlan plan, scope WarpOptions options, scope ImageOperationLimits limits,
    ref WarpWorkspace workspace, Region2D window = Region2D.init,
    scope RasterView!ubyte validity = RasterView!ubyte.init) if (supported!T)
{
    alias R = Result!(RasterLease!T, RasterImageError);
    switch (options.samples.pixels)
    {
        static foreach (mode; [ResizePixels.numeric, ResizePixels.srgbRgb, ResizePixels.srgbRgba,
            ResizePixels.linearRgb, ResizePixels.linearRgba, ResizePixels.linearPremultipliedRgba])
        {
            case mode: return render!(T, mode)(source, plan, options, limits, workspace, window, validity);
        }
        default: return R.failure(RasterImageError.invalidParameter);
    }
}

/++
Sample a prepared transform with call-local working storage.
Params:
    T = Supported raster storage type.
    source = Borrowed stable pixels.
    plan = Prepared source/output geometry.
    options = Sampling, color, validity and border choices.
    limits = Result and working-payload budgets plus optional cancellation.
    window = Complete canvas by default, otherwise a target-grid ROI.
    validity = Optional full-source availability mask.
Returns: Independent owner, with the same failure and coordinate contracts as
the workspace overload.
Throws: Allocation and cancellation-query exceptions propagate.
+/
Result!(RasterLease!T, RasterImageError) tryWarpOwned(T)(scope RasterView!T source,
    scope WarpPlan plan, scope WarpOptions options, scope ImageOperationLimits limits,
    Region2D window = Region2D.init, scope RasterView!ubyte validity = RasterView!ubyte.init) if (supported!T)
{
    WarpWorkspace workspace;
    return source.tryWarpOwned(plan, options, limits, workspace, window, validity);
}

/// Reuse geometry and scratch through UFCS, then inspect an owned output pixel.
@system unittest
{
    import imagery.transform;
    import imagery.raster_ops : ImageOperationLimits;
    import raster : RasterView,RasterLease,Region2D,OwnedByteResource,PlaneByteLayout,tryAdoptMallocResource,tryImportOwnedRaster;
    import core.stdc.stdlib : malloc,free;
    import std.exception : enforce;
    auto memory=cast(ubyte*)malloc(6);enforce(memory !is null);
    memory[0..6]=[ubyte(10),20,30,40,50,60];
    OwnedByteResource backing;
    if(!tryAdoptMallocResource(memory,6,backing)){free(memory);enforce(false);}
    RasterLease!ubyte source;
    enforce(tryImportOwnedRaster!ubyte(backing,[PlaneByteLayout(0,3,1)],Region2D(0,0,3,2),source).ok);
    WarpRequest request;request.source=Region2D(0,0,3,2);request.expand=true;
    WarpPlan plan;enforce(request.tryPrepareWarp(plan).hasValue);
    WarpWorkspace workspace;
    auto result=source.view.tryWarpOwned(plan,WarpOptions.init,
        ImageOperationLimits(1024,4096),workspace);
    enforce(result.hasValue);auto output=result.value();ubyte value;
    enforce(output.view.trySample(0,2,1,value)&&value==60);
    source=RasterLease!ubyte.init;
    enforce(output.view.trySample(0,0,0,value)&&value==10);
}
