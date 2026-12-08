/++
Turn declared scalar measurements into binary masks or estimate their thresholds.
Start with `tryThresholdOwned`, use `tryEstimateOtsu` for a global cutoff, or
`tryAdaptiveThresholdOwned` for local mean/Gaussian/Sauvola decisions. Import
this module directly; inputs are ordinary typed raster-d views.

Notes:
Owned byte masks have two planes: binary value and independent classification
validity. Optional double adaptive fields contain threshold and validity. Declare
one numeric plane or straight-RGB luminance explicitly; no alpha interpretation
is inferred. Estimation membership, binary application and input availability
are separate masks. See the threshold guide and ADR 0034 for examples and limits.
+/
module imagery.threshold;
import imagery.raster_ops : ImageOperationLimits,RasterImageError,ImageSampleDomain,payload,preflight,allocateRaster,validAt;
import imagery.result : Result,rasterSuccess;
import imagery.threshold_histogram : histogramSplit,OtsuSplit;
import imagery.analysis.window_kernels : WindowMoments,evaluateWindows;
import imagery.convolution : FilterBorder,mapped;
import imagery.gaussian_kernel : gaussianWeights;
import raster : RasterView,WritableRasterView,RasterLease,Region2D,RasterPlaneWindow,withPlane;
import color : SRgbd,LinearSRgbd,toLinear,toXyzD65;
import std.math : isFinite,abs,sqrt,floor,signbit;
import std.algorithm : min,max;
@safe:
private enum supported(T)=is(T==ubyte)||is(T==ushort)||is(T==float)||is(T==double);
private alias Status=Result!(void,RasterImageError);
private enum maxExtent=1UL<<30;

