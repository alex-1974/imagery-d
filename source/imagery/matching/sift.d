/++
Extract reusable local features with optional OpenCV SIFT. Use `trySiftOwned`
on one-plane u8 or normalized f32 RasterViews; prepare a `SiftWorkspace` for
repeated extraction. Select the `opencv` DUB configuration and install OpenCV
headers/libraries plus a C++ compiler. Default/no-io builds return backendUnavailable.

The optional native backend allocates its own pyramids and follows the process
OpenCV parallelism setting. D payload limits are not hard process-memory limits.
No warm allocation-free or @nogc claim is made. See ADR 0031 for the full contract.
+/
module imagery.matching.sift;

import imagery.matching.features;
import imagery.matching.features : MatchStatus, stopped;
import raster : RasterView, Region2D;
import std.math : isFinite, floor;
import std.conv : to;

@safe:

/// Input and output cardinality caps for a fixed OpenCV SIFT recipe.
struct SiftParameters
{
    /// Maximum ROI pixels; zero admits no extraction. Native dimensions must be 8..16384.
    size_t maxPixels;
    /// Maximum points including multiple orientations, 1..4096; default 512.
    size_t maxFeatures = 512;
}

/// Reusable gather/native-output buffers; copying is disabled, use one caller at a time.
struct SiftWorkspace
{
private:
    ubyte[] gray;
    LocalKeypoint[] points;
    float[] descriptors;
    // Prevent callers from injecting aliased scratch through D's implicit
    // memberwise constructor. Only default construction is admitted.
    @disable this(ubyte[] pixels,LocalKeypoint[] keypoints,float[] values);
public:
    /// Do not copy mutable scratch; pass the workspace by ref.
    @disable this(this);
    /++ Report retained explicit working payload; excludes native temporary pyramids.
    Returns: Bytes of reusable gather and native-output arrays, O(1).
    +/
    size_t payloadBytes() const scope pure nothrow @nogc
    { return gray.length+points.length*LocalKeypoint.sizeof+descriptors.length*float.sizeof; }
}

version(ImageryOpenCV)
{
    private extern(C) uint imagery_sift_version() nothrow @nogc @system;
    private extern(C) int imagery_sift_extract(const(ubyte)* pixels,int width,int height,
        size_t capacity,LocalKeypoint* output,float* descriptors,size_t* written) nothrow @nogc @system;

    // Narrow FFI boundary. Arrays and int dimensions are checked here as well as
    // by C; all buffers remain alive, C borrows synchronously and cannot retain.
    private uint nativeVersion() @trusted nothrow @nogc { return imagery_sift_version(); }
    private int extract(scope const(ubyte)[] pixels,size_t w,size_t h,
        scope LocalKeypoint[] points,scope float[] descriptors,out size_t written) @trusted nothrow @nogc
    {
        written=0;
        if(w<8||h<8||w>16384||h>16384||w*h!=pixels.length||
            !points.length||points.length>4096||descriptors.length!=points.length*128)return 1;
        return imagery_sift_extract(pixels.ptr,cast(int)w,cast(int)h,points.length,
            points.ptr,descriptors.ptr,&written);
    }
}

/++
Gather a checked one-plane ROI and extract an independent immutable SIFT snapshot.
u8 is used directly; normalized f32 is rounded by floor(255*v+.5). No gamma,
channel-role, alpha or NoData inference. All ROI samples must be valid; masks
with holes are rejected because partial descriptor support is not admitted.

The ROI is an independently extracted image, not a crop of a full-image feature
set: borders, octave phase and global top-N can differ. Published keypoints use
full-source coordinates. Native 3-layer SIFT uses contrast .04, edge 10, sigma
1.6 and standard first-octave upsampling; recipe identity includes native version.
Points sort by response descending, then y/x/size/orientation, and truncate at cap.
Complexity is native SIFT's pyramid plus O(pixels) gather and O(points*128) copies.

Reusable arrays grow only when required. Their complete retained payload must
fit maxWorkBytes; immutable copies fit maxResultBytes. Native pyramid allocations
are outside this D payload budget, indirectly capped by maxPixels. Cancellation
is checked per gathered row and before/after the synchronous native call, never
inside it. Native failures become backendFailure. D Errors/callback exceptions
propagate. All failures leave output unchanged; workspace may have been reused.

Params:
 source = Single-plane u8 or finite f32 in [0,1], any checked raster layout.
 roi = Nonempty independent source region, width/height 8..16384.
 parameters = Pixel and feature caps; no implicit unlimited default pixel budget.
 limits = Explicit D work/result payload caps and synchronous cancellation.
 workspace = Single-caller reusable gather and bridge arrays; never retained by result.
 output = Atomically replaced with a source-independent immutable feature snapshot.
 validity = Absent or full-source one-plane u8; every ROI value must be nonzero.
