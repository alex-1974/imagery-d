/++
Retain local SIFT descriptors independently of pixel storage. Use `LocalFeatures`
as a cheap immutable snapshot; call `tryLocalFeaturesOwned` to import an external
128-float recipe. Extraction is in `imagery.matching.sift`, pair verification in
`imagery.matching.pair`. These modules need no Engine or catalog.
+/
module imagery.matching.features;

import imagery.result : Result;
import raster : Region2D;
import std.math : isFinite, sqrt, abs, PI;

@safe:

/// Failure of feature import, extraction or pair verification. Default is an error.
enum MatchError : ubyte
{
    /// Dimensions, parameters, storage shape or enum are unsupported.
    invalidRequest,
    /// A finite, normalized or valid-sample requirement failed.
    invalidSample,
    /// Descriptor identities differ; no implicit conversion is performed.
    incompatibleRecipe,
    /// A declared payload, input, pair-comparison or trial cap is insufficient.
    budgetExceeded,
    /// The synchronous callback requested cancellation.
    cancelled,
    /// This build has no native SIFT adapter.
    backendUnavailable,
    /// OpenCV reported an exception or an invalid native result.
    backendFailure
}

/// Integer-center source coordinates and scale/orientation-normalized SIFT support.
struct LocalKeypoint
{
    /// Horizontal source coordinate, in pixels, increasing right.
    double x;
    /// Vertical source coordinate, in pixels, increasing down.
    double y;
    /// Gaussian sigma in source pixels; OpenCV diameter divided by two.
    double sigma;
    /// Clockwise orientation in radians, at least zero and less than 2π, in right/down axes.
    double orientation;
    /// Finite nonnegative detector response; native normalized DoG contrast for SIFT.
    double response;
}

/// Explicit live D payload admission; excludes allocator metadata and native pyramids.
struct MatchLimits
{
    /// Maximum newly published snapshot/evidence payload bytes; zero admits none.
    size_t maxResultBytes;
    /// Maximum explicit working payload bytes, including retained workspace capacity.
    size_t maxWorkBytes;
    /// Maximum descriptor pairs evaluated, not scalar descriptor components.
    ulong maxComparisons;
    /// Optional synchronous query. Exceptions propagate without output publication.
    bool delegate() @safe cancelled;
}

/// Immutable, source-independent local features. Copying shares read-only GC storage.
struct LocalFeatures
{
private:
    immutable(LocalKeypoint)[] _points;
    immutable(float)[] _descriptors;
    string _recipe;
    Region2D _domain;
    // Suppress D's public implicit memberwise constructor. Only this module's
    // validated, copying factory may establish source-independent storage.
    this(immutable(LocalKeypoint)[] points,immutable(float)[] descriptors,string recipe,Region2D domain)
    pure nothrow @nogc
    { _points=points;_descriptors=descriptors;_recipe=recipe;_domain=domain; }
public:
    /++ Whether a successful import/extraction initialized this snapshot (including empty).
    Returns: False for `.init`; true even for an initialized zero-keypoint image.
    +/
    bool initialized() const scope pure nothrow @nogc { return _recipe.length != 0; }
    /++ Retain read-only keypoints, independently of this value or source lifetime.
    Returns: Immutable keypoint storage; no copy or allocation.
    +/
    immutable(LocalKeypoint)[] points() const return scope pure nothrow @nogc { return _points; }
    /++ Retain contiguous unit-L2 descriptors, 128 floats per keypoint.
    Returns: Immutable row-major descriptor storage; no copy or allocation.
    +/
    immutable(float)[] descriptors() const return scope pure nothrow @nogc { return _descriptors; }
    /++ Identify the exact descriptor/preprocessing recipe; matching requires equality.
    Returns: Immutable recipe string; does not encode original identity or pixel checksum.
    +/
    string recipe() const return scope pure nothrow @nogc { return _recipe; }
    /++ Return the independently extracted source ROI in full-source pixel coordinates.
    Returns: Domain whose footprint edges are origin-.5 and origin+size-.5.
    +/
    Region2D domain() const scope pure nothrow @nogc { return _domain; }
    /++ Count retained point/descriptor/recipe payload, excluding GC overhead.
    Returns: Bytes of immutable payload, O(1); shared copies do not duplicate this storage.
    +/
    size_t payloadBytes() const scope pure nothrow @nogc
    { return _points.length * (LocalKeypoint.sizeof + 128*float.sizeof) + _recipe.length; }
}