/// Which measurement to classify; `.init` reads one numeric plane.
enum ThresholdSignal : ubyte
{
    /// A declared raw or normalized numeric plane.
    plane,
    /// XYZ-D65 Y from three declared normalized straight linear-RGB components.
    linearLuminance,
    /// Decode three declared normalized straight-sRGB components before XYZ-D65 Y.
    srgbLuminance
}
/// Measurement declaration; `.init` is raw numeric plane zero.
struct ThresholdInput
{
    /// Numeric plane or explicitly declared RGB-luminance signal.
    ThresholdSignal signal=ThresholdSignal.plane;
    /// Plane index used by plane signal only.
    size_t plane;
    /// Raw or normalized plane units; luminance always uses normalized RGB/Y.
    ImageSampleDomain domain=ImageSampleDomain.raw;
    /// Red plane for luminance; distinct from green and blue.
    size_t red=0;
    /// Green plane for luminance.
    size_t green=1;
    /// Blue plane for luminance.
    size_t blue=2;
}
/// Missing/nonfinite/domain-invalid observations; `.init` excludes them.
enum ThresholdMissing : ubyte
{
    /// Emit invalid output or omit unavailable estimation samples; renormalize local support.
    exclude,
    /// Fail when an active classification/estimation needs an unavailable observation.
    reject
}
/// Comparison semantics; `.init` is strict greater-than.
enum ThresholdComparison : ubyte
{
    /// value > lower, or value > the local threshold.
    greater,
    /// value >= lower, or value >= the local threshold.
    greaterEqual,
    /// value < lower, or value < the local threshold.
    less,
    /// value <= lower, or value <= the local threshold.
    lessEqual,
    /// Inside the declared interval with explicit endpoint inclusivity.
    inside,
    /// Complement of inside for valid observations only.
    outside
}
/// Fixed sample-unit predicate; `.init` is value > zero.
struct ThresholdPredicate
{
    /// Single-bound comparison or inside/outside interval.
    ThresholdComparison comparison=ThresholdComparison.greater;
    /// Finite bound in the selected measurement units.
    double lower=0;
    /// Finite upper bound for ranges only, at least lower.
    double upper=0;
    /// Include lower in the interval; ignored for single-bound comparisons.
    bool includeLower=true;
    /// Include upper in the interval; ignored for single-bound comparisons.
    bool includeUpper=true;
}
/// Plane roles of owned masks/fields; `.init` is the value plane.
enum ThresholdPlane : ubyte
{
    /// Byte foreground 0/255, or double threshold in selected measurement units.
    value,
    /// Byte classification validity 0/255, or double field validity 0/1.
    validity
}
/// Histogram range selection; `.init` derives selected finite extrema.
enum OtsuRange : ubyte
{
    /// Discover finite extrema of eligible estimation samples.
    automatic,
    /// Use the supplied finite lower/upper endpoints.
    explicitRange
}
/// Finite values outside an explicit histogram range; `.init` rejects them.
enum OtsuOutside : ubyte
{
    /// Return invalidSample for an eligible finite outlier.
    reject,
    /// Do not count finite outliers.
    exclude,
    /// Count outliers at the nearest range endpoint.
    clamp
}
/// Uniform-bin Otsu policy; `.init` uses 256 bins and observed extrema.
struct OtsuOptions
{
    /// Bin count 2..65536, including for integer inputs; quantization is explicit.
    size_t bins=256;
    /// Observed extrema or explicit sample-unit interval.
    OtsuRange range=OtsuRange.automatic;
    /// Finite explicit lower endpoint, less than upper; ignored for automatic.
    double lower=0;
    /// Finite explicit upper endpoint.
    double upper=1;
    /// Outlier policy for explicit intervals only.
    OtsuOutside outside=OtsuOutside.reject;
    /// Missing/nonfinite/domain-invalid estimation observation policy.
    ThresholdMissing missing=ThresholdMissing.exclude;
}
/// Plain estimation result; `.init` is invalid (zero samples/NaN threshold).
struct OtsuEstimate
{
    /// Winning bin center; constant source observations return their original value.
    double threshold;
    /// Number of eligible, unweighted observations actually counted.
    ulong samples;
    /// Lowest maximizing split bin; zero for a constant source.
    size_t splitBin;
    /// Number of uniform bins used, or zero for a constant source.
    size_t bins;
    /// Actual lower histogram endpoint; constant source uses its sole value.
    double lower;
    /// Actual upper histogram endpoint.
    double upper;
    /// True if no two nonempty histogram classes exist.
    bool degenerate;
}
/// Local estimator; `.init` is arithmetic mean minus offset.
enum AdaptiveThresholdMethod : ubyte
{
    /// Unweighted mean over eligible window observations.
    mean,
    /// Separable sampled Gaussian over eligible observations.
    gaussian,
    /// Mean*(1+k*(populationDeviation/dynamicRange-1))-offset.
    sauvola
}
/// Local estimation policy; `.init` is radius seven, replicate mean, strict >.
struct AdaptiveThresholdOptions
{
    /// Mean, Gaussian or Sauvola estimator.
    AdaptiveThresholdMethod method=AdaptiveThresholdMethod.mean;
    /// Square window radius 0..128; side is 2*radius+1.
    size_t radius=7;
    /// Positive Gaussian sigma <=32 source pixels; used only by gaussian.
    double sigma=1;
    /// Constant subtracted from local statistic, in selected measurement units.
    double offset=0;
    /// Finite nonnegative Sauvola k; used only by sauvola.
    double k=.2;
    /// Finite positive Sauvola R in measurement units; `.init` requires explicit choice.
    double dynamicRange;
    /// Source-view boundary extension, independent of ROI edges.
    FilterBorder border=FilterBorder.replicate;
    /// Scalar outside value in measurement units; only needed for constant support.
    double borderValue=0;
    /// Missing local observations are excluded/renormalized, or rejected explicitly.
    ThresholdMissing missing=ThresholdMissing.exclude;
    /// One of the four single-bound comparisons; ranges are invalid for adaptive masks.
    ThresholdComparison comparison=ThresholdComparison.greater;
}
private struct LocalRecord
{
    WindowMoments moments;
    double scale=0,anchor=0,mass=0;
    bool bad,unit;
}
/// Reusable noncopyable scratch; `.init` is valid and empty. One active call only.
struct ThresholdWorkspace
{
private:
    ulong[] histogram;
    double[] samples,weights,tile;
    WindowMoments[] moments;
    ubyte[] state;
    LocalRecord[] rows;
    long[] keys;
    @disable this(ulong[] a,double[] b,double[] c,ubyte[] d,LocalRecord[] e,long[] f,double[] g,WindowMoments[] h);
public:
    /// Scratch cannot be copied; pass by ref.
    @disable this(this);
    /++ Count all retained scratch, including capacity left after smaller calls.
    Returns: Payload bytes, excluding scalar stack, metadata, allocator/GC overhead.
    +/
    size_t payloadBytes() const scope pure nothrow @nogc
    {return histogram.length*8+(samples.length+weights.length)*8+state.length+rows.length*LocalRecord.sizeof+keys.length*8+tile.length*8+moments.length*WindowMoments.sizeof;}
}
private bool stopped(scope ImageOperationLimits limits)
{return limits.cancelled !is null&&limits.cancelled();}
package(imagery) bool inputValid(ThresholdInput input,size_t channels) pure nothrow @nogc
{
    if(cast(uint)input.signal>ThresholdSignal.max||cast(uint)input.domain>ImageSampleDomain.max)return false;
    if(input.signal==ThresholdSignal.plane)return input.plane<channels;
    return input.red<channels&&input.green<channels&&input.blue<channels&&input.red!=input.green&&input.red!=input.blue&&input.green!=input.blue;
}
private bool missingValid(ThresholdMissing m) pure nothrow @nogc{return cast(uint)m<=ThresholdMissing.max;}
private bool predicateValid(ThresholdPredicate p) pure nothrow @nogc
{return cast(uint)p.comparison<=ThresholdComparison.max&&isFinite(p.lower)&&(p.comparison<ThresholdComparison.inside||(isFinite(p.upper)&&p.upper>=p.lower));}
private bool selected(scope RasterView!ubyte mask,size_t x,size_t y) nothrow @nogc
{return validAt(mask,x,y);}
private Status requestValid(T)(scope RasterView!T source,Region2D roi,ThresholdInput input,scope RasterView!ubyte application,
    scope RasterView!ubyte estimation,scope RasterView!ubyte validity) nothrow @nogc
{
    foreach(mask;[application,estimation,validity]){const status=preflight(source,roi,mask);if(status.hasError)return status;}
    if(source.width>maxExtent||source.height>maxExtent||!inputValid(input,source.planeCount))return Status.failure(RasterImageError.invalidParameter);
    return Status.success();
}
private double maximum(T)() pure nothrow @nogc
{static if(is(T==ubyte)||is(T==ushort))return T.max;else return 1;}
package(imagery) bool measurement(T)(scope RasterView!T source,size_t x,size_t y,ThresholdInput input,out double value) nothrow @nogc
{
    if(input.signal==ThresholdSignal.plane)
    {
        T v;if(!source.trySample(input.plane,x,y,v))return false;value=cast(double)v;
        if(input.domain==ImageSampleDomain.normalized)value/=maximum!T;
        return isFinite(value)&&(input.domain!=ImageSampleDomain.normalized||(value>=0&&value<=1));
    }
    T r,g,b;if(!source.trySample(input.red,x,y,r)||!source.trySample(input.green,x,y,g)||!source.trySample(input.blue,x,y,b))return false;
    return luminance!T(cast(double)r,cast(double)g,cast(double)b,input.signal,value);
}
private bool luminance(T)(double r,double g,double b,ThresholdSignal signal,out double value) pure nothrow @nogc
{
    r/=maximum!T;g/=maximum!T;b/=maximum!T;
    if(!isFinite(r)||!isFinite(g)||!isFinite(b)||r<0||g<0||b<0||r>1||g>1||b>1)return false;
    const rgb=signal==ThresholdSignal.srgbLuminance?SRgbd(r,g,b).toLinear:LinearSRgbd(r,g,b);
    value=rgb.toXyzD65.y;return isFinite(value);
}
private bool decision(double value,ThresholdPredicate p) pure nothrow @nogc
{
    final switch(p.comparison)
    {
        case ThresholdComparison.greater:return value>p.lower;
        case ThresholdComparison.greaterEqual:return value>=p.lower;
        case ThresholdComparison.less:return value<p.lower;
        case ThresholdComparison.lessEqual:return value<=p.lower;
        case ThresholdComparison.inside:case ThresholdComparison.outside:
            const inside=(p.includeLower?value>=p.lower:value>p.lower)&&(p.includeUpper?value<=p.upper:value<p.upper);
            return p.comparison==ThresholdComparison.inside?inside:!inside;
    }
}
private bool applicationAt(scope RasterView!ubyte mask,size_t x,size_t y,out bool apply) nothrow @nogc
{
    ubyte value=255;if(mask.planeCount&&!mask.trySample(0,x,y,value))return false;
    apply=value==255;return value==0||value==255;
}
private bool reserve(ref ThresholdWorkspace w,size_t bins,size_t span,size_t components,size_t width,size_t side,size_t budget,size_t tilePixels=0,size_t momentRecords=0)
{
    size_t sourceBytes,rowBytes;
    if(span&&!payload(span,1,components,8,sourceBytes))return false;
    if(side&&!payload(width,side,1,LocalRecord.sizeof,rowBytes))return false;
    const nh=max(w.histogram.length,bins),ns=max(w.samples.length,sourceBytes/8),nw=max(w.weights.length,side);
    const nf=max(w.state.length,span),nr=max(w.rows.length,rowBytes/LocalRecord.sizeof),nk=max(w.keys.length,side);
    const nt=max(w.tile.length,tilePixels),nm=max(w.moments.length,momentRecords);
    size_t total=0,overlap=0;
    bool add(size_t n,size_t bytes,size_t old)
    {if(n>size_t.max/bytes||n*bytes>size_t.max-total)return false;total+=n*bytes;if(n>old)overlap=max(overlap,old*bytes);return true;}
    if(!add(nh,8,w.histogram.length)||!add(ns,8,w.samples.length)||!add(nw,8,w.weights.length)||!add(nf,1,w.state.length)||
       !add(nr,LocalRecord.sizeof,w.rows.length)||!add(nk,8,w.keys.length)||!add(nt,8,w.tile.length)||!add(nm,WindowMoments.sizeof,w.moments.length)||total>budget||overlap>budget-total)return false;
    if(nh>w.histogram.length)w.histogram=new ulong[nh];if(ns>w.samples.length)w.samples=new double[ns];
    if(nw>w.weights.length)w.weights=new double[nw];if(nf>w.state.length)w.state=new ubyte[nf];
    if(nr>w.rows.length)w.rows=new LocalRecord[nr];if(nk>w.keys.length)w.keys=new long[nk];
    if(nt>w.tile.length)w.tile=new double[nt];if(nm>w.moments.length)w.moments=new WindowMoments[nm];
    return true;
}
// Finite differences are formed before scaling to retain small variations on
// large offsets. Opposite-sign extremes use normalized subtraction instead.
private double difference(double v,double anchor,double scale) pure nothrow @nogc
{const d=v-anchor;return isFinite(d)?d/scale:v/scale-anchor/scale;}
private double restored(double anchor,double shifted,double scale,double low,double high) pure nothrow @nogc
{
    double v=anchor+shifted*scale;
    if(!isFinite(v))v=min(1.,max(-1.,anchor/scale+shifted))*scale;
    return min(high,max(low,v));
}
private double center(double low,double high,size_t bin,size_t bins) pure nothrow @nogc
{
    const f=(bin+.5)/bins;double value=low*(1-f)+high*f;
    if(!isFinite(value)){const scale=max(abs(low),abs(high));value=min(1.,max(-1.,low/scale*(1-f)+high/scale*f))*scale;}
    return min(high,max(low,value));
}