Returns: Success, or invalidRequest/invalidSample/budgetExceeded/cancelled/backendUnavailable/backendFailure.
+/
MatchStatus trySiftOwned(T)(scope RasterView!T source,Region2D roi,SiftParameters parameters,
    scope MatchLimits limits,ref SiftWorkspace workspace,ref LocalFeatures output,
    scope RasterView!ubyte validity=RasterView!ubyte.init)
if(is(T==ubyte)||is(T==float))
{
    if(source.planeCount!=1||!source.width||!source.height||
        roi.x>source.width||roi.y>source.height||roi.width>source.width-roi.x||
        roi.height>source.height-roi.y||roi.width<8||roi.height<8||roi.width>16384||roi.height>16384||
        source.width>(1UL<<30)||source.height>(1UL<<30)||
        !parameters.maxFeatures||parameters.maxFeatures>4096||
        (validity.planeCount&&(validity.planeCount!=1||validity.width!=source.width||validity.height!=source.height)))
        return MatchStatus.failure(MatchError.invalidRequest);
    const pixels=roi.width*roi.height,n=parameters.maxFeatures;
    import std.algorithm : max;
    const graySize=max(pixels,workspace.gray.length),pointSize=max(n,workspace.points.length);
    const descriptorSize=max(n*128,workspace.descriptors.length);
    const work=graySize+pointSize*LocalKeypoint.sizeof+descriptorSize*float.sizeof;
    if(pixels>parameters.maxPixels||work>limits.maxWorkBytes||n*(LocalKeypoint.sizeof+512)+1024>limits.maxResultBytes)
        return MatchStatus.failure(MatchError.budgetExceeded);
    if(stopped(limits))return MatchStatus.failure(MatchError.cancelled);
    version(ImageryOpenCV)
    {
        if(workspace.gray.length<pixels)workspace.gray=new ubyte[pixels];
        if(workspace.points.length<n)workspace.points=new LocalKeypoint[n];
        if(workspace.descriptors.length<n*128)workspace.descriptors=new float[n*128];
        foreach(y;0..roi.height)
        {
            if(stopped(limits))return MatchStatus.failure(MatchError.cancelled);
            foreach(x;0..roi.width)
            {
                T value;
                if(!source.trySample(0,roi.x+x,roi.y+y,value))return MatchStatus.failure(MatchError.invalidSample);
                if(validity.planeCount)
                {
                    ubyte v;
                    if(!validity.trySample(0,roi.x+x,roi.y+y,v)||v==0)
                        return MatchStatus.failure(MatchError.invalidSample);
                }
                static if(is(T==float))
                {
                    if(!isFinite(value)||value<0||value>1)return MatchStatus.failure(MatchError.invalidSample);
                    workspace.gray[y*roi.width+x]=cast(ubyte)floor(value*255.0+.5);
                }
                else workspace.gray[y*roi.width+x]=value;
            }
        }
        size_t written;
        if(stopped(limits))return MatchStatus.failure(MatchError.cancelled);
        const status=extract(workspace.gray[0..pixels],roi.width,roi.height,
            workspace.points[0..n],workspace.descriptors[0..n*128],written);
        if(stopped(limits))return MatchStatus.failure(MatchError.cancelled);
        if(status!=0||written>n)return MatchStatus.failure(MatchError.backendFailure);
        foreach(ref p;workspace.points[0..written]){p.x+=roi.x;p.y+=roi.y;}
        const v=nativeVersion();
        const recipe="opencv-sift-"~to!string(v)~"-n3-c04-e10-s16-u8-unit-v1";
        return tryLocalFeaturesOwned(workspace.points[0..written],workspace.descriptors[0..written*128],
            roi,recipe,limits,output);
    }
    else return MatchStatus.failure(MatchError.backendUnavailable);
}

/// Prepare explicit limits and keep default snapshots distinct from an extracted empty image.
@safe unittest
{
    SiftParameters parameters;
    parameters.maxPixels=512*512;
    SiftWorkspace workspace;
    LocalFeatures features;
    auto limits=MatchLimits(1_000_000,2_000_000);
    assert(!features.initialized&&workspace.payloadBytes==0);
    // Invalid source is rejected through the same public UFCS entry point in every configuration.
    assert(RasterView!ubyte.init.trySiftOwned(Region2D(0,0,8,8),parameters,
        limits,workspace,features).hasError);
}
