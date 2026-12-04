/++
Evaluate repeated scalar-image features into reusable float32 planes. Prepare
`Float32FeatureWorker`, then pass a raster plane window containing the
requested tile and its complete neighboring border. Read or copy the borrowed
`FeaturePlanes32` before the next successful evaluation or preparation.

Notes:
Prepared scalar-image feature evaluation with float32 output planes.
 Input windows are borrowed from raster-d's scoped data-plane API. The caller
 supplies the complete halo, including its chosen source-edge extension.
 Default preparation reads/computes float64; source storage may be float32 or
 float64. prepareGaussian32 explicitly selects approximate float32 Gaussian
 arithmetic on clean normalized support. Conversion to float32 is explicit.
 This opt-in API does not change Engine's float64
 cache/output contract. RGB callers supply color-d-derived linear luminance.
+/
module imagery.analysis.feature_worker32;

public import imagery.analysis.feature_regions : Feature;
import imagery.result : Result;
import imagery.analysis.feature_regions : Sample, Point, Value,
    describeTileKernel, evaluate, usesLocalMoments, fromLocalMoments;
public import imagery.analysis.feature_parameters;
import imagery.analysis.feature_contracts : fixedParameters;
import imagery.analysis.feature_structure : StructuralOptions, prepareGabor,
    GaborMember, squareMorphologyRadius, evaluateSquareMorphologyInto;
import imagery.analysis.window_kernels : WindowMoments, evaluateWindows;
import imagery.analysis.path_kernels : PathWorkspace, evaluatePathsInto;
import imagery.analysis.feature_output32 : PlaneOutput = Float32TileOutput;
import imagery.analysis.row_kernels : RowKernelScratch,basicRowFeature,structuralRowFeature;
import raster.data_plane : RasterPlaneWindow;
import raster.region : Region2D;
import std.algorithm : min, max;
import std.math : isFinite, sqrt, ceil;

@safe:

/// Declared numeric meaning; .init is the raw scalar domain. Luminance-only
/// families require linearLuminance. Gaussian32 requires a dimensionless domain.
enum FeaturePlaneDomain : ubyte {
    /// Raw measurements in caller-selected units; default strict arithmetic.
    scalar,
    /// Dimensionless linear luminance, required to remain in [0,1].
    linearLuminance,
    /// Dimensionless scalar normalized to characteristic scale 1. Nominal
    /// [0,1] values admit explicitly selected unit-domain arithmetic; outliers
    /// keep the complete strict fallback. This is not arbitrary raw units.
    normalizedScalar
}

/// Luminance-specific heuristics require an explicit luminance working domain.
unittest
{
    Float32FeatureWorker worker;
    worker.prepare(Feature.shadowCandidate,32,32,FeaturePlaneDomain.linearLuminance);
    assert(worker.halo==3);
}

/++
 Why a feature evaluation failed. A failed call reports the error before changing published buffers. Individual missing or unrepresentable samples use the result masks.
+/
enum FeatureWorkerError : ubyte
{
    /++ Required preparation has not completed. +/
    notPrepared,
    /++ The requested pixel rectangle is empty or outside the source extent. +/
    invalidRegion,
    /++ The validity/mask extent or plane count is invalid. +/
    invalidMask,
    /++ A sample violates the declared linear-luminance domain. +/
    invalidLuminance
}

/// An empty worker reports a detectable failure and initializes the out result.
unittest
{
    Float32FeatureWorker worker;
    RasterPlaneWindow!double empty;
    FeaturePlanes32 result;
    const status=worker.tryEvaluate(empty,Region2D(0,0,1,1),result);
    assert(status.hasError && status.error()==FeatureWorkerError.notPrepared);
    assert(result.validity.length==0);
}