/++
Classify a declared measurement into independent owned binary/value-validity planes.
Plane zero is 0/255 foreground; plane one is 0/255 classification validity. Valid
background is 0/255, while excluded application or unavailable observations are
0/0. Interval inversion does not invert missing observations. Source/ROI and mask
geometry are checked before allocation; the result starts at local origin zero.
No color/alpha meaning is inferred or modified in the borrowed source.

Application bytes must be 0 or 255 in the output ROI. They select classification,
not graded editing coverage. Validity nonzero marks available source observations;
finite/domain validation applies only to requested classifications. Missing policy
excludes invalid observations or returns invalidSample. Returned failures publish
no partial owner and never modify source. All borrowed backing must remain stable.
No algorithm heap scratch is needed; new result pixels must fit maxResultBytes.
Cancellation is queried per output row and before publication; one long row has no
real-time interruption bound. Payload caps exclude scalar stack/metadata and
allocator/GC overhead, and do not bound RSS.
Params:
 T = ubyte, ushort, float or double.
 source = Stable typed/strided source; positive axes at most 2^30.
 roi = Nonempty output ROI relative to the source view.
 input = Numeric plane/domain or declared normalized straight RGB luminance.
 predicate = Finite bounds and explicit comparison/inclusivity in measurement units.
 limits = New pixel payload cap and synchronous cancellation; no heap scratch.
 missing = Exclude or reject unavailable/nonfinite/domain-invalid observations.
 application = Optional full-source single-plane binary byte application mask.
 validity = Optional full-source byte input availability; nonzero is available.
Returns: Independent two-plane byte raster or RasterImageError; no owner on failure.
Throws: Allocation Errors and exceptions from the cancellation query.
+/
Result!(RasterLease!ubyte,RasterImageError) tryThresholdOwned(T)(scope RasterView!T source,Region2D roi,
    ThresholdInput input,ThresholdPredicate predicate,scope ImageOperationLimits limits,
    ThresholdMissing missing=ThresholdMissing.exclude,scope RasterView!ubyte application=RasterView!ubyte.init,
    scope RasterView!ubyte validity=RasterView!ubyte.init) if(supported!T)
{
    alias R=Result!(RasterLease!ubyte,RasterImageError);
    const checked=requestValid(source,roi,input,application,RasterView!ubyte.init,validity);if(checked.hasError)return R.failure(checked.error());
    if(!predicateValid(predicate)||!missingValid(missing))return R.failure(RasterImageError.invalidParameter);
    size_t bytes;if(!payload(roi.width,roi.height,2,1,bytes))return R.failure(RasterImageError.invalidRegion);
    if(bytes>limits.maxResultBytes)return R.failure(RasterImageError.budgetExceeded);
    if(stopped(limits))return R.failure(RasterImageError.cancelled);
    RasterLease!ubyte candidate;if(!allocateRaster(roi.width,roi.height,2,bytes,candidate))return R.failure(RasterImageError.allocationFailed);
    bool writable;scope auto output=candidate.tryWritableView(writable);if(!writable)return R.failure(RasterImageError.allocationFailed);
    foreach(y;0..roi.height)
    {
        if(stopped(limits))return R.failure(RasterImageError.cancelled);
        foreach(x;0..roi.width)
        {
            bool apply;if(!applicationAt(application,roi.x+x,roi.y+y,apply))return R.failure(RasterImageError.invalidMask);
            ubyte value=0,available=0;
            if(apply)
            {
                double sample;
                if(validAt(validity,roi.x+x,roi.y+y)&&measurement(source,roi.x+x,roi.y+y,input,sample))
                {available=255;value=decision(sample,predicate)?255:0;}
                else if(missing==ThresholdMissing.reject)return R.failure(RasterImageError.invalidSample);
            }
            if(!output.trySetSample(0,x,y,value)||!output.trySetSample(1,x,y,available))return R.failure(RasterImageError.sampleFailure);
        }
    }
    if(stopped(limits))return R.failure(RasterImageError.cancelled);
    return rasterSuccess!RasterImageError(candidate);
}

/// Classify supplied pixels with UFCS and inspect binary/value-validity planes.
@system unittest
{
    import core.stdc.stdlib : malloc;
    import std.exception : enforce;
    import raster : OwnedByteResource,PlaneByteLayout,tryAdoptMallocResource,tryImportOwnedRaster;
    auto memory=cast(ubyte*)malloc(7);enforce(memory !is null);memory[0..7]=[cast(ubyte)0,255,255,0,255,255,0];
    OwnedByteResource backing;enforce(tryAdoptMallocResource(memory,7,backing));
    PlaneByteLayout[1] layout=[PlaneByteLayout(0,7,1)];RasterLease!ubyte input;
    const roi=Region2D(0,0,7,1);enforce(tryImportOwnedRaster!ubyte(backing,layout[],roi,input).ok);
    auto limits=ImageOperationLimits(4096,65536);
    auto result=input.view.tryThresholdOwned(roi,ThresholdInput.init,ThresholdPredicate(ThresholdComparison.greater,100),limits);
    enforce(result.hasValue);auto mask=result.value();ubyte v;
    enforce(mask.view.trySample(ThresholdPlane.value,1,0,v)&&v==255);
    enforce(mask.view.trySample(ThresholdPlane.validity,0,0,v)&&v==255);
}

/++
Estimate an Otsu bin-center threshold from supplied uniform histogram counts.
Choose the lowest split on exactly equal mathematical between-class scores.
A conservative binary64 score filter falls back to bounded exact integer
cross-products near ties; no arbitrary-precision allocation is used. Leading,
trailing and internal empty bins are allowed. A single occupied bin returns its
center and degenerate=true. Empty input fails; count overflow is invalidParameter.
Keep counts stable during cancellation callbacks. Uses fixed scalar stack only;
heap pixel/work caps are unused, not RSS limits. This overload knows no source
values and therefore cannot recover an original constant from its histogram.
Params:
 counts = 2..65536 unweighted unsigned counts; sum must fit ulong.
 lower = Finite lower uniform-range endpoint, less than upper.
 upper = Finite upper uniform-range endpoint.
 limits = Optional cancellation queried during count/split scans and before return.
Returns: Plain OtsuEstimate or RasterImageError; no estimate on failure.
Throws: Exceptions from the cancellation query.
+/
Result!(OtsuEstimate,RasterImageError) tryEstimateOtsu(scope const(ulong)[] counts,double lower,double upper,
    scope ImageOperationLimits limits=ImageOperationLimits.init)
{
    alias R=Result!(OtsuEstimate,RasterImageError);
    if(!isFinite(lower)||!isFinite(upper)||lower>=upper)return R.failure(RasterImageError.invalidParameter);
    OtsuSplit split;const status=histogramSplit(counts,limits,split);if(status.hasError)return R.failure(status.error());
    const result=OtsuEstimate(center(lower,upper,split.index,counts.length),split.samples,split.index,counts.length,lower,upper,split.degenerate);
    if(stopped(limits))return R.failure(RasterImageError.cancelled);
    return R.success(result);
}
/// Estimate an exact supplied histogram with UFCS and retain the lowest equal split.
@safe unittest
{
    import std.exception : enforce;
    ulong[3] histogram=[1,0,1];auto result=histogram[].tryEstimateOtsu(0,3);
    enforce(result.hasValue);const estimate=result.value();enforce(estimate.splitBin==0&&estimate.threshold==.5&&estimate.samples==2);
}