/// Retain a snapshot without retaining or exposing mutable import buffers.
@safe unittest
{
    float[128] descriptor = 0; descriptor[0] = 1;
    LocalKeypoint[1] point = [LocalKeypoint(3, 4, 1, 0, .1)];
    LocalFeatures features;
    assert(!features.initialized);
    assert(point[].tryLocalFeaturesOwned(descriptor[], Region2D(0,0,10,10),
        "external-sift-unit-v1", MatchLimits(4096,0), features).hasValue);
    auto retained = features.points;
    auto copy = features;
    point[0].x = 9; descriptor[0] = 0;
    features = LocalFeatures.init;
    assert(retained[0].x == 3 && copy.descriptors[0] == 1);
}

package bool stopped(scope MatchLimits limits)
{ return limits.cancelled !is null && limits.cancelled(); }

/// Checked operation status. A successful abstention is carried in PairEvidence, not an error.
alias MatchStatus = Result!(void, MatchError);

/++
Copy externally supplied SIFT points and unit-L2 descriptors into an immutable
snapshot. The caller supplies an exact recipe identity; this function checks
shape/numerics, not algorithm provenance. Allocates O(n*128) result payload;
does not retain mutable input. Source coordinates must lie inside the domain's
pixel-center bounds. D allocation Errors and callback exceptions propagate.
Failure leaves `output` unchanged. The empty initialized case is supported.

Params:
 points = Finite points, positive sigma, nonnegative response, orientation at least zero and less than 2π.
 descriptors = Exactly 128 nonnegative finite floats per point; norm within 1e-3 of one.
 domain = Nonempty independent ROI, each endpoint at most 2^30.
 recipe = Nonempty immutable recipe identity, at most 1024 bytes; copied on success.
 limits = Result-payload cap and synchronous cancellation; no scratch allocation.
 output = Published only after validation, copies and final cancellation check.
Returns: Success or invalidRequest/invalidSample/budgetExceeded/cancelled.
+/
MatchStatus tryLocalFeaturesOwned(scope const(LocalKeypoint)[] points,
    scope const(float)[] descriptors, Region2D domain, scope const(char)[] recipe,
    scope MatchLimits limits, ref LocalFeatures output)
{
    enum endpoint = 1UL << 30;
    if (!domain.width || !domain.height || domain.x > endpoint || domain.y > endpoint ||
        domain.width > endpoint-domain.x || domain.height > endpoint-domain.y ||
        !recipe.length || recipe.length>1024 || points.length>1_000_000 ||
        descriptors.length != points.length*128)
        return MatchStatus.failure(MatchError.invalidRequest);
    const bytes=points.length*(LocalKeypoint.sizeof+128*float.sizeof)+recipe.length;
    if (bytes>limits.maxResultBytes) return MatchStatus.failure(MatchError.budgetExceeded);
    if (stopped(limits)) return MatchStatus.failure(MatchError.cancelled);
    foreach(i,p;points)
    {
        if ((i&63)==0 && stopped(limits)) return MatchStatus.failure(MatchError.cancelled);
        if (!isFinite(p.x)||!isFinite(p.y)||!isFinite(p.sigma)||!isFinite(p.orientation)||
            !isFinite(p.response)||p.x<domain.x||p.y<domain.y||
            p.x>domain.x+domain.width-1||p.y>domain.y+domain.height-1||
            p.sigma<=0||p.orientation<0||p.orientation>=2*PI||p.response<0)
            return MatchStatus.failure(MatchError.invalidSample);
        double norm=0;
        foreach(v;descriptors[i*128..(i+1)*128])
        {
            if (!isFinite(v)||v<0) return MatchStatus.failure(MatchError.invalidSample);
            norm+=cast(double)v*v;
        }
        if (abs(sqrt(norm)-1)>.001) return MatchStatus.failure(MatchError.invalidSample);
    }
    auto staged=LocalFeatures(points.idup,descriptors.idup,recipe.idup,domain);
    if (stopped(limits)) return MatchStatus.failure(MatchError.cancelled);
    output=staged;
    return MatchStatus.success();
}