/// Borrowed SoA result, valid until the worker's next successful evaluation or
/// prepare. `.init` is empty, not success. Invalid sample channels are zero.
/// A finite double result whose float conversion is nonfinite has validity=0
/// and rangeFailure=1. Underflow to zero is normal float32 quantization;
/// orientationValid is cleared when strength rounds to zero. Ignore direction
/// whenever its mask is zero. Input must not alias these worker-owned buffers.
struct FeaturePlanes32
{
    /// Output width in pixels; sample (x,y) has index y*width+x.
    size_t width;
    /// Output height in pixels; sample (x,y) has index y*width+x.
    size_t height;
    /// The descriptor's three numeric channels, separately stored as float32.
    const(float)[][3] channels;
    /// One for valid, representable samples; zero otherwise.
    const(ubyte)[] validity;
    /// One for a defined direction with nonzero float32 strength.
    const(ubyte)[] orientationValid;
    /// One for a valid mathematical result lost to float32 overflow.
    const(ubyte)[] rangeFailure;
    /// Input sample size, 4 or 8 bytes, for the selected working-plane type.
    size_t inputSampleBytes;

/++
 Copy the finished tile into larger frame arrays that you own, so that several tiles together make a full image.
 The copy is exact: values and masks are copied bit by bit, with no conversion and no allocation. The destination arrays must be separate from the tile and from each other. The frame height follows from the length of `valid` divided by `frameWidth`. If the sizes do not fit, the function returns `false` before it writes anything. Pixels of the frame outside `target` stay unchanged.

     Params:
      frameWidth = Width of the destination frame in samples (the row stride).
      target = Rectangle in the frame where this tile goes.
      channels = Three destination planes of float32 values, each as large as the frame.
      valid = Destination frame for the validity mask (1 = the pixel has a representable value).
      oriented = Destination frame for the orientation mask (1 = the direction is defined and the strength is not zero).
      range = Destination frame for the range-failure mask (1 = a valid result was lost because it does not fit into float32).

     Returns:
 `true` after a complete copy; `false`, with nothing written, if the extents or buffers do not fit.
+/
    bool tryCopyTo(size_t frameWidth,Region2D target,scope float[][3] channels,
        scope ubyte[] valid,scope ubyte[] oriented,scope ubyte[] range) const nothrow @nogc
    {
        if(!width||!height||width>size_t.max/height||!frameWidth||valid.length%frameWidth||
            target.width!=width||target.height!=height||target.x>frameWidth||width>frameWidth-target.x)
            return false;
        const frameHeight=valid.length/frameWidth,count=width*height;
        if(target.y>frameHeight||height>frameHeight-target.y||
            validity.length!=count||orientationValid.length!=count||rangeFailure.length!=count||
            oriented.length!=valid.length||range.length!=valid.length)return false;
        foreach(c;0..3)if(this.channels[c].length!=count||channels[c].length!=valid.length)return false;
        foreach(y;0..height) {
            const a=(target.y+y)*frameWidth+target.x,b=y*width;
            foreach(c;0..3)channels[c][a..a+width]=this.channels[c][b..b+width];
            valid[a..a+width]=validity[b..b+width];oriented[a..a+width]=orientationValid[b..b+width];
            range[a..a+width]=rangeFailure[b..b+width];
        }
        return true;
    }

    /// Checked tile placement leaves all other frame samples intact.
    unittest
    {
        float[2] pixels=[.25f,.75f];ubyte[2] yes=[1,1],no=[0,0];
        FeaturePlanes32 source;source.width=2;source.height=1;
        foreach(ref c;source.channels)c=pixels[];
        source.validity=yes[];source.orientationValid=no[];source.rangeFailure=no[];
        float[][3] frame;foreach(ref c;frame){c=new float[12];c[]=17;}
        auto valid=new ubyte[12],axis=new ubyte[12],range=new ubyte[12];
        assert(source.tryCopyTo(4,Region2D(1,1,2,1),frame,valid,axis,range));
        assert(frame[0][4]==17&&frame[0][5]==.25f&&frame[0][6]==.75f&&frame[0][7]==17&&valid[5]==1);
        const prior=frame[0].dup;
        assert(!source.tryCopyTo(4,Region2D(3,1,2,1),frame,valid,axis,range));
        assert(frame[0]==prior);
    }
}

/// Empty results are detectable without guessing from a numeric channel.
unittest
{
    FeaturePlanes32 result;
    assert(result.width==0 && result.channels[0].length==0 && result.validity.length==0);
}

private struct Settings
{
    LocalStatisticsParams statistics;
    PathMorphologyParams paths;
    RidgeParams ridge;
    LineResponseParams line;
    GaborParams gabor;
    double shadowCeiling=.15;
    bool gaussian32;
}