private bool otsuValid(OtsuOptions o) pure nothrow @nogc
{return o.bins>=2&&o.bins<=65536&&cast(uint)o.range<=OtsuRange.max&&cast(uint)o.outside<=OtsuOutside.max&&missingValid(o.missing)&&
    (o.range!=OtsuRange.explicitRange||(isFinite(o.lower)&&isFinite(o.upper)&&o.lower<o.upper));}
private double edge(double low,double high,size_t index,size_t bins) pure nothrow @nogc
{
    if(index==0)return low;if(index==bins)return high;
    const f=cast(double)index/bins;double v=low*(1-f)+high*f;
    if(!isFinite(v)){const scale=max(abs(low),abs(high));v=min(1.,max(-1.,low/scale*(1-f)+high/scale*f))*scale;}
    return min(high,max(low,v));
}
private size_t binAt(double v,double low,double high,size_t bins) pure nothrow @nogc
{
    if(v<=low)return 0;if(v>=high)return bins-1;
    const scale=max(abs(low),abs(high));const u=difference(v,low,scale)/difference(high,low,scale);
    const guess=min(bins-1,cast(size_t)floor(min(1.,max(0.,u))*bins));
    if(v>=edge(low,high,guess,bins)&&(guess+1==bins||v<edge(low,high,guess+1,bins)))return guess;
    // Rounded uniform edges can coincide on narrow large-offset ranges.
    // Upper-bound search keeps a boundary observation in its right-hand bin.
    size_t first=0,last=bins;
    while(first+1<last){const mid=first+(last-first)/2;if(v<edge(low,high,mid,bins))last=mid;else first=mid;}
    return first;
}
private Status estimationValue(T)(scope RasterView!T source,size_t x,size_t y,ThresholdInput input,OtsuOptions options,
    scope RasterView!ubyte estimation,scope RasterView!ubyte validity,out bool include,out double value) nothrow @nogc
{
    include=false;if(!selected(estimation,x,y))return Status.success();
    if(!validAt(validity,x,y)||!measurement(source,x,y,input,value))
        return options.missing==ThresholdMissing.reject?Status.failure(RasterImageError.invalidSample):Status.success();
    if(options.range==OtsuRange.explicitRange&&(value<options.lower||value>options.upper))
    {
        if(options.outside==OtsuOutside.reject)return Status.failure(RasterImageError.invalidSample);
        if(options.outside==OtsuOutside.exclude)return Status.success();
        value=min(options.upper,max(options.lower,value));
    }
    include=true;return Status.success();
}
/++
Estimate a global Otsu cutoff from a declared scalar measurement and independent
estimation membership. Every eligible observation counts once: nonzero estimation
bytes are membership, not alpha, coverage or statistical weights. Input validity
and missing policy are independent. Automatic limits use eligible finite extrema;
explicit limits have a reject/exclude/clamp outlier policy. Constant eligible
observations return their original (possibly explicitly clamped) value with
bins=0 and degenerate=true. No eligible observations returns invalidSample.

All types use the requested uniform bin count. Uniform edges are convex binary64
interpolations; coincident rounded edges are empty bins. Bins are left-closed and
right-open except the last, which includes the upper endpoint. The lowest exact
maximizing split wins; the returned center is a quantized measurement cutoff,
not a promise to separate every original observation within that bin. Estimate
on a fixed analysis domain if multiple application ROIs need one global cutoff.

Working payload includes all retained workspace capacity and growth overlap;
source is unchanged and no estimate is returned on failure. Scratch may change.
No borrowed arrays/views/callbacks are retained. Keep backing stable; one active
workspace call only. Cancellation is queried per scan row, during histogram
splitting and before return. Pixel result caps are unused for this plain value.
Params:
 T = ubyte, ushort, float or double.
 source = Stable typed source view with positive axes at most 2^30.
 roi = Nonempty source-relative estimation domain, distinct from application ROIs.
 input = Explicit numeric channel/domain or normalized straight-RGB luminance.
 options = Uniform bin/range/outlier/missing policy in measurement units.
 limits = Retained/new working payload cap and synchronous cancellation.
 workspace = Reusable noncopyable histogram/local scratch; may change on failure.
 estimation = Optional full-source nonzero byte estimation membership.
 validity = Optional full-source byte source availability.
Returns: OtsuEstimate or RasterImageError, no estimate on failure.
Throws: Allocation Errors and exceptions from the cancellation query.
+/
Result!(OtsuEstimate,RasterImageError) tryEstimateOtsu(T)(scope RasterView!T source,Region2D roi,ThresholdInput input,OtsuOptions options,
    scope ImageOperationLimits limits,ref ThresholdWorkspace workspace,scope RasterView!ubyte estimation=RasterView!ubyte.init,
    scope RasterView!ubyte validity=RasterView!ubyte.init) if(supported!T)
{
    alias R=Result!(OtsuEstimate,RasterImageError);
    const checked=requestValid(source,roi,input,RasterView!ubyte.init,estimation,validity);if(checked.hasError)return R.failure(checked.error());
    if(!otsuValid(options))return R.failure(RasterImageError.invalidParameter);
    if(workspace.payloadBytes>limits.maxWorkBytes)return R.failure(RasterImageError.budgetExceeded);
    ulong count=0;double low=double.infinity,high=-double.infinity;
    foreach(y;0..roi.height)
    {
        if(stopped(limits))return R.failure(RasterImageError.cancelled);
        foreach(x;0..roi.width)
        {
            bool include;double v;const status=estimationValue(source,roi.x+x,roi.y+y,input,options,estimation,validity,include,v);
            if(status.hasError)return R.failure(status.error());if(!include)continue;
            ++count;low=min(low,v);high=max(high,v);
        }
    }
    if(!count)return R.failure(RasterImageError.invalidSample);
    if(low==high)
    {
        if(stopped(limits))return R.failure(RasterImageError.cancelled);
        return R.success(OtsuEstimate(low,count,0,0,low,high,true));
    }
    if(options.range==OtsuRange.explicitRange){low=options.lower;high=options.upper;}
    if(!reserve(workspace,options.bins,0,1,0,0,limits.maxWorkBytes))return R.failure(RasterImageError.budgetExceeded);
    workspace.histogram[0..options.bins]=0;
    foreach(y;0..roi.height)
    {
        if(stopped(limits))return R.failure(RasterImageError.cancelled);
        foreach(x;0..roi.width)
        {
            bool include;double v;const status=estimationValue(source,roi.x+x,roi.y+y,input,options,estimation,validity,include,v);
            if(status.hasError)return R.failure(status.error());if(include)++workspace.histogram[binAt(v,low,high,options.bins)];
        }
    }
    return workspace.histogram[0..options.bins].tryEstimateOtsu(low,high,limits);
}
/++
Estimate Otsu once with private scratch. Numerical, membership, exception and
failure semantics are identical to the reusable-workspace overload.
Params:
 T = ubyte, ushort, float or double.
 source = Stable borrowed source pixels.
 roi = Fixed source-view-relative estimation domain.
 input = Declared numeric plane/domain or normalized straight-RGB luminance.
 options = Uniform histogram, explicit/automatic range, outlier and missing policy.
 limits = Working payload cap and synchronous cancellation.
 estimation = Optional full-source nonzero byte estimation membership.
 validity = Optional full-source byte source availability.
Returns: Plain OtsuEstimate or RasterImageError, no estimate on failure.
Throws: Allocation Errors and exceptions from the cancellation query.
+/
Result!(OtsuEstimate,RasterImageError) tryEstimateOtsu(T)(scope RasterView!T source,Region2D roi,ThresholdInput input,OtsuOptions options,
    scope ImageOperationLimits limits,scope RasterView!ubyte estimation=RasterView!ubyte.init,
    scope RasterView!ubyte validity=RasterView!ubyte.init) if(supported!T)
{ThresholdWorkspace workspace;return source.tryEstimateOtsu(roi,input,options,limits,workspace,estimation,validity);}

/// Estimate on one domain, classify with UFCS, then label connected components.
@system unittest
{
    import core.stdc.stdlib : malloc;
    import std.exception : enforce;
    import raster : OwnedByteResource,PlaneByteLayout,tryAdoptMallocResource,tryImportOwnedRaster;
    auto memory=cast(ubyte*)malloc(7);enforce(memory !is null);memory[0..7]=[cast(ubyte)0,255,255,0,255,255,0];
    OwnedByteResource backing;enforce(tryAdoptMallocResource(memory,7,backing));
    PlaneByteLayout[1] layout=[PlaneByteLayout(0,7,1)];RasterLease!ubyte input;
    const roi=Region2D(0,0,7,1);enforce(tryImportOwnedRaster!ubyte(backing,layout[],roi,input).ok);
    auto limits=ImageOperationLimits(4096,65536);
    import imagery.analysis.primitives : tryConnectedComponents;
    OtsuOptions histogram;histogram.bins=2;
    auto estimate=input.view.tryEstimateOtsu(roi,ThresholdInput.init,histogram,limits);
    enforce(estimate.hasValue);
    auto result=input.view.tryThresholdOwned(roi,ThresholdInput.init,ThresholdPredicate(ThresholdComparison.greater,estimate.value().threshold),limits);
    enforce(result.hasValue);auto mask=result.value();
    auto binary=new ubyte[7];foreach(x;0..7)enforce(mask.view.trySample(ThresholdPlane.value,x,0,binary[x]));
    auto labels=new uint[7];auto components=binary[].tryConnectedComponents(7,1,labels);
    enforce(components.hasValue&&components.value()==2);
}

private bool adaptiveValid(AdaptiveThresholdOptions o) pure nothrow @nogc
{
    return cast(uint)o.method<=AdaptiveThresholdMethod.max&&o.radius<=128&&isFinite(o.offset)&&
        cast(uint)o.border<=FilterBorder.max&&missingValid(o.missing)&&cast(uint)o.comparison<ThresholdComparison.inside&&
        (o.method!=AdaptiveThresholdMethod.gaussian||(isFinite(o.sigma)&&o.sigma>0&&o.sigma<=32))&&
        (o.method!=AdaptiveThresholdMethod.sauvola||(isFinite(o.k)&&o.k>=0&&isFinite(o.dynamicRange)&&o.dynamicRange>0));
}
private Status gather(T)(scope RasterView!T source,long firstX,long virtualY,size_t span,ThresholdInput input,AdaptiveThresholdOptions options,
    scope RasterView!ubyte estimation,scope RasterView!ubyte validity,ref ThresholdWorkspace workspace)
{
    size_t sy;const insideY=mapped(virtualY,source.height,options.border,sy);
    foreach(x;0..span)
    {
        size_t sx;const insideX=mapped(firstX+cast(long)x,source.width,options.border,sx);
        workspace.state[x]=cast(ubyte)(!insideY||!insideX?1:!selected(estimation,sx,sy)?0:validAt(validity,sx,sy)?1:2);
    }
    const components=input.signal==ThresholdSignal.plane?1:3;
    if(!insideY)
    {foreach(x;0..span)workspace.samples[x*components]=options.borderValue;}
    else
    foreach(i;0..components)
    {
        const c=components==1?input.plane:i==0?input.red:i==1?input.green:input.blue;
        const loaded=source.withPlane(c,(scope ref const RasterPlaneWindow!T plane) @safe nothrow @nogc {
            scope auto row=plane.row(sy);
            foreach(x;0..span)if(workspace.state[x]==1)
            {
                size_t sx;const insideX=mapped(firstX+cast(long)x,source.width,options.border,sx);
                workspace.samples[x*components+i]=insideX?cast(double)row.load(sx):options.borderValue;
            }
        });
        if(!loaded)return Status.failure(RasterImageError.sampleFailure);
    }
    foreach(x;0..span)if(workspace.state[x]==1)
    {
        size_t sx;const insideX=mapped(firstX+cast(long)x,source.width,options.border,sx);
        const outside=!insideY||!insideX;
        double value=workspace.samples[x*components];bool good;
        if(outside)good=isFinite(value)&&((input.signal==ThresholdSignal.plane&&input.domain==ImageSampleDomain.raw)||(value>=0&&value<=1));
        else if(components==1)
        {
            if(input.domain==ImageSampleDomain.normalized)value/=maximum!T;
            good=isFinite(value)&&(input.domain!=ImageSampleDomain.normalized||(value>=0&&value<=1));
        }
        else good=luminance!T(value,workspace.samples[x*components+1],workspace.samples[x*components+2],input.signal,value);
        workspace.samples[x*components]=value;if(!good)workspace.state[x]=2;
    }
    return Status.success();
}
private LocalRecord horizontalRecord()(scope ref const ThresholdWorkspace workspace,size_t first,size_t side,size_t components,bool gaussian,bool variance) nothrow @nogc
{
    LocalRecord record;bool seen=false,unit=gaussian;
    const smallest=sqrt(double.min_normal)/double.epsilon;
    foreach(k;0..side)
    {
        if(gaussian&&workspace.weights[k]==0)continue;
        const i=first+k;if(workspace.state[i]==2)record.bad=true;if(workspace.state[i]!=1){unit=false;continue;}
        const v=workspace.samples[i*components];unit&=v>=0&&v<=1&&!(v==0&&signbit(v))&&!(v>0&&v<smallest);if(!seen){seen=true;record.anchor=v;}
        record.scale=max(record.scale,abs(v));record.moments.low=min(record.moments.low,v);record.moments.high=max(record.moments.high,v);
    }
    if(!seen)return record;if(record.scale==0)record.scale=1;
    if(unit)
    {
        double sum=0,mass=0;
        foreach(k;0..side){const weight=workspace.weights[k];if(weight==0)continue;sum+=workspace.samples[(first+k)*components]*weight;mass+=weight;}
        record.moments.mean=sum;record.mass=mass;record.unit=true;return record;
    }
    foreach(k;0..side)
    {
        const weight=gaussian?workspace.weights[k]:1;if(weight==0||workspace.state[first+k]!=1)continue;
        const v=difference(workspace.samples[(first+k)*components],record.anchor,record.scale);
        if(gaussian)
        {
            const mass=record.mass+weight;
            if(record.mass==0)record.moments.mean=v;else record.moments.mean+=(v-record.moments.mean)*(weight/mass);
            record.mass=mass;++record.moments.count;
        }
        else if(variance)record.moments.add(v);
        else {const delta=v-record.moments.mean;record.moments.mean+=delta / ++record.moments.count;}
    }
    if(!gaussian)record.mass=record.moments.count;
    return record;
}
private bool localValue()(scope ref const ThresholdWorkspace workspace,size_t x,size_t width,scope const(size_t)[] rowOffsets,AdaptiveThresholdOptions options,
    out bool available,out double threshold) nothrow @nogc
{
    const side=2*options.radius+1;const gaussian=options.method==AdaptiveThresholdMethod.gaussian;
    double scale=0,anchor=0,low=double.infinity,high=-double.infinity;bool seen=false,unit=gaussian;
    foreach(k;0..side)
    {
        if(gaussian&&workspace.weights[k]==0)continue;
        scope const row=&workspace.rows[rowOffsets[k]+x];
        if(row.bad&&options.missing==ThresholdMissing.reject)return false;
        if(row.mass==0){unit=false;continue;}unit&=row.unit;
        if(!seen){anchor=row.anchor;seen=true;}scale=max(scale,row.scale);low=min(low,row.moments.low);high=max(high,row.moments.high);
    }
    if(!seen){available=false;return options.missing==ThresholdMissing.exclude;}
    if(unit)
    {
        double sum=0,mass=0;
        foreach(k;0..side){const weight=workspace.weights[k];if(weight==0)continue;scope const row=&workspace.rows[rowOffsets[k]+x];sum+=row.moments.mean*weight;mass+=row.mass*weight;}
        threshold=(low==high?low:sum/mass)-options.offset;available=isFinite(threshold);return available;
    }
    WindowMoments combined;double mass=0;
    foreach(k;0..side)
    {
        const weight=gaussian?workspace.weights[k]:1;if(weight==0)continue;
        scope const row=&workspace.rows[rowOffsets[k]+x];if(row.mass==0)continue;
        WindowMoments cell=row.moments;const ratio=row.scale/scale;
        cell.mean=row.unit?difference(cell.mean/row.mass,anchor,scale):difference(row.anchor,anchor,scale)+cell.mean*ratio;cell.m2*=ratio*ratio;
        if(options.method!=AdaptiveThresholdMethod.sauvola)
        {
            const contribution=row.mass*weight,total=mass+contribution;if(contribution==0)continue;
            if(mass==0)combined.mean=cell.mean;else combined.mean+=(cell.mean-combined.mean)*(contribution/total);
            mass=total;
        }
        else combined.join(cell);
    }
    if(gaussian&&mass==0){available=false;return options.missing==ThresholdMissing.exclude;}
    const mean=low==high?low:restored(anchor,combined.mean,scale,low,high);
    threshold=mean;
    if(options.method==AdaptiveThresholdMethod.sauvola&&options.k!=0)
    {
        const deviation=low==high?0:min(1.,sqrt(max(0.,combined.m2/combined.count)))*scale;
        const relative=deviation/options.dynamicRange;if(!isFinite(relative))return false;
        const factor=1+options.k*(relative-1);if(!isFinite(factor))return false;
        threshold=mean*factor;
    }
    threshold-=options.offset;available=isFinite(threshold);return available;
}
private template ThresholdOutput(bool field)
{static if(field)alias ThresholdOutput=double;else alias ThresholdOutput=ubyte;}
private Result!(RasterLease!(ThresholdOutput!field),RasterImageError) adaptiveExecute(T,bool field)(scope RasterView!T source,Region2D roi,
    ThresholdInput input,AdaptiveThresholdOptions options,scope ImageOperationLimits limits,ref ThresholdWorkspace workspace,
    scope RasterView!ubyte estimation,scope RasterView!ubyte application,scope RasterView!ubyte validity) if(supported!T)
{
    alias Out=ThresholdOutput!field;alias R=Result!(RasterLease!Out,RasterImageError);
    const checked=requestValid(source,roi,input,application,estimation,validity);if(checked.hasError)return R.failure(checked.error());
    if(!adaptiveValid(options))return R.failure(RasterImageError.invalidParameter);
    size_t bytes;if(!payload(roi.width,roi.height,2,Out.sizeof,bytes))return R.failure(RasterImageError.invalidRegion);
    if(bytes>limits.maxResultBytes||workspace.payloadBytes>limits.maxWorkBytes)return R.failure(RasterImageError.budgetExceeded);
    if(stopped(limits))return R.failure(RasterImageError.cancelled);
    const width=min(roi.width,256),side=2*options.radius+1,components=input.signal==ThresholdSignal.plane?1:3;
    if(!reserve(workspace,0,width+2*options.radius,components,width,side,limits.maxWorkBytes))return R.failure(RasterImageError.budgetExceeded);
    if(options.method==AdaptiveThresholdMethod.gaussian)gaussianWeights(options.sigma,options.radius,workspace.weights[0..side]);
    RasterLease!Out candidate;if(!allocateRaster(roi.width,roi.height,2,bytes,candidate))return R.failure(RasterImageError.allocationFailed);
    bool writable;scope auto output=candidate.tryWritableView(writable);if(!writable)return R.failure(RasterImageError.allocationFailed);
    for(size_t ty=roi.y/256*256;ty<roi.y+roi.height;ty+=256)
    for(size_t tx=roi.x/256*256;tx<roi.x+roi.width;tx+=256)
    {
        const tile=Region2D(tx,ty,min(cast(size_t)256,source.width-tx),min(cast(size_t)256,source.height-ty));
        const x=max(tx,roi.x),y=max(ty,roi.y);
        const part=Region2D(x,y,min(tx+tile.width,roi.x+roi.width)-x,min(ty+tile.height,roi.y+roi.height)-y);
        bool used;const fast=sharedWindows!(T,field)(source,tile,part,roi,input,options,limits,workspace,estimation,application,validity,output,used);
        if(fast.hasError)return R.failure(fast.error());
        if(!used){const status=adaptiveRows!(T,field)(source,part,roi,input,options,limits,workspace,estimation,application,validity,output);if(status.hasError)return R.failure(status.error());}
    }
    if(stopped(limits))return R.failure(RasterImageError.cancelled);
    return rasterSuccess!RasterImageError(candidate);
}