private struct PlaneReader(T)
{
    const RasterPlaneWindow!T input;
    const(ubyte)[] finite;
    size_t left,top,stride;
    int x,y;
    this(return scope const RasterPlaneWindow!T input,return scope const(ubyte)[] finite,
        size_t left,size_t top,size_t stride,int x,int y) nothrow @nogc
    {
        this.input=input;this.finite=finite;this.left=left;this.top=top;
        this.stride=stride;this.x=x;this.y=y;
    }
    Point opCall(int dx,int dy) const scope nothrow @nogc
    {
        const sx=cast(size_t)(x+dx),sy=cast(size_t)(y+dy);
        if(!finite[sy*stride+sx])return Point.init;
        return Point(cast(double)input.load(left+sx,top+sy),true);
    }
}

/// Noncopyable, serial worker with explicitly prepared capacity. `.init` is
/// unprepared. prepare allocates once for a selected family and capacities
/// 1..256 per axis; successful evaluation is @nogc/nothrow and reuses scratch.
/// Inputs must stay stable during the call and must not alias worker outputs.
/// Supports tile features except encoded-RGB-only oklab/clipping/underexposure/
/// visibility and dedicated global/fitted/CLAHE operations. Other RGB-only
/// descriptors accept an explicitly prepared linear-luminance working plane.
struct Float32FeatureWorker
{
    @disable this(this);
    private bool ready;
    private Feature selected;
    private FeaturePlaneDomain domain;
    private size_t maxWidth,maxHeight,requiredHalo;
    private Settings settings;
    private StructuralOptions shapes;
    private string parameterText;
    private float[][3] planes;
    private ubyte[] valid,oriented,range,finite;
    private double[] pathValues;
    private WindowMoments[] moments;
    private Point[] morphologyRows,morphologyIntermediate;
    private PathWorkspace path;
    private RowKernelScratch rows;
    private int morphologyRadius;

/++
 Set up the worker to compute one feature with its default settings, for images of one size.
 Preparation allocates the memory once; later calls reuse it. If the settings are invalid, an `Exception` is thrown and the earlier setup and its results stay as they were. It also throws if the feature, input domain or size is unsupported, or if memory runs out.

          Params:
           feature = Which measurement to compute, for example `gradient` or `ridge`.
           width = Width of the images that later calls will process, in pixels.
           height = Height of the images that later calls will process, in pixels.
           inputDomain = What the input values mean: raw `scalar` measurements, values already normalized to [0, 1], or linear luminance.

     Throws:
     Exception if the feature, numeric domain, shape or typed settings are unsupported, including allocation failures that propagate from preparation.
+/
    void prepare(Feature feature,size_t width,size_t height,
        FeaturePlaneDomain inputDomain=FeaturePlaneDomain.scalar)
    { configure(feature,width,height,inputDomain,Settings.init); }

/++
 Set up the worker for a fast Gaussian blur over a 3×3 neighborhood, computed in float32.
 The result differs from the exact double-precision filter by at most three times the float32 rounding step, but it is faster. It applies only where the whole neighborhood is valid and the values lie in [0, 1]. At missing pixels, signed zeros or wider supports the exact method is used. The normal `prepare` always uses the exact method. The input must be normalized to [0, 1] or be linear luminance; raw scalar values are rejected. Throws an `Exception` for a raw scalar domain.

     Params:
      width = Width of the images that later calls will process, in pixels.
      height = Height of the images that later calls will process, in pixels.
      inputDomain = What the input values mean; must be `normalizedScalar` or `linearLuminance`.

     Throws:
     Exception for Gaussian32 requires an explicitly dimensionless working domain.
+/
    void prepareGaussian32(size_t width,size_t height,
        FeaturePlaneDomain inputDomain=FeaturePlaneDomain.normalizedScalar)
    {
        if(inputDomain==FeaturePlaneDomain.scalar)
            throw new Exception("Gaussian32 requires an explicitly dimensionless working domain");
        Settings s;s.gaussian32=true;configure(Feature.gaussian,width,height,inputDomain,s);
    }

    /// A caller explicitly chooses float32 Gaussian arithmetic.
    @safe unittest
    {
        import imagery.analysis.feature_regions : describeTileFeature;
        import std.exception : assertThrown;
        Float32FeatureWorker worker;worker.prepareGaussian32(width:16,height:8);
        assert(worker.halo==1&&worker.parameters!=describeTileFeature(Feature.gaussian).parameters);
        assert(worker.scratchBytes<8*1024*1024);
        const prior=worker.parameters;
        assertThrown(worker.prepareGaussian32(8,8,FeaturePlaneDomain.scalar));
        assert(worker.parameters==prior);
    }

/++
 Set up the worker for a feature that looks at a square window around each pixel (local statistics, range, normalization, darkness), with a window size of your own.
 Throws an `Exception` if the feature does not use window settings.