private Status adaptiveRows(T,bool field)(scope RasterView!T source,Region2D roi,Region2D overall,ThresholdInput input,
    AdaptiveThresholdOptions options,scope ImageOperationLimits limits,ref ThresholdWorkspace workspace,
    scope RasterView!ubyte estimation,scope RasterView!ubyte application,scope RasterView!ubyte validity,
    scope WritableRasterView!(ThresholdOutput!field) output)
{
    alias Out=ThresholdOutput!field;
    const width=min(roi.width,256),side=2*options.radius+1,components=input.signal==ThresholdSignal.plane?1:3;
    for(size_t stripe=0;stripe<roi.width;stripe+=width)
    {
        const count=min(width,roi.width-stripe),span=count+2*options.radius;workspace.keys[0..side]=long.max;
        foreach(y;0..roi.height)
        {
            if(stopped(limits))return Status.failure(RasterImageError.cancelled);
            const cy=cast(long)(roi.y+y);size_t[257] rowOffsets;
            foreach(k;0..side)
            {
                if(options.method==AdaptiveThresholdMethod.gaussian&&workspace.weights[k]==0)continue;
                const sy=cy+cast(long)k-cast(long)options.radius,slot=cast(size_t)((sy%cast(long)side+cast(long)side)%cast(long)side);
                rowOffsets[k]=slot*count;
                if(workspace.keys[slot]==sy)continue;
                if(stopped(limits))return Status.failure(RasterImageError.cancelled);
                const loaded=gather(source,cast(long)(roi.x+stripe)-cast(long)options.radius,sy,span,input,options,estimation,validity,workspace);
                if(loaded.hasError)return Status.failure(loaded.error());
                foreach(x;0..count)workspace.rows[slot*count+x]=horizontalRecord!()(workspace,x,side,components,options.method==AdaptiveThresholdMethod.gaussian,options.method==AdaptiveThresholdMethod.sauvola);
                workspace.keys[slot]=sy;
            }
            foreach(x;0..count)
            {
                bool apply;if(!applicationAt(application,roi.x+stripe+x,roi.y+y,apply))return Status.failure(RasterImageError.invalidMask);
                Out value=0,valid=0;bool centerValid=true;double sample=0;
                static if(!field)if(apply)
                {
                    centerValid=validAt(validity,roi.x+stripe+x,roi.y+y)&&measurement(source,roi.x+stripe+x,roi.y+y,input,sample);
                    if(!centerValid&&options.missing==ThresholdMissing.reject)return Status.failure(RasterImageError.invalidSample);
                }
                if(apply&&centerValid)
                {
                    bool available;double threshold;
                    if(!localValue!()(workspace,x,count,rowOffsets[0..side],options,available,threshold))return Status.failure(RasterImageError.invalidSample);
                    if(available)
                    {
                        static if(field){value=threshold;valid=1;}
                        else {value=decision(sample,ThresholdPredicate(options.comparison,threshold))?255:0;valid=255;}
                    }
                }
                if(!output.trySetSample(0,roi.x-overall.x+stripe+x,roi.y-overall.y+y,value)||!output.trySetSample(1,roi.x-overall.x+stripe+x,roi.y-overall.y+y,valid))return Status.failure(RasterImageError.sampleFailure);
            }
        }
    }
    return Status.success();
}