     Params:
      feature = Which measurement to compute, for example `gradient` or `ridge`.
      width = Width of the images that later calls will process, in pixels.
      height = Height of the images that later calls will process, in pixels.
      parameters = Window radius and the minimum number of usable pixels in it.
      inputDomain = What the input values mean: raw `scalar` measurements, values already normalized to [0, 1], or linear luminance.

     Throws:
     Exception for Feature does not use local parameters.
+/
    void prepare(Feature feature,size_t width,size_t height,LocalStatisticsParams parameters,
        FeaturePlaneDomain inputDomain=FeaturePlaneDomain.scalar)
    {
        parameters.validate();
        if(!isLocal(feature))throw new Exception("Feature does not use local parameters");
        Settings s;s.statistics=parameters;configure(feature,width,height,inputDomain,s);
    }

/++
 Set up the worker for a feature that follows paths through the pixels, with a path length and a sideways step of your own.
 Throws an `Exception` if the feature does not use path settings.

     Params:
      feature = Which measurement to compute, for example `gradient` or `ridge`.
      width = Width of the images that later calls will process, in pixels.
      height = Height of the images that later calls will process, in pixels.
      parameters = Path length in pixels and the largest sideways step between two path pixels.
      inputDomain = What the input values mean: raw `scalar` measurements, values already normalized to [0, 1], or linear luminance.

     Throws:
     Exception for Feature does not use path parameters.
+/
    void prepare(Feature feature,size_t width,size_t height,PathMorphologyParams parameters,
        FeaturePlaneDomain inputDomain=FeaturePlaneDomain.scalar)
    {
        parameters.validate();
        if(!isPath(feature))throw new Exception("Feature does not use path parameters");
        Settings s;s.paths=parameters;configure(feature,width,height,inputDomain,s);
    }

/++
 Set up the worker for ridge detection, with the range of across-line radii of your own.
 Throws an `Exception` if the feature does not use ridge settings.

     Params:
      feature = Which measurement to compute, for example `gradient` or `ridge`.
      width = Width of the images that later calls will process, in pixels.
      height = Height of the images that later calls will process, in pixels.
      parameters = Smallest and largest radius across the line, in pixels.
      inputDomain = What the input values mean: raw `scalar` measurements, values already normalized to [0, 1], or linear luminance.

     Throws:
     Exception for Feature does not use ridge parameters.
+/
    void prepare(Feature feature,size_t width,size_t height,RidgeParams parameters,
        FeaturePlaneDomain inputDomain=FeaturePlaneDomain.scalar)
    {
        parameters.validate();
        if(feature!=Feature.ridge)throw new Exception("Feature does not use ridge parameters");
        Settings s;s.ridge=parameters;configure(feature,width,height,inputDomain,s);
    }

/++
 Set up the worker for line detection, with your own radii across the line and along it.
 Throws an `Exception` if the feature does not use line settings.

     Params:
      feature = Which measurement to compute, for example `gradient` or `ridge`.
      width = Width of the images that later calls will process, in pixels.
      height = Height of the images that later calls will process, in pixels.
      parameters = Radii across the line and along it, in pixels.
      inputDomain = What the input values mean: raw `scalar` measurements, values already normalized to [0, 1], or linear luminance.

     Throws:
     Exception for Feature does not use line parameters.
+/
    void prepare(Feature feature,size_t width,size_t height,LineResponseParams parameters,
        FeaturePlaneDomain inputDomain=FeaturePlaneDomain.scalar)
    {
        parameters.validate();
        if(feature!=Feature.lineResponse)throw new Exception("Feature does not use line parameters");
        Settings s;s.line=parameters;configure(feature,width,height,inputDomain,s);
    }

/++
 Set up the worker for Gabor texture filters, with wavelengths and angles of your own. The filter weights are calculated once and shared by all later tiles.
 Throws an `Exception` if the feature does not use Gabor settings.

     Params:
      feature = Which measurement to compute, for example `gradient` or `ridge`.
      width = Width of the images that later calls will process, in pixels.
      height = Height of the images that later calls will process, in pixels.
      parameters = Two wavelengths in pixels, four angles, and the size of the filter envelope.
      inputDomain = What the input values mean: raw `scalar` measurements, values already normalized to [0, 1], or linear luminance.

     Throws:
     Exception for Feature does not use Gabor parameters.
+/
    void prepare(Feature feature,size_t width,size_t height,GaborParams parameters,
        FeaturePlaneDomain inputDomain=FeaturePlaneDomain.scalar)
    {
        parameters.validate();
        if(!isGabor(feature))throw new Exception("Feature does not use Gabor parameters");
        Settings s;s.gabor=parameters;configure(feature,width,height,inputDomain,s);
    }

/++
 Set up the worker for shadow detection, with a window and a brightness limit of your own. The feature accepts RGB images only.
 Throws an `Exception` if the feature does not use shadow settings.

     Params:
      feature = Which measurement to compute, for example `gradient` or `ridge`.
      width = Width of the images that later calls will process, in pixels.
      height = Height of the images that later calls will process, in pixels.
      parameters = Window for the local statistics and the brightness ceiling, above 0 and at most 1; pixels brighter than the ceiling are not shadows.
      inputDomain = What the input values mean: raw `scalar` measurements, values already normalized to [0, 1], or linear luminance.

     Throws:
     Exception for Feature does not use shadow parameters.
+/
    void prepare(Feature feature,size_t width,size_t height,ShadowParams parameters,
        FeaturePlaneDomain inputDomain=FeaturePlaneDomain.linearLuminance)
    {
        parameters.validate();
        if(feature!=Feature.shadowCandidate)throw new Exception("Feature does not use shadow parameters");
        Settings s;s.statistics=parameters.window;s.shadowCeiling=parameters.luminanceCeiling;
        configure(feature,width,height,inputDomain,s);
    }

/++
 Tell how many extra pixels around a tile the worker needs to compute it. Supply this border in the input window. Near the image edge you decide how to fill it (for example by repeating the edge pixels).

     Returns:
 Border width in pixels on each side of the tile.
+/
    @property size_t halo() const nothrow @nogc { return requiredHalo; }
    package @property size_t bytePathRuns() const nothrow @nogc {return path.byteRuns;}
/++
 Tell which feature the worker is set up for.

     Returns:
 The feature chosen in `prepare`; meaningful only after a successful `prepare`.
+/
    @property Feature feature() const nothrow @nogc { return selected; }
/++
     Parameter identity matching the float64 engine; storage is explicitly
          float32 through this worker/result type. No source-data cache is owned.

     Returns:
     Canonical parameters identifying the prepared computation.
    +/
    @property string parameters() const nothrow @nogc { return parameterText; }
/++
 Tell how much memory the worker holds for its output planes, masks and working arrays. Metadata, allocator overhead and the shared Gabor table are not counted.

     Returns:
 Reusable working memory in bytes.
+/
    @property size_t scratchBytes() const nothrow @nogc
    {
        size_t bytes=finite.length+valid.length+oriented.length+range.length+
            pathValues.length*double.sizeof+moments.length*WindowMoments.sizeof+
            (morphologyRows.length+morphologyIntermediate.length)*Point.sizeof+path.bytes+rows.bytes;
        foreach(p;planes)bytes+=p.length*float.sizeof;
        bytes+=shapes.gabor.length*GaborMember.sizeof;
        foreach(ref member;shapes.gabor)
            bytes+=(member.realWeights.length+member.imaginaryWeights.length)*double.sizeof;
        return bytes;
    }

    private static bool isLocal(Feature f) nothrow @nogc {
        return f==Feature.localStatistics || f==Feature.localNormalization ||
            f==Feature.dynamicRange || f==Feature.relativeDarkness || f==Feature.shadowCandidate;
    }
    private static bool isPath(Feature f) nothrow @nogc {return f==Feature.pathOpening || f==Feature.pathClosing;}
    private static bool isGabor(Feature f) nothrow @nogc {
        return f==Feature.gabor || (f>=Feature.gaborFine0 && f<=Feature.gaborCoarse135);
    }