/++
Classify pixels using a source-view local mean, Gaussian mean or Sauvola cutoff.
Read the complete source halo and apply declared borders at source-view edges.
Source-anchored statistics tiles and fixed-order row fallbacks choose arithmetic
independently of ROI origins, so a sub-ROI reproduces its whole-view crop. Estimation membership is independent
of binary application and input availability. Missing exclusion renormalizes
eligible count/Gaussian mass; empty support or unavailable center emits 0/0.
Rejecting missing policy fails on needed unavailable support. Gaussian zero
weights create no dependencies. The new owner has binary and classification-
validity planes, both 0/255, with no source/output overlap.

Means and population deviation use scaled, centered double carriers and shared
WindowMoments; Gaussian coefficients reuse the shared sampled construction.
Mean/Gaussian use T=mean-offset. Sauvola uses
T=mean*(1+k*(deviation/dynamicRange-1))-offset with explicit R in the selected
units. Constant supports preserve their mean exactly. Finite intermediate/output
overflow fails with invalidSample; no Float32 narrowing is performed. Gaussian
and scalar reference orders can differ near decision boundaries.

Scratch includes at most 256x256 source-anchored statistics tiles (expanded by
the window halo) for admitted dense unit-domain mean/Sauvola requests, plus row/ring
fallbacks. A small ROI can still admit a complete anchored tile. There is no
unbounded full-frame intermediate. All retained capacity/growth overlap must fit
maxWorkBytes, even for later smaller requests. Scratch may change on failure;
source is unchanged and no partial owner is published. Keep borrowed backing
stable and workspace single-active-call. Cancellation is queried per gather/
output row and before publication; scalar stack, metadata, input and allocator/
GC overhead are excluded from payload caps. These caps do not bound process RSS.
Params:
 T = ubyte, ushort, float or double.
 source = Stable typed/strided view, positive axes at most 2^30.
 roi = Source-relative output rectangle; halo reads extend beyond this rectangle.
 input = Declared numeric plane/domain or normalized straight-RGB luminance.
 options = Window/method, sample-unit offset/R, borders, missing and comparison policy.
 limits = New result/retained working payload caps and synchronous cancellation.
 workspace = Reusable noncopyable tile/row/ring storage; no source/callback is retained.
 estimation = Optional full-source nonzero byte estimation membership, not coverage.
 application = Optional full-source binary 0/255 classification membership.
 validity = Optional full-source byte input availability.
Returns: Independent two-plane byte mask or RasterImageError; no owner on failure.
Throws: Allocation Errors and exceptions from the cancellation query.
+/
Result!(RasterLease!ubyte,RasterImageError) tryAdaptiveThresholdOwned(T)(scope RasterView!T source,Region2D roi,ThresholdInput input,
    AdaptiveThresholdOptions options,scope ImageOperationLimits limits,ref ThresholdWorkspace workspace,
    scope RasterView!ubyte estimation=RasterView!ubyte.init,scope RasterView!ubyte application=RasterView!ubyte.init,
    scope RasterView!ubyte validity=RasterView!ubyte.init) if(supported!T)
{return adaptiveExecute!(T,false)(source,roi,input,options,limits,workspace,estimation,application,validity);}
/++
Classify adaptively once with private scratch. Contracts match the reusable
workspace overload, including separate estimation/application/availability.
Params:
 T = ubyte, ushort, float or double.
 source = Stable borrowed source pixels.
 roi = Source-view-relative output rectangle with full-source halo reads.
 input = Explicit scalar measurement.
 options = Local estimator, units, border, missing and comparison policy.
 limits = New result/working payload caps and synchronous cancellation.
 estimation = Optional full-source estimation membership.
 application = Optional full-source binary application membership.
 validity = Optional full-source input availability.
Returns: Independent binary/value-validity byte owner or RasterImageError.
Throws: Allocation Errors and exceptions from the cancellation query.
+/
Result!(RasterLease!ubyte,RasterImageError) tryAdaptiveThresholdOwned(T)(scope RasterView!T source,Region2D roi,ThresholdInput input,
    AdaptiveThresholdOptions options,scope ImageOperationLimits limits,scope RasterView!ubyte estimation=RasterView!ubyte.init,
    scope RasterView!ubyte application=RasterView!ubyte.init,scope RasterView!ubyte validity=RasterView!ubyte.init) if(supported!T)
{ThresholdWorkspace workspace;return source.tryAdaptiveThresholdOwned(roi,input,options,limits,workspace,estimation,application,validity);}

/// Derive a local binary mask with UFCS and reusable scratch.
@system unittest
{
    import core.stdc.stdlib : malloc;
    import std.exception : enforce;
    import raster : OwnedByteResource,PlaneByteLayout,tryAdoptMallocResource,tryImportOwnedRaster;
    auto memory=cast(ubyte*)malloc(7);enforce(memory !is null);memory[0..7]=[cast(ubyte)0,255,255,0,255,255,0];
    OwnedByteResource backing;enforce(tryAdoptMallocResource(memory,7,backing));
    PlaneByteLayout[1] layout=[PlaneByteLayout(0,7,1)];RasterLease!ubyte input;
    const roi=Region2D(0,0,7,1);enforce(tryImportOwnedRaster!ubyte(backing,layout[],roi,input).ok);
    auto limits=ImageOperationLimits(4096,65536);
    AdaptiveThresholdOptions options;options.radius=1;
    ThresholdWorkspace workspace;
    auto result=input.view.tryAdaptiveThresholdOwned(roi,ThresholdInput.init,options,limits,workspace);
    enforce(result.hasValue);auto mask=result.value();ubyte v;
    enforce(mask.view.trySample(ThresholdPlane.value,1,0,v)&&v==255);
}

/++
Inspect or reuse local threshold estimates independently of center availability.
The double result has threshold plane zero and 0/1 validity plane one; an excluded
application or empty support stores 0/0. Unlike the binary-mask overload, an
unavailable center can still have a valid neighbor-derived field estimate.
Local statistics, source halo, missing support, numerical, budget, cancellation
and failure contracts are identical to tryAdaptiveThresholdOwned. No source or
borrowed working array escapes; failure publishes no partial owner.
Params:
 T = ubyte, ushort, float or double.
 source = Stable typed/strided source pixels.
 roi = Source-view-relative output domain; returned local origin is zero.
 input = Numeric plane/domain or declared normalized straight-RGB luminance.
 options = Local mean/Gaussian/Sauvola estimator and measurement-unit parameters.
 limits = New double field/retained scratch caps and synchronous cancellation.
 workspace = Reusable noncopyable tile/row/ring scratch, one active call.
 estimation = Optional full-source nonzero estimation membership.
 application = Optional full-source binary field-output membership.
 validity = Optional full-source input availability, independent of application.