    private void configure(Feature f,size_t width,size_t height,FeaturePlaneDomain inputDomain,Settings s)
    {
        if(!width || !height || width>256 || height>256 || inputDomain>FeaturePlaneDomain.max ||
            cast(size_t)f>cast(size_t)Feature.max)
            throw new Exception("Invalid feature worker capacity or domain");
        if(f==Feature.oklab || f==Feature.clipping || f==Feature.underexposure || f==Feature.visibility ||
            f==Feature.distribution || f==Feature.normalizedLuminance || f==Feature.exposureMatched || f==Feature.clahe)
            throw new Exception("Feature needs its encoded-RGB or dedicated interface");
        const descriptor=describeTileKernel(f);
        if(descriptor.rgbOnly && inputDomain!=FeaturePlaneDomain.linearLuminance)
            throw new Exception("Feature requires a linear-luminance working plane");
        Float32FeatureWorker candidate;
        candidate.selected=f;candidate.domain=inputDomain;candidate.maxWidth=width;candidate.maxHeight=height;
        candidate.settings=s;candidate.shapes.ridge=s.ridge;candidate.shapes.line=s.line;
        size_t halo=descriptor.halo;
        if(isLocal(f))halo=s.statistics.radius;
        else if(isPath(f))halo=(s.paths.length-1)*max(1u,s.paths.lateralStep);
        else if(f==Feature.ridge)halo=s.ridge.lastRadius;
        else if(f==Feature.lineResponse)halo=s.line.across.lastRadius+s.line.alongRadius;
        else if(isGabor(f)) {
            const index=f==Feature.gabor?1:(f-Feature.gaborFine0)/4;
            halo=cast(size_t)ceil(s.gabor.wavelengths[index]*s.gabor.supportRatio);
            if(s.gabor!=GaborParams.init)candidate.shapes.gabor=prepareGabor(s.gabor);
        }
        candidate.requiredHalo=halo;
        const area=width*height,wide=width+2*halo,tall=height+2*halo;
        foreach(ref p;candidate.planes)p=new float[area];
        candidate.valid=new ubyte[area];candidate.oriented=new ubyte[area];candidate.range=new ubyte[area];
        candidate.finite=new ubyte[wide*tall];
        if(basicRowFeature(f))candidate.rows.reserve(width,height,1,0,f==Feature.median||s.gaussian32,s.gaussian32);
        else if(structuralRowFeature(f))candidate.rows.reserve(width,height,halo,4);
        if(isLocal(f))candidate.moments=new WindowMoments[(height+2*s.statistics.radius)*width];
        candidate.morphologyRadius=squareMorphologyRadius(f);
        if(candidate.morphologyRadius) {
            const r=candidate.morphologyRadius;
            candidate.morphologyRows=new Point[(width+2*r)*(height+4*r)];
            candidate.morphologyIntermediate=new Point[(width+2*r)*(height+2*r)];
        }
        if(isPath(f) && s.paths.length>1) {
            candidate.path.reserve(width,height,s.paths,true);candidate.pathValues=new double[area];
        }
        candidate.parameterText=parameterIdentity(f,s);
        candidate.ready=true;
        import std.algorithm.mutation : move;
        move(candidate,this);
    }

    private static string parameterIdentity(Feature f,Settings s)
    {
        import std.format : format;
        if(f==Feature.gaussian&&s.gaussian32)
            return "kernel=binomial-3x3;arithmetic=float32-separable;clean-support=finite-valid-unit;absolute-error=3*float32-epsilon;fallback=strict-float64;border=clamp";
        if(isLocal(f) && (s.statistics!=LocalStatisticsParams.init || (f==Feature.shadowCandidate && s.shadowCeiling!=.15)))
            return format!"radius=%s;minimum-valid=%s;variance=population;border=clamp;windows=unit-sums-or-centered-welford-v3"(
                s.statistics.radius,s.statistics.minimumValid)~
                (f==Feature.shadowCandidate?format!";luminance-ceiling=%.17g"(s.shadowCeiling):"");
        if(isPath(f) && s.paths!=PathMorphologyParams.init)
            return format!"element=axis-monotonic-path;length=%s;lateral-step=%s;border=clamp"(s.paths.length,s.paths.lateralStep);
        if(f==Feature.ridge && s.ridge!=RidgeParams.init)
            return format!"radii=%s..%s;angles-deg=0,45,90,135;along=1;across=opposite-radius;aggregate=max-positive;ties=first-radius-angle;border=clamp"(
                s.ridge.firstRadius,s.ridge.lastRadius);
        if(f==Feature.lineResponse && s.line!=LineResponseParams.init)
            return format!"radii=%s..%s;angles-deg=0,45,90,135;along=%s;across=opposite-radius;along-reduce=min;aggregate=max-positive;ties=first-radius-angle;border=clamp"(
                s.line.across.firstRadius,s.line.across.lastRadius,2*s.line.alongRadius+1);
        if(isGabor(f) && s.gabor!=GaborParams.init)
            return format!"wavelengths=%.17g,%.17g;angles-rad=%.17g,%.17g,%.17g,%.17g;sigma-ratio=%.17g;support-ratio=%.17g;aggregate=max;ties=first-wavelength-angle;border=clamp"(
                s.gabor.wavelengths[0],s.gabor.wavelengths[1],s.gabor.angles[0],s.gabor.angles[1],
                s.gabor.angles[2],s.gabor.angles[3],s.gabor.sigmaRatio,s.gabor.supportRatio);
        return fixedParameters(f);
    }

/++
 Compute the prepared feature for one tile and return the result as float32 planes.
 The input is a window of a raster that already contains the tile plus the border given by `halo`. Rows and samples may be stored with negative strides. An optional mask of the same size marks valid pixels (nonzero = valid). Non-finite samples count as missing. For a linear-luminance input, finite values outside [0, 1] are an error (`invalidLuminance`).

 If the call fails, `result` is reset to `.init`; the buffers of the last successful result stay unchanged. A successful call allocates nothing. Read or copy the result before the next call.

     Params:
      input = Window of float or double samples, with the border already included. Borrowed during the call.
      core = The tile to compute, in coordinates relative to the window; the border lies around it.
      result = Output: the computed planes and masks; borrowed from the worker, valid until its next evaluation or preparation.
      mask = Optional byte mask with the same size as the window; nonzero marks a valid pixel.

     Returns:
 Success, or a `FeatureWorkerError` that names the failure.
+/
    Result!(void, FeatureWorkerError) tryEvaluate(T)(scope ref const RasterPlaneWindow!T input,
        Region2D core,out FeaturePlanes32 result,
        scope const RasterPlaneWindow!ubyte mask=RasterPlaneWindow!ubyte.init) nothrow @nogc
    if(is(T==float) || is(T==double))
    {
    alias R = Result!(void, FeatureWorkerError);
        if(!ready)return R.failure(FeatureWorkerError.notPrepared);
        if(core.empty || core.width>maxWidth || core.height>maxHeight ||
            core.x>input.width || core.y>input.height || core.width>input.width-core.x || core.height>input.height-core.y ||
            core.x<requiredHalo || core.y<requiredHalo ||
            input.width-core.x-core.width<requiredHalo || input.height-core.y-core.height<requiredHalo)
            return R.failure(FeatureWorkerError.invalidRegion);
        if(mask.width || mask.height) {
            if(mask.width!=input.width || mask.height!=input.height)return R.failure(FeatureWorkerError.invalidMask);
            return evaluateTile!(T,true)(input,core,result,mask);
        }
        return evaluateTile!(T,false)(input,core,result,mask);
    }

    /// Keep the raster borrow inside its synchronous callback; the result
    /// refers only to the worker's own output arrays.
    unittest
    {
        import raster : RasterView,withPlane;
        static bool processTile(scope ref const RasterView!double view,
            ref Float32FeatureWorker worker,Region2D core,
            out FeaturePlanes32 result,out Result!(void,FeatureWorkerError) status) nothrow @nogc
        {
            return withPlane(view,0,(scope ref const RasterPlaneWindow!double input) @safe nothrow @nogc {
                status=worker.tryEvaluate(input,core,result);
            });
        }
        RasterView!double empty;
        Float32FeatureWorker worker;
        FeaturePlanes32 result;Result!(void,FeatureWorkerError) status;
        assert(!processTile(empty,worker,Region2D(0,0,1,1),result,status));
        assert(status.isEmpty && result.validity.length==0);
    }