Returns: Independent two-plane double threshold/validity owner or RasterImageError.
Throws: Allocation Errors and exceptions from the cancellation query.
+/
Result!(RasterLease!double,RasterImageError) tryAdaptiveThresholdFieldOwned(T)(scope RasterView!T source,Region2D roi,ThresholdInput input,
    AdaptiveThresholdOptions options,scope ImageOperationLimits limits,ref ThresholdWorkspace workspace,
    scope RasterView!ubyte estimation=RasterView!ubyte.init,scope RasterView!ubyte application=RasterView!ubyte.init,
    scope RasterView!ubyte validity=RasterView!ubyte.init) if(supported!T)
{return adaptiveExecute!(T,true)(source,roi,input,options,limits,workspace,estimation,application,validity);}
/++
Estimate a local threshold field once with private scratch; semantics match the
workspace overload. Prefer that overload for repeated compatible requests.
Params:
 T = ubyte, ushort, float or double.
 source = Stable borrowed source pixels.
 roi = Source-relative field output domain.
 input = Explicit scalar measurement.
 options = Local estimator, sample-unit parameters and source-border policy.
 limits = New double field/working payload caps and synchronous cancellation.
 estimation = Optional full-source estimation membership.
 application = Optional full-source binary output membership.
 validity = Optional full-source input availability.
Returns: Independent double threshold/validity owner or RasterImageError.
Throws: Allocation Errors and exceptions from the cancellation query.
+/
Result!(RasterLease!double,RasterImageError) tryAdaptiveThresholdFieldOwned(T)(scope RasterView!T source,Region2D roi,ThresholdInput input,
    AdaptiveThresholdOptions options,scope ImageOperationLimits limits,scope RasterView!ubyte estimation=RasterView!ubyte.init,
    scope RasterView!ubyte application=RasterView!ubyte.init,scope RasterView!ubyte validity=RasterView!ubyte.init) if(supported!T)
{ThresholdWorkspace workspace;return source.tryAdaptiveThresholdFieldOwned(roi,input,options,limits,workspace,estimation,application,validity);}

/// Inspect a Gaussian threshold field with UFCS, independently of classification.
@system unittest
{
    import core.stdc.stdlib : malloc;
    import std.exception : enforce;
    import raster : OwnedByteResource,PlaneByteLayout,tryAdoptMallocResource,tryImportOwnedRaster;
    auto memory=cast(ubyte*)malloc(7);enforce(memory !is null);memory[0..7]=[cast(ubyte)0,255,255,0,255,255,0];
    OwnedByteResource backing;enforce(tryAdoptMallocResource(memory,7,backing));
    PlaneByteLayout[1] layout=[PlaneByteLayout(0,7,1)];RasterLease!ubyte input;
    const roi=Region2D(0,0,7,1);enforce(tryImportOwnedRaster!ubyte(backing,layout[],roi,input).ok);
    auto limits=ImageOperationLimits(4096,65536);
    AdaptiveThresholdOptions options;options.method=AdaptiveThresholdMethod.gaussian;options.radius=1;
    auto result=input.view.tryAdaptiveThresholdFieldOwned(roi,ThresholdInput.init,options,limits);
    enforce(result.hasValue);auto field=result.value();double value;
    enforce(field.view.trySample(ThresholdPlane.validity,1,0,value)&&value==1);
    enforce(field.view.trySample(ThresholdPlane.value,1,0,value)&&value>0&&value<255);
}

private struct LocalPoint { double value; bool valid=true; }
// Dense unit-domain requests can reuse the qualified running-window kernel.
// Tiles are anchored to the source, not the ROI, so identical source/policy
// picks identical arithmetic for every requested subset of the same tile.
private Status sharedWindows(T,bool field)(scope RasterView!T source,Region2D tile,Region2D part,Region2D overall,ThresholdInput input,
    AdaptiveThresholdOptions options,scope ImageOperationLimits limits,ref ThresholdWorkspace workspace,
    scope RasterView!ubyte estimation,scope RasterView!ubyte application,scope RasterView!ubyte validity,
    scope WritableRasterView!(ThresholdOutput!field) output,out bool used)
{
    if(options.method==AdaptiveThresholdMethod.gaussian||tile.width*tile.height<1024)return Status.success();
    const r=options.radius,stride=tile.width+2*r,tall=tile.height+2*r,components=input.signal==ThresholdSignal.plane?1:3;
    if(!reserve(workspace,0,stride,components,0,0,limits.maxWorkBytes,stride*tall,tile.width*tall))return Status.failure(RasterImageError.budgetExceeded);
    // This is a carrier representability test, not an absolute image-domain
    // cutoff: smaller finite measurements retain the scaled complete fallback.
    // A population with one minimum-spacing outlier has deviation roughly
    // spacing/side. Include the maximum population divisor so its variance
    // stays normal too, not only the individual squared differences.
    const smallest=sqrt(double.min_normal)*(2*(2*r+1))/double.epsilon;
    foreach(y;0..tall)
    {
        if(stopped(limits))return Status.failure(RasterImageError.cancelled);
        const loaded=gather(source,cast(long)tile.x-cast(long)r,cast(long)(tile.y+y)-cast(long)r,stride,input,options,estimation,validity,workspace);
        if(loaded.hasError)return loaded;
        foreach(x;0..stride)
        {
            const v=workspace.samples[x*components];
            if(workspace.state[x]!=1||v<0||v>1||(v==0&&signbit(v))||(v>0&&v<smallest))return Status.success();
            workspace.tile[y*stride+x]=v;
        }
    }
    scope auto read=(int x,int y) @safe nothrow @nogc {
        return LocalPoint(workspace.tile[cast(size_t)(y+cast(int)r)*stride+cast(size_t)(x+cast(int)r)]);
    };
    const evaluated=evaluateWindows(read,tile.width,tile.height,cast(uint)r,workspace.moments[0..tile.width*tall],false);
    if(!evaluated)return Status.success();
    alias Out=ThresholdOutput!field;
    foreach(y;0..part.height)
    {
        if(stopped(limits))return Status.failure(RasterImageError.cancelled);
        foreach(x;0..part.width)
        {
            const sx=part.x+x,sy=part.y+y,lx=sx-tile.x,ly=sy-tile.y;
            bool apply;if(!applicationAt(application,sx,sy,apply))return Status.failure(RasterImageError.invalidMask);
            Out value=0,available=0;
            if(apply)
            {
                const cell=workspace.moments[ly*tile.width+lx];double threshold=cell.mean;
                if(options.method==AdaptiveThresholdMethod.sauvola&&options.k!=0)
                {
                    const relative=sqrt(max(0.,cell.m2/cell.count))/options.dynamicRange;
                    if(!isFinite(relative))return Status.failure(RasterImageError.invalidSample);
                    const factor=1+options.k*(relative-1);if(!isFinite(factor))return Status.failure(RasterImageError.invalidSample);
                    threshold*=factor;
                }
                threshold-=options.offset;if(!isFinite(threshold))return Status.failure(RasterImageError.invalidSample);
                static if(field){value=threshold;available=1;}
                else {value=decision(workspace.tile[(ly+r)*stride+lx+r],ThresholdPredicate(options.comparison,threshold))?255:0;available=255;}
            }
            if(!output.trySetSample(0,sx-overall.x,sy-overall.y,value)||!output.trySetSample(1,sx-overall.x,sy-overall.y,available))return Status.failure(RasterImageError.sampleFailure);
        }
    }
    used=true;return Status.success();
}