    private Result!(void, FeatureWorkerError) evaluateTile(T,bool masked)(scope ref const RasterPlaneWindow!T input,
        Region2D core,out FeaturePlanes32 result,scope const RasterPlaneWindow!ubyte mask) nothrow @nogc
    {
    alias R = Result!(void, FeatureWorkerError);
        const h=requiredHalo,wide=core.width+2*h,tall=core.height+2*h;
        const left=core.x-h,top=core.y-h,count=core.width*core.height;
        const rowFeature=basicRowFeature(selected)||structuralRowFeature(selected);
        bool cleanRows=rowFeature;
        if(rowFeature)finite[0..wide*tall]=1;
        foreach(y;0..tall) {
            const row=input.row(top+y);
            static if(masked)const validRow=mask.row(top+y);
            foreach(x;0..wide) {
                bool available=true;
                double value=0;
                static if(masked)available=validRow.load(left+x)!=0;
                if(available) {
                    value=cast(double)row.load(left+x);
                    available=isFinite(value);
                    if(available && domain==FeaturePlaneDomain.linearLuminance && (value<0 || value>1))
                        return R.failure(FeatureWorkerError.invalidLuminance);
                }
                // Clean rows never consume the mask. Initialize its common
                // all-valid state in bulk; only missing samples need stores.
                if(!rowFeature||!available)finite[y*wide+x]=cast(ubyte)available;
                if(rowFeature) {
                    if(rows.narrowPixels.length)rows.narrowPixels[y*wide+x]=cast(float)value;
                    else rows.pixels[y*wide+x]=value;
                    cleanRows&=available&&value>=0&&value<=1&&!(value==0&&1/value<0);
                }
            }
        }
        auto destination=PlaneOutput(planes,valid,oriented,range,pathValues);
        const reader=PlaneReader!T(input,finite[0..wide*tall],left,top,wide,cast(int)h,cast(int)h);
        if(cleanRows&&basicRowFeature(selected)&&rows.basicLoaded(selected,core.width,core.height,destination)) {}
        else if(cleanRows&&structuralRowFeature(selected)&&rows.structuralLoaded(selected,core.width,core.height,h,shapes,destination)) {}
        else if(isLocal(selected)) {
            const optimized=evaluateWindows(reader,core.width,core.height,settings.statistics.radius,moments,selected==Feature.dynamicRange);
            foreach(y;0..core.height)foreach(x;0..core.width) {
                const i=y*core.width+x;
                const at=PlaneReader!T(input,finite[0..wide*tall],left,top,wide,cast(int)(h+x),cast(int)(h+y));
                const center=at(0,0);
                if(!optimized) {
                    destination.setValue(i,evaluate(selected,false,Sample(center.value,[0,0,0],center.valid),at,
                        settings.statistics,settings.paths,shapes,settings.shadowCeiling));
                    continue;
                }
                const moment=moments[i];
                if(!center.valid || moment.count<settings.statistics.minimumValid || !isFinite(moment.mean) || !isFinite(moment.m2)) {
                    destination.invalidate(i);continue;
                }
                const deviation=sqrt(max(0.0,moment.m2/moment.count));
                if(usesLocalMoments(selected))
                    destination.setValue(i,fromLocalMoments(selected,center.value,moment.mean,deviation,settings.shadowCeiling));
                else if(selected==Feature.dynamicRange) {
                    const value=moment.high-moment.low;
                    destination.setValue(i,Value([value,0,0],isFinite(value),false));
                } else destination.setValue(i,Value([moment.mean,deviation,0],true,false));
            }
        } else if(morphologyRadius)
            evaluateSquareMorphologyInto(selected,cast(int)core.width,cast(int)core.height,reader,
                morphologyRows,morphologyIntermediate,destination);
        else {
            bool complete;
            if(isPath(selected))
                complete=evaluatePathsInto(selected==Feature.pathClosing,core.width,core.height,
                    reader,settings.paths,path,destination);
            if(!complete)foreach(y;0..core.height)foreach(x;0..core.width) {
                const at=PlaneReader!T(input,finite[0..wide*tall],left,top,wide,cast(int)(h+x),cast(int)(h+y));
                const center=at(0,0);
                destination.setValue(y*core.width+x,evaluate(selected,false,
                    Sample(center.value,[0,0,0],center.valid),at,settings.statistics,settings.paths,shapes,settings.shadowCeiling));
            }
        }
        result.width=core.width;result.height=core.height;result.inputSampleBytes=T.sizeof;
        foreach(c;0..3)result.channels[c]=planes[c][0..count];
        result.validity=valid[0..count];result.orientationValid=oriented[0..count];result.rangeFailure=range[0..count];
        return R.success();
    }
}

/// Capacity and parameters are prepared before entering @nogc data callbacks.
unittest
{
    Float32FeatureWorker worker;
    worker.prepare(Feature.ridge,64,64,RidgeParams(2,7));
    assert(worker.halo==7 && worker.scratchBytes<8*1024*1024);
}
