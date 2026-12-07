/++
Apply supplied spatial kernels and Gaussian unsharp masking to typed rasters.
Import this module directly. Start with `tryConvolveOwned`, or prepare an
immutable `ConvolutionPlan` and reuse `ConvolutionWorkspace`. `tryUnsharpMaskOwned`
sharpens selected numeric channels or explicitly declared RGB luminance.

Source-view-relative ROIs read full-view halos. Border, operation, normalization,
channel, coverage, validity, numeric and ownership contracts are explicit; no
alpha, color or NoData meaning is inferred from plane count. See ADR 0033 and
the convolution guide. All owners and checked affine borrows reuse raster-d.
+/
module imagery.convolution;
import imagery.raster_ops : ImageOperationLimits,RasterImageError,payload,preflight,allocateRaster,validAt;
import imagery.result : Result,rasterSuccess;
import imagery.gaussian_kernel : gaussianWeights;
import raster : RasterView,RasterLease,WritableRasterView,Region2D,RasterPlaneWindow,withPlane;
import color : SRgbd,LinearSRgbd,toLinear,toSRgb,toXyzD65;
import std.math : isFinite,abs,ceil,floor;
import std.algorithm : min,max;
@safe:
private alias Status=Result!(void,RasterImageError);
private enum supported(T)=is(T==ubyte)||is(T==ushort)||is(T==float)||is(T==double);
private enum extentMax=1UL<<30;

/// Kernel coordinate convention, independent of the anchor; `.init` is correlation.
enum KernelOperation : ubyte
{
    /// Read source(x+kx-anchorX,y+ky-anchorY).
    correlation,
    /// Read source(x+anchorX-kx,y+anchorY-ky).
    convolution
}
/// Coefficient normalization, performed once during preparation; `.init` retains weights.
enum KernelNormalization : ubyte
{
    /// Retain the supplied finite weights.
    none,
    /// Divide by the nonzero finite algebraic sum; separable axes normalize independently.
    sum,
    /// Divide direct weights, or the horizontal separable axis, by divisor.
    divisor
}
/// Full-source extension; `.init` repeats the nearest edge. ROI edges are not image edges.
enum FilterBorder : ubyte
{
    /// Repeat the nearest source edge cell.
    replicate,
    /// Half-sample symmetry, repeating the edge: d c b a | a b c d | d c b a.
    reflect,
    /// Whole-sample symmetry: d c b | a b c d | c b a; singleton axes repeat.
    mirror,
    /// Periodic source-view coordinates.
    wrap,
    /// Use explicit raw-unit constants for any coordinate outside the source.
    constant
}
/// Final numeric storage policy, after coverage blending; `.init` is automatic.
enum FilterClip : ubyte
{
    /// Saturate/round unsigned output; preserve finite floating overshoot.
    automatic,
    /// Clip to finite minimum/maximum before storage conversion.
    explicitRange
}
/// Direct row-major coefficients; `.init` is invalid. Arrays are borrowed only during preparation.
struct ConvolutionKernel
{
    /// Positive kernel width, at most 2^30.
    size_t width;
    /// Positive kernel height, at most 2^30.
    size_t height;
    /// Exactly width*height finite row-major coefficients.
    const(double)[] weights;
    /// Kernel anchor column; size_t.max chooses floor(width/2).
    size_t anchorX=size_t.max;
    /// Kernel anchor row; size_t.max chooses floor(height/2).
    size_t anchorY=size_t.max;
    /// Correlation by default; convolution reverses offsets about the declared anchor.
    KernelOperation operation=KernelOperation.correlation;
    /// Explicit coefficient normalization; default none.
    KernelNormalization normalization=KernelNormalization.none;
    /// Finite nonzero divisor, used only with divisor normalization.
    double divisor=1;
}
/// Explicit outer-product kernel; `.init` is invalid. No automatic factorization is inferred.
struct SeparableKernel
{
    /// Nonempty finite horizontal coefficients, at most 2^30 entries.
    const(double)[] horizontal;
    /// Nonempty finite vertical coefficients, at most 2^30 entries.
    const(double)[] vertical;
    /// Anchor column; size_t.max chooses floor(horizontal.length/2).
    size_t anchorX=size_t.max;
    /// Anchor row; size_t.max chooses floor(vertical.length/2).
    size_t anchorY=size_t.max;
    /// Correlation by default.
    KernelOperation operation=KernelOperation.correlation;
    /// Sum normalizes each axis independently; divisor affects the horizontal axis.
    KernelNormalization normalization=KernelNormalization.none;
    /// Finite nonzero divisor used only with divisor normalization.
    double divisor=1;
}
/// Coefficient construction caps; `.init` permits no allocation.
struct FilterPlanLimits
{
    /// Maximum immutable coefficient payload, excluding scalar metadata.
    size_t maxPlanBytes;
    /// Maximum reachable construction payload, including mutable/immutable overlap.
    size_t maxWorkBytes;
    /// Optional synchronous cancellation; exceptions propagate.
    bool delegate() @safe cancelled;
}
/// Immutable source-independent coefficient snapshot; `.init` is invalid.
struct ConvolutionPlan
{
private:
    immutable(double)[] coefficients;
    size_t w,h,ax,ay;
    KernelOperation op;
    bool split,unit,ready;
    this(immutable(double)[] data,size_t width,size_t height,size_t x,size_t y,KernelOperation operation,bool separable,bool normalized)
    pure nothrow @nogc
    {coefficients=data;w=width;h=height;ax=x;ay=y;op=operation;split=separable;unit=normalized;ready=true;}
public:
    /++ Detect checked preparation.
    Returns: False for `.init`. +/
    bool initialized() const scope pure nothrow @nogc{return ready;}
    /++ Inspect kernel width.
    Returns: Positive width, or zero for `.init`. +/
    size_t width() const scope pure nothrow @nogc{return w;}
    /++ Inspect kernel height.
    Returns: Positive height, or zero for `.init`. +/
    size_t height() const scope pure nothrow @nogc{return h;}
    /++ Inspect the admitted execution form.
    Returns: True for explicit separable plans. +/
    bool isSeparable() const scope pure nothrow @nogc{return split;}
    /++ Count retained immutable weights; shared copies do not duplicate them.
    Returns: Coefficient payload bytes, excluding metadata/allocator overhead.
    +/
    size_t payloadBytes() const scope pure nothrow @nogc{return coefficients.length*double.sizeof;}
}
/// Border, bias and output range, in raw input sample units. `.init` is replicate/no bias/automatic.
struct SpatialFilterOptions
{
    /// Full-view boundary extension.
    FilterBorder border=FilterBorder.replicate;
    /// One raw-unit value per source plane, or empty for zero; only used outside constant borders.
    const(double)[] borderValues;
    /// Add after convolution, before coverage and clipping; must be zero for unsharp.
    double bias=0;
    /// Final numeric clipping policy; luminance unsharp requires automatic gamut clipping.
    FilterClip clipping=FilterClip.automatic;
    /// Finite lower bound, used only with explicitRange.
    double minimum=0;
    /// Finite upper bound, used only with explicitRange.
    double maximum=1;
}
/// Reusable virtual-row/output-row/ring scratch; `.init` is empty valid scratch.
/// Noncopyable and single-active-call only; capacity remains until released.
struct ConvolutionWorkspace
{
private:
    double[] source,sums,references,cache;
    ubyte[] state,coverage,constant,cacheState;
    long[] keys;
    @disable this(double[] a,double[] b,double[] c,double[] d,ubyte[] e,ubyte[] f,ubyte[] g,ubyte[] h,long[] i);
public:
    /// Mutable scratch cannot be copied; pass it by ref.
    @disable this(this);
    /++ Count all retained capacity, including capacity left after smaller calls.
    Returns: Reachable working payload bytes; excludes scalar metadata and allocator overhead.
    +/
    size_t payloadBytes() const scope pure nothrow @nogc
    {return (source.length+sums.length+references.length+cache.length)*8+state.length+coverage.length+constant.length+cacheState.length+keys.length*8;}
}
private bool extent(size_t n) pure nothrow @nogc{return n>0&&n<=extentMax;}
private bool stopped(scope FilterPlanLimits l){return l.cancelled !is null&&l.cancelled();}
private bool stopped(scope ImageOperationLimits l){return l.cancelled !is null&&l.cancelled();}
private bool common(size_t w,size_t h,size_t ax,size_t ay,KernelOperation op,KernelNormalization norm,double divisor)
pure nothrow @nogc
{return extent(w)&&extent(h)&&ax<w&&ay<h&&cast(uint)op<=KernelOperation.max&&cast(uint)norm<=KernelNormalization.max&&
    (norm!=KernelNormalization.divisor||(isFinite(divisor)&&divisor!=0));}
private bool normalize(scope double[] values,KernelNormalization norm,double divisor) pure nothrow @nogc
{
    double sum=0;
    foreach(v;values){if(!isFinite(v))return false;if(norm==KernelNormalization.sum)sum+=v;}
    if(norm==KernelNormalization.sum){if(!isFinite(sum)||sum==0)return false;divisor=sum;}
    if(norm!=KernelNormalization.none)foreach(ref v;values){v/=divisor;if(!isFinite(v))return false;}
    return true;
}
/++
Snapshot and prepare a direct kernel, before invoking any cancellation query.
Sum normalization preserves constant support exactly; ordinary ordered double
products/sums otherwise define numerical behavior. Failure leaves output unchanged.
Allocation Errors and cancellation-query exceptions propagate.
Params:
 kernel = Finite row-major coefficients, explicit operation/normalization and anchors.
 limits = Immutable and transient coefficient caps, plus cancellation.
 output = Replaced only after complete preparation and final cancellation check.
Returns: Success or invalidParameter/budgetExceeded/cancelled.
Throws: Allocation Errors and exceptions from the cancellation query.
+/
Result!(void,RasterImageError) tryPrepareConvolution(scope ConvolutionKernel kernel,scope FilterPlanLimits limits,ref ConvolutionPlan output)
{
    const ax=kernel.anchorX==size_t.max?kernel.width/2:kernel.anchorX,ay=kernel.anchorY==size_t.max?kernel.height/2:kernel.anchorY;
    size_t bytes;
    if(!common(kernel.width,kernel.height,ax,ay,kernel.operation,kernel.normalization,kernel.divisor)||
        !payload(kernel.width,kernel.height,1,8,bytes)||kernel.weights.length!=bytes/8)
        return Status.failure(RasterImageError.invalidParameter);
    if(bytes>limits.maxPlanBytes||bytes>limits.maxWorkBytes/2)return Status.failure(RasterImageError.budgetExceeded);
    auto data=kernel.weights.dup;
    if(stopped(limits))return Status.failure(RasterImageError.cancelled);
    if(!normalize(data,kernel.normalization,kernel.divisor))return Status.failure(RasterImageError.invalidParameter);
    auto candidate=ConvolutionPlan(data.idup,kernel.width,kernel.height,ax,ay,kernel.operation,false,kernel.normalization==KernelNormalization.sum);
    if(stopped(limits))return Status.failure(RasterImageError.cancelled);
    output=candidate;return Status.success();
}
/++
Prepare an explicit separable kernel. Intermediate filtering stays double and
is not clipped or quantized between passes. Sum normalization is per-axis;
divisor normalization divides horizontal weights only. Failure preserves output.
Params:
 kernel = Horizontal/vertical finite coefficients and explicit coordinate policy.
 limits = Retained weights and at most twice-weight transient payload caps.
 output = Atomically replaced prepared snapshot; copies share immutable weights.
Returns: Success or invalidParameter/budgetExceeded/cancelled.
Throws: Allocation Errors and exceptions from the cancellation query.
+/
Result!(void,RasterImageError) tryPrepareConvolution(scope SeparableKernel kernel,scope FilterPlanLimits limits,ref ConvolutionPlan output)
{
    const w=kernel.horizontal.length,h=kernel.vertical.length;
    const ax=kernel.anchorX==size_t.max?w/2:kernel.anchorX,ay=kernel.anchorY==size_t.max?h/2:kernel.anchorY;
    if(!common(w,h,ax,ay,kernel.operation,kernel.normalization,kernel.divisor)||w>size_t.max-h||(w+h)>size_t.max/8)
        return Status.failure(RasterImageError.invalidParameter);
    const bytes=(w+h)*8;
    if(bytes>limits.maxPlanBytes||bytes>limits.maxWorkBytes/2)return Status.failure(RasterImageError.budgetExceeded);
    auto data=new double[w+h];data[0..w]=kernel.horizontal[];data[w..$]=kernel.vertical[];
    if(stopped(limits))return Status.failure(RasterImageError.cancelled);
    const ynorm=kernel.normalization==KernelNormalization.divisor?KernelNormalization.none:kernel.normalization;
    if(!normalize(data[0..w],kernel.normalization,kernel.divisor)||!normalize(data[w..$],ynorm,1))return Status.failure(RasterImageError.invalidParameter);
    auto candidate=ConvolutionPlan(data.idup,w,h,ax,ay,kernel.operation,true,kernel.normalization==KernelNormalization.sum);
    if(stopped(limits))return Status.failure(RasterImageError.cancelled);
    output=candidate;return Status.success();
}
/// Prepare direct and separable kernels with UFCS; snapshots survive caller mutation.
@safe unittest
{
    double[4] weights=[1,2,3,4];auto kernel=ConvolutionKernel(2,2,weights[]);ConvolutionPlan plan;
    assert(kernel.tryPrepareConvolution(FilterPlanLimits(1024,2048),plan).hasValue);
    weights[]=0;auto copy=plan;plan=ConvolutionPlan.init;assert(copy.initialized&&copy.width==2&&!copy.isSeparable);
    auto split=SeparableKernel([1.,2.],[3.,4.]);
    assert(split.tryPrepareConvolution(FilterPlanLimits(1024,2048),plan).hasValue&&plan.isSeparable);
}

/// Sharpen independent numeric channels or declared RGB luminance; `.init` is channels.
enum UnsharpMode : ubyte
{
    /// Selected raw numeric planes, without color/alpha inference.
    channels,
    /// Three declared straight RGB channels; scale in linear light by sharpened XYZ-D65 Y.
    luminance
}
/// Threshold units; `.init` is raw sample units. Compare abs(original-blur) > threshold.
enum UnsharpThresholdUnits : ubyte
{
    /// Raw stored sample units, channels mode only.
    sample,
    /// Unsigned unit range / normalized floating samples, or normalized linear luminance.
    normalized
}
/// Straight RGB transfer used only in luminance mode; `.init` is linear.
enum UnsharpTransfer : ubyte
{
    /// Linear-light RGB components.
    linear,
    /// Encoded sRGB, decoded/re-encoded through color-d.
    srgb
}
/// Gaussian definition; `.init` is sigma one and auto ceil(3*sigma) support.
struct UnsharpKernel
{
    /// Finite standard deviation in source pixels, greater than zero and at most 32.
    double sigma=1;
    /// Radius 0..128; size_t.max chooses ceil(3*sigma). Radius zero is an impulse.
    size_t radius=size_t.max;
}
/// Unsharp pixel policy; `.init` sharpens independent channels with amount one/threshold zero.
struct UnsharpOptions
{
    /// Finite nonnegative detail multiplier; zero is exact identity.
    double amount=1;
    /// Finite nonnegative strict detail threshold, in the declared units.
    double threshold=0;
    /// Threshold interpretation; luminance requires normalized.
    UnsharpThresholdUnits units=UnsharpThresholdUnits.sample;
    /// Raw channel arithmetic or declared luminance processing.
    UnsharpMode mode=UnsharpMode.channels;
    /// Straight RGB transfer in luminance mode; no association/opacity inference.
    UnsharpTransfer transfer=UnsharpTransfer.linear;
    /// Declared red plane index, luminance mode only.
    size_t red=0;
    /// Declared green plane index, distinct from red/blue.
    size_t green=1;
    /// Declared blue plane index.
    size_t blue=2;
}
/// Immutable Gaussian smoothing plan for unsharp; `.init` is invalid.
struct UnsharpPlan
{
private:
    ConvolutionPlan blur;
    double scale=0;
    size_t support;
    this(ConvolutionPlan kernel,double sigma,size_t radius) pure nothrow @nogc{blur=kernel;scale=sigma;support=radius;}
public:
    /++ Detect prepared Gaussian state.
    Returns: False for `.init`. +/
    bool initialized() const scope pure nothrow @nogc{return blur.ready;}
    /++ Inspect Gaussian scale.
    Returns: Prepared sigma, zero for `.init`. +/
    double sigma() const scope pure nothrow @nogc{return scale;}
    /++ Inspect support.
    Returns: Prepared radius, zero for `.init`. +/
    size_t radius() const scope pure nothrow @nogc{return support;}
    /++ Count retained coefficients.
    Returns: Shared immutable payload bytes. +/
    size_t payloadBytes() const scope pure nothrow @nogc{return blur.payloadBytes;}
}
private bool gaussianShape(UnsharpKernel k,out size_t r) pure nothrow @nogc
{
    if(!isFinite(k.sigma)||k.sigma<=0||k.sigma>32)return false;
    r=k.radius==size_t.max?cast(size_t)ceil(3*k.sigma):k.radius;return r<=128;
}
/++
Prepare the shared sampled normalized Gaussian for unsharp masking. Reuses the
qualified structure-tensor coefficient arithmetic, including tiny-sigma impulses.
The work cap includes the temporary one-axis weights plus separable preparation.
Params:
 kernel = Explicit scale/radius, with auto ceil(3*sigma) support by default.
 limits = Retained and complete construction payload admission plus cancellation.
 output = Replaced only on success; unchanged on failure.
Returns: Success or invalidParameter/budgetExceeded/cancelled.
Throws: Allocation Errors and exceptions from the cancellation query.
+/
Result!(void,RasterImageError) tryPrepareUnsharp(scope UnsharpKernel kernel,scope FilterPlanLimits limits,ref UnsharpPlan output)
{
    size_t radius;if(!gaussianShape(kernel,radius))return Status.failure(RasterImageError.invalidParameter);
    const n=2*radius+1,temporary=n*8;
    const retained=2*n*8;
    if(retained>limits.maxPlanBytes||temporary+2*retained>limits.maxWorkBytes)return Status.failure(RasterImageError.budgetExceeded);
    if(stopped(limits))return Status.failure(RasterImageError.cancelled);
    auto weights=new double[n];gaussianWeights(kernel.sigma,radius,weights);
    auto remaining=limits;remaining.maxWorkBytes-=temporary;
    auto request=SeparableKernel(weights,weights);request.normalization=KernelNormalization.sum;
    ConvolutionPlan plan;const status=request.tryPrepareConvolution(remaining,plan);if(status.hasError)return status;
    auto candidate=UnsharpPlan(plan,kernel.sigma,radius);
    if(stopped(limits))return Status.failure(RasterImageError.cancelled);
    output=candidate;return Status.success();
}
/// Prepare a reusable Gaussian with explicit radius and bounded coefficient payload.
@safe unittest
{
    UnsharpPlan plan;auto kernel=UnsharpKernel(1,3);
    assert(kernel.tryPrepareUnsharp(FilterPlanLimits(4096,8192),plan).hasValue);
    assert(plan.initialized&&plan.radius==3&&plan.sigma==1);
}

private bool reserve(ref ConvolutionWorkspace w,size_t span,size_t components,size_t width,size_t rows,bool track,size_t budget)
{
    size_t sourceBytes,cacheBytes=0;
    if(!payload(span,1,components,8,sourceBytes)||(rows&&!payload(width,rows,1,8,cacheBytes)))return false;
    const ns=max(w.source.length,sourceBytes/8),na=max(w.sums.length,width),nr=max(w.references.length,track?width:0);
    const nc=max(w.cache.length,cacheBytes/8),nf=max(w.state.length,span),nv=max(w.coverage.length,width);
    const nt=max(w.constant.length,track?width:0),nh=max(w.cacheState.length,cacheBytes/8),nk=max(w.keys.length,rows);
    size_t total,overlap;
    bool add(size_t count,size_t item,size_t old)
    {
        if(count>size_t.max/item||count*item>size_t.max-total)return false;
        total+=count*item;if(count>old)overlap=max(overlap,old*item);return true;
    }
    if(!add(ns,8,w.source.length)||!add(na,8,w.sums.length)||!add(nr,8,w.references.length)||!add(nc,8,w.cache.length)||
       !add(nf,1,w.state.length)||!add(nv,1,w.coverage.length)||!add(nt,1,w.constant.length)||!add(nh,1,w.cacheState.length)||!add(nk,8,w.keys.length)||
       total>budget||overlap>budget-total)return false;
    if(ns>w.source.length)w.source=new double[ns];if(na>w.sums.length)w.sums=new double[na];
    if(nr>w.references.length)w.references=new double[nr];if(nc>w.cache.length)w.cache=new double[nc];
    if(nf>w.state.length)w.state=new ubyte[nf];if(nv>w.coverage.length)w.coverage=new ubyte[nv];
    if(nt>w.constant.length)w.constant=new ubyte[nt];if(nh>w.cacheState.length)w.cacheState=new ubyte[nh];
    if(nk>w.keys.length)w.keys=new long[nk];w.keys[]=long.max;return true;
}
private long offset(scope ConvolutionPlan p,bool vertical,size_t i) pure nothrow @nogc
{
    const a=cast(long)(vertical?p.ay:p.ax);
    return p.op==KernelOperation.correlation?cast(long)i-a:a-cast(long)i;
}
package(imagery) bool mapped(long coordinate,size_t extent,FilterBorder border,out size_t result) pure nothrow @nogc
{
    const n=cast(long)extent;
    if(coordinate>=0&&coordinate<n){result=cast(size_t)coordinate;return true;}
    if(border==FilterBorder.constant)return false;
    if(border==FilterBorder.replicate){result=coordinate<0?0:extent-1;return true;}
    if(extent==1){result=0;return true;}
    const period=border==FilterBorder.wrap?n:border==FilterBorder.reflect?2*n:2*(n-1);
    auto c=coordinate%period;if(c<0)c+=period;
    if(border==FilterBorder.reflect&&c>=n)c=period-1-c;
    else if(border==FilterBorder.mirror&&c>=n)c=period-c;
    result=cast(size_t)c;return true;
}
private bool optionsValid(SpatialFilterOptions o,size_t channels) pure nothrow @nogc
{
    return cast(uint)o.border<=FilterBorder.max&&cast(uint)o.clipping<=FilterClip.max&&isFinite(o.bias)&&
        (!o.borderValues.length||o.borderValues.length==channels)&&
        (o.clipping!=FilterClip.explicitRange||(isFinite(o.minimum)&&isFinite(o.maximum)&&o.minimum<=o.maximum));
}
private bool unsharpValid(UnsharpOptions o,SpatialFilterOptions f,scope const(bool)[] affected,size_t channels) pure nothrow @nogc
{
    if(!isFinite(o.amount)||o.amount<0||!isFinite(o.threshold)||o.threshold<0||cast(uint)o.mode>UnsharpMode.max||
       cast(uint)o.units>UnsharpThresholdUnits.max||cast(uint)o.transfer>UnsharpTransfer.max||f.bias!=0)return false;
    if(o.mode==UnsharpMode.luminance)
    {
        if(o.units!=UnsharpThresholdUnits.normalized||f.clipping!=FilterClip.automatic||o.red>=channels||o.green>=channels||o.blue>=channels||
            o.red==o.green||o.red==o.blue||o.green==o.blue)return false;
        foreach(c;0..channels)if(affected[c]!=(c==o.red||c==o.green||c==o.blue))return false;
    }
    return true;
}
private double maximum(T)() pure nothrow @nogc
{static if(is(T==ubyte)||is(T==ushort))return T.max;else return 1;}
private bool rgbValue(T)(double r,double g,double b,UnsharpTransfer transfer,out LinearSRgbd rgb) pure nothrow @nogc
{
    r/=maximum!T;g/=maximum!T;b/=maximum!T;
    if(!isFinite(r)||!isFinite(g)||!isFinite(b)||r<0||g<0||b<0||r>1||g>1||b>1)return false;
    rgb=transfer==UnsharpTransfer.srgb?SRgbd(r,g,b).toLinear:LinearSRgbd(r,g,b);return true;
}
private double constantAt(scope SpatialFilterOptions f,size_t c) pure nothrow @nogc
{return f.borderValues.length?f.borderValues[c]:0;}
private Status gather(T,bool luma)(scope RasterView!T source,scope RasterView!ubyte validity,
    long firstX,long virtualY,size_t span,size_t channel,scope SpatialFilterOptions options,
    UnsharpOptions sharp,bool bounded,ref ConvolutionWorkspace workspace)
{
    size_t sy;const insideY=mapped(virtualY,source.height,options.border,sy);
    foreach(x;0..span)
    {
        size_t sx;const insideX=mapped(firstX+cast(long)x,source.width,options.border,sx);
        workspace.state[x]=cast(ubyte)(!insideY||!insideX||validAt(validity,sx,sy));
    }
    enum components=luma?3:1;
    foreach(i;0..components)
    {
        const c=luma?(i==0?sharp.red:i==1?sharp.green:sharp.blue):channel;
        if(!insideY)
        {
            foreach(x;0..span)workspace.source[x*components+i]=constantAt(options,c);
            continue;
        }
        const loaded=source.withPlane(c,(scope ref const RasterPlaneWindow!T plane) @safe nothrow @nogc {
            scope auto row=plane.row(sy);
            foreach(x;0..span)if(workspace.state[x])
            {
                size_t sx;const insideX=mapped(firstX+cast(long)x,source.width,options.border,sx);
                workspace.source[x*components+i]=insideX?cast(double)row.load(sx):constantAt(options,c);
            }
        });
        if(!loaded)return Status.failure(RasterImageError.sampleFailure);
    }
    foreach(x;0..span)if(workspace.state[x])
    {
        static if(luma)
        {
            LinearSRgbd rgb;
            if(!rgbValue!T(workspace.source[3*x],workspace.source[3*x+1],workspace.source[3*x+2],sharp.transfer,rgb))workspace.state[x]=2;
            else workspace.source[3*x]=rgb.toXyzD65.y;
        }
        else
        {
            const v=workspace.source[x];
            if(!isFinite(v)||(bounded&&(v<0||v>maximum!T)))workspace.state[x]=2;
        }
    }
    return Status.success();
}
private void accumulate(ref ConvolutionWorkspace w,size_t x,double value,double weight,bool unit) pure nothrow @nogc
{
    if(unit)
    {
        if(!w.constant[x]){w.constant[x]=1;w.references[x]=value;}
        else if(w.constant[x]==1&&value!=w.references[x])w.constant[x]=2;
    }
    w.sums[x]+=value*weight;
}
private T stored(T)(double value) pure nothrow @nogc
{static if(is(T==ubyte)||is(T==ushort))return cast(T)floor(min(cast(double)T.max,max(0.,value))+.5);else return cast(T)value;}
private bool store(T)(scope WritableRasterView!T output,size_t c,size_t x,size_t y,double value,SpatialFilterOptions f) nothrow @nogc
{
    if(!isFinite(value))return false;
    if(f.clipping==FilterClip.explicitRange)value=min(f.maximum,max(f.minimum,value));
    const result=stored!T(value);
    static if(is(T==float)||is(T==double))if(!isFinite(result))return false;
    return output.trySetSample(c,x,y,result);
}
private bool originalRgb(T)(scope RasterView!T source,size_t x,size_t y,UnsharpOptions o,out LinearSRgbd rgb) nothrow @nogc
{
    T r,g,b;
    return source.trySample(o.red,x,y,r)&&source.trySample(o.green,x,y,g)&&source.trySample(o.blue,x,y,b)&&rgbValue!T(r,g,b,o.transfer,rgb);
}
private Result!(RasterLease!T,RasterImageError) execute(T,bool sharpening,bool luma)(scope RasterView!T source,Region2D roi,
    scope const(bool)[] affected,scope ConvolutionPlan plan,UnsharpOptions sharp,scope SpatialFilterOptions options,
    scope ImageOperationLimits limits,ref ConvolutionWorkspace workspace,scope RasterView!ubyte selection,scope RasterView!ubyte validity,
    bool disabled=false) if(supported!T)
{
    alias R=Result!(RasterLease!T,RasterImageError);
    const checked=preflight(source,roi,selection);if(checked.hasError)return R.failure(checked.error());
    const mask=preflight(source,roi,validity);if(mask.hasError)return R.failure(mask.error());
    if(!extent(source.width)||!extent(source.height)||!optionsValid(options,source.planeCount))return R.failure(RasterImageError.invalidParameter);
    if(affected.length!=source.planeCount)return R.failure(RasterImageError.invalidChannels);
    static if(sharpening)if(!unsharpValid(sharp,options,affected,source.planeCount))return R.failure(RasterImageError.invalidParameter);
    if(!disabled&&!plan.ready)return R.failure(RasterImageError.invalidParameter);
    size_t bytes;bool active=false;foreach(flag;affected)active|=flag;
    if(!payload(roi.width,roi.height,source.planeCount,T.sizeof,bytes))return R.failure(RasterImageError.invalidParameter);
    if(bytes>limits.maxResultBytes||workspace.payloadBytes>limits.maxWorkBytes)return R.failure(RasterImageError.budgetExceeded);
    if(stopped(limits))return R.failure(RasterImageError.cancelled);
    size_t span=0;long first=0,dx=0;
    if(active&&!disabled)
    {
        span=roi.width+plan.w-1;dx=min(offset(plan,false,0),offset(plan,false,plan.w-1));first=cast(long)roi.x+dx;
        if(!reserve(workspace,span,luma?3:1,roi.width,plan.split?plan.h:0,plan.unit,limits.maxWorkBytes))return R.failure(RasterImageError.budgetExceeded);
    }
    RasterLease!T candidate;
    if(!allocateRaster(roi.width,roi.height,source.planeCount,bytes,candidate))return R.failure(RasterImageError.allocationFailed);
    bool writable;scope auto output=candidate.tryWritableView(writable);
    if(!writable)return R.failure(RasterImageError.allocationFailed);
    // Raw copy is intentional: inactive planes/coverage and disabled edits
    // preserve NaN payloads, signed zero, alpha and auxiliary values.
    foreach(y;0..roi.height)
    {
        if(stopped(limits))return R.failure(RasterImageError.cancelled);
        foreach(x;0..roi.width)foreach(c;0..source.planeCount)
        {T value;if(!source.trySample(c,roi.x+x,roi.y+y,value)||!output.trySetSample(c,x,y,value))return R.failure(RasterImageError.sampleFailure);}
    }
    if(!active||disabled)
    {if(stopped(limits))return R.failure(RasterImageError.cancelled);return rasterSuccess!RasterImageError(candidate);}
    const bounded=sharpening&&sharp.units==UnsharpThresholdUnits.normalized;
    foreach(channel;0..(luma?1:source.planeCount))
    {
        if(!luma&&!affected[channel])continue;
        workspace.keys[]=long.max;
        Status horizontal(long virtualY)
        {
            const slot=cast(size_t)((virtualY%cast(long)plan.h+cast(long)plan.h)%cast(long)plan.h);
            if(workspace.keys[slot]==virtualY)return Status.success();
            if(stopped(limits))return Status.failure(RasterImageError.cancelled);
            const loaded=gather!(T,luma)(source,validity,first,virtualY,span,channel,options,sharp,bounded,workspace);
            if(loaded.hasError)return loaded;
            foreach(x;0..roi.width)
            {
                double sum=0,reference=0;bool seen=false,constant=true,bad=false;
                foreach(k;0..plan.w)
                {
                    const weight=plan.coefficients[k];if(weight==0)continue;
                    const i=cast(size_t)(cast(long)x+offset(plan,false,k)-dx);
                    if(workspace.state[i]!=1){bad=true;continue;}
                    const value=workspace.source[i*(luma?3:1)];
                    if(!seen){seen=true;reference=value;}else if(constant&&value!=reference)constant=false;
                    sum+=value*weight;
                }
                const value=plan.unit&&seen&&constant?reference:sum;
                workspace.cache[slot*roi.width+x]=value;
                workspace.cacheState[slot*roi.width+x]=cast(ubyte)(!bad&&isFinite(value));
            }
            workspace.keys[slot]=virtualY;return Status.success();
        }
        foreach(y;0..roi.height)
        {
            if(stopped(limits))return R.failure(RasterImageError.cancelled);
            bool edit=false;
            foreach(x;0..roi.width)
            {
                ubyte coverage=255;
                if(selection.planeCount&&!selection.trySample(0,roi.x+x,roi.y+y,coverage))return R.failure(RasterImageError.sampleFailure);
                workspace.coverage[x]=coverage;edit|=coverage!=0;
            }
            if(!edit)continue;
            workspace.sums[0..roi.width]=0;
            if(plan.unit)workspace.constant[0..roi.width]=0;
            foreach(ky;0..plan.h)
            {
                const virtualY=cast(long)(roi.y+y)+offset(plan,true,ky);
                if(plan.split)
                {
                    const weight=plan.coefficients[plan.w+ky];if(weight==0)continue;
                    const row=horizontal(virtualY);if(row.hasError)return R.failure(row.error());
                    const slot=cast(size_t)((virtualY%cast(long)plan.h+cast(long)plan.h)%cast(long)plan.h);
                    foreach(x;0..roi.width)if(workspace.coverage[x])
                    {
                        if(!workspace.cacheState[slot*roi.width+x])return R.failure(RasterImageError.invalidSample);
                        accumulate(workspace,x,workspace.cache[slot*roi.width+x],weight,plan.unit);
                    }
                }
                else
                {
                    bool used=false;foreach(v;plan.coefficients[ky*plan.w..(ky+1)*plan.w])used|=v!=0;if(!used)continue;
                    if(stopped(limits))return R.failure(RasterImageError.cancelled);
                    const row=gather!(T,luma)(source,validity,first,virtualY,span,channel,options,sharp,bounded,workspace);
                    if(row.hasError)return R.failure(row.error());
                    foreach(kx;0..plan.w)
                    {
                        const weight=plan.coefficients[ky*plan.w+kx];if(weight==0)continue;
                        const at=offset(plan,false,kx)-dx;
                        foreach(x;0..roi.width)if(workspace.coverage[x])
                        {
                            const i=cast(size_t)(cast(long)x+at);
                            if(workspace.state[i]!=1)return R.failure(RasterImageError.invalidSample);
                            accumulate(workspace,x,workspace.source[i*(luma?3:1)],weight,plan.unit);
                        }
                    }
                }
            }
            foreach(x;0..roi.width)if(workspace.coverage[x])
            {
                double filtered=plan.unit&&workspace.constant[x]==1?workspace.references[x]:workspace.sums[x];
                if(!isFinite(filtered))return R.failure(RasterImageError.invalidSample);
                const coverage=workspace.coverage[x]/255.0;
                static if(luma)
                {
                    LinearSRgbd rgb;
                    if(!validAt(validity,roi.x+x,roi.y+y)||!originalRgb(source,roi.x+x,roi.y+y,sharp,rgb))return R.failure(RasterImageError.invalidSample);
                    const luminance=rgb.toXyzD65.y,detail=luminance-filtered;
                    if(abs(detail)<=sharp.threshold)continue;
                    const desired=luminance+sharp.amount*detail;
                    if(!isFinite(desired))return R.failure(RasterImageError.invalidSample);
                    const target=min(1.,max(0.,desired)),ratio=luminance>0?target/luminance:0;
                    if(!isFinite(ratio))return R.failure(RasterImageError.invalidSample);
                    double[3] values=[rgb.r,rgb.g,rgb.b];
                    foreach(ref v;values){const mapped=v*ratio;if(!isFinite(mapped))return R.failure(RasterImageError.invalidSample);v=min(1.,max(0.,v+coverage*(mapped-v)));}
                    auto result=LinearSRgbd(values[0],values[1],values[2]);
                    if(sharp.transfer==UnsharpTransfer.srgb){const encoded=result.toSRgb;values=[encoded.r,encoded.g,encoded.b];}
                    else values=[result.r,result.g,result.b];
                    foreach(i;0..3)
                    {const c=i==0?sharp.red:i==1?sharp.green:sharp.blue;if(!store(output,c,x,y,values[i]*maximum!T,SpatialFilterOptions.init))return R.failure(RasterImageError.invalidSample);}
                }
                else
                {
                    T original;
                    static if(sharpening)
                    {
                        if(!validAt(validity,roi.x+x,roi.y+y)||!source.trySample(channel,roi.x+x,roi.y+y,original)||!isFinite(cast(double)original))return R.failure(RasterImageError.invalidSample);
                        const detail=cast(double)original-filtered;
                        const scale=sharp.units==UnsharpThresholdUnits.normalized?maximum!T:1;
                        const threshold=sharp.threshold>double.max/scale?double.max:sharp.threshold*scale;
                        if(abs(detail)<=threshold)continue;
                        filtered=cast(double)original+sharp.amount*detail;
                    }
                    else filtered+=options.bias;
                    if(!isFinite(filtered))return R.failure(RasterImageError.invalidSample);
                    if(workspace.coverage[x]!=255)
                    {
                        if(!validAt(validity,roi.x+x,roi.y+y)||!source.trySample(channel,roi.x+x,roi.y+y,original)||!isFinite(cast(double)original))return R.failure(RasterImageError.invalidSample);
                        filtered=cast(double)original+coverage*(filtered-cast(double)original);
                    }
                    if(!store(output,channel,x,y,filtered,options))return R.failure(RasterImageError.invalidSample);
                }
            }
        }
    }
    if(stopped(limits))return R.failure(RasterImageError.cancelled);
    return rasterSuccess!RasterImageError(candidate);
}

/++
Filter selected raw numeric planes through a prepared kernel. Read full-source
halos and apply the declared border at source-view edges; ROI partitions retain
the same ordered taps. The new owner cannot overlap source. No transfer or alpha
interpretation is inferred. Unselected planes and zero coverage copy raw bits.
Positive coverage requires finite/available nonzero dependencies; fractional
coverage also needs the original pixel. Bias precedes coverage; clipping and
unsigned saturation/half-up rounding occur once at publication. Floating numeric
overshoot is retained unless explicitly clipped. Outside the exact sum-normalized constant-support shortcut, nonrepresentable
intermediate or output computations fail, even if a different evaluation order might fit.

Scratch includes a virtual source row, output accumulators and, for separable
plans, a horizontal-row ring, never a full frame. Retained capacity/growth overlap
must fit the work cap even for smaller later calls. Failure publishes no partial
owner; source is unchanged. Workspace capacity and partially computed scratch
may change on failure. Allocation Errors and cancellation-query exceptions
propagate. Keep all borrowed source/mask/options backing stable; workspaces are
single-active-call only. Cancellation is queried per gather/output row and before
publication. Payload caps exclude existing inputs, metadata and allocator/GC overhead.

Params:
 T = ubyte, ushort, float or double; output retains T.
 source = Borrowed checked planar/interleaved/signed-stride raster, positive axes <=2^30.
 roi = Source-view-relative output rectangle; halo reads extend beyond this rectangle.
 affected = One flag per source plane; leave alpha/auxiliary false to preserve them.
 plan = Valid immutable direct or separable kernel; existing plan is not new scratch.
 options = Explicit border/raw constants, bias and output clipping.
 limits = New pixel/working-payload caps and synchronous cancellation.
 workspace = Reusable row/ring buffers; do not copy or reenter.
 selection = Absent or full-source byte coverage; byte/255 is editing strength.
 validity = Absent or full-source availability bytes; zero means unavailable, not alpha.
Returns: Independent complete raster owner or RasterImageError; no output owner on failure.
Throws: Allocation Errors and exceptions from the cancellation query.
+/
Result!(RasterLease!T,RasterImageError) tryConvolveOwned(T)(scope RasterView!T source,Region2D roi,
    scope const(bool)[] affected,scope ConvolutionPlan plan,scope SpatialFilterOptions options,
    scope ImageOperationLimits limits,ref ConvolutionWorkspace workspace,
    scope RasterView!ubyte selection=RasterView!ubyte.init,scope RasterView!ubyte validity=RasterView!ubyte.init)
if(supported!T)
{return execute!(T,false,false)(source,roi,affected,plan,UnsharpOptions.init,options,limits,workspace,selection,validity);}

/++
Prepare a supplied direct/separable kernel and filter once. The work cap includes
coefficient preparation and the live plan plus row scratch. The prepared overload
reuses setup for repeated calls; numerical, failure and mask rules are identical.
Params:
 T = ubyte, ushort, float or double, preserved in output.
 K = ConvolutionKernel or SeparableKernel; borrowed coefficient arrays are snapshotted.
 source = Stable borrowed checked source pixels.
 roi = Nonempty output ROI in source-view coordinates.
 affected = Explicit per-plane editing flags.
 kernel = Direct/separable coefficients, anchors, operation and normalization.
 options = Full-source border, raw constants, bias and clipping.
 limits = Complete pixel/temporary payload caps and cancellation.
 selection = Optional full-source editing coverage, independent of validity.
 validity = Optional full-source strict availability.
Returns: Complete owner or RasterImageError; no partial owner on failure.
Throws: Allocation Errors and exceptions from the cancellation query.
+/
Result!(RasterLease!T,RasterImageError) tryConvolveOwned(T,K)(scope RasterView!T source,Region2D roi,
    scope const(bool)[] affected,scope K kernel,scope SpatialFilterOptions options,scope ImageOperationLimits limits,
    scope RasterView!ubyte selection=RasterView!ubyte.init,scope RasterView!ubyte validity=RasterView!ubyte.init)
if(supported!T&&(is(K==ConvolutionKernel)||is(K==SeparableKernel)))
{
    alias R=Result!(RasterLease!T,RasterImageError);
    ConvolutionPlan plan;const prepared=kernel.tryPrepareConvolution(FilterPlanLimits(limits.maxWorkBytes,limits.maxWorkBytes,limits.cancelled),plan);
    if(prepared.hasError)return R.failure(prepared.error());
    auto remaining=limits;remaining.maxWorkBytes-=plan.payloadBytes;ConvolutionWorkspace workspace;
    return source.tryConvolveOwned(roi,affected,plan,options,remaining,workspace,selection,validity);
}

/// Convolve selected channels with UFCS and retain the independent result.
@system unittest
{
    import core.stdc.stdlib : malloc;
    import std.exception : enforce;
    import raster : OwnedByteResource,PlaneByteLayout,tryAdoptMallocResource,tryImportOwnedRaster;
    auto memory=cast(ubyte*)malloc(3);enforce(memory !is null);memory[0..3]=[cast(ubyte)2,7,4];
    OwnedByteResource bytes;enforce(tryAdoptMallocResource(memory,3,bytes));
    PlaneByteLayout[1] layout=[PlaneByteLayout(0,3,1)];RasterLease!ubyte source;
    const roi=Region2D(0,0,3,1);enforce(tryImportOwnedRaster!ubyte(bytes,layout[],roi,source).ok);
    bool[1] selected=[true];double[3] taps=[1,0,1];
    auto result=source.view.tryConvolveOwned(roi,selected[],ConvolutionKernel(3,1,taps[]),SpatialFilterOptions.init,ImageOperationLimits(4096,65536));
    enforce(result.hasValue);auto output=result.value();ubyte v;
    enforce(output.view.trySample(0,1,0,v)&&v==6);
}

/++
Sharpen through a prepared Gaussian plan. Channels mode uses raw original +
amount*(original-blur); normalized thresholds scale unsigned maxima and require
floating halo samples in [0,1]. Luminance mode requires normalized thresholds and
three distinct declared straight-RGB channels, exactly matching affected flags.
Transfer decoding and XYZ-D65 Y use color-d. Sharpen Y, clamp desired Y to [0,1],
rescale linear RGB by Y'/Y (black stays black), blend coverage in linear RGB, clip
to gamut and re-encode. Chromaticity is preserved until gamut clipping. Other
planes, including alpha, are copied and do not weight the blur: luminance mode
is explicitly opacity-independent, not premultiplied/alpha-aware processing.

Amount zero preserves original bits without numeric/availability dependencies.
Valid requests are still required. A positive-amount active pixel needs its
finite/available original and Gaussian support; abs(detail)<=threshold then
preserves original bits and bypasses clipping. This operation forbids bias and luminance explicit-range clipping.
All remaining geometry, ownership, budget, cancellation and exception rules are
those of tryConvolveOwned. No partial owner is published on failure.
Params:
 T = ubyte, ushort, float or double; output retains T.
 source = Borrowed source and stable backing, positive axes <=2^30.
 roi = Source-view-relative output region; Gaussian reads full-source halos.
 affected = Selected numeric planes; luminance requires exactly its three RGB flags.
 plan = Successfully prepared immutable Gaussian.
 sharp = Amount, threshold units, channel/luminance and declared RGB transfer/indices.
 options = Border/raw constants and clipping; bias must be zero.
 limits = Result/retained working payload caps and cancellation.
 workspace = Reusable noncopyable row/ring buffers, one active call.
 selection = Absent or full-source byte editing coverage.
 validity = Absent or full-source strict availability, independent of alpha.
Returns: Independent sharpened owner or RasterImageError; scratch may change on failure.
Throws: Allocation Errors and exceptions from the cancellation query.
+/
Result!(RasterLease!T,RasterImageError) tryUnsharpMaskOwned(T)(scope RasterView!T source,Region2D roi,
    scope const(bool)[] affected,scope UnsharpPlan plan,UnsharpOptions sharp,scope SpatialFilterOptions options,
    scope ImageOperationLimits limits,ref ConvolutionWorkspace workspace,
    scope RasterView!ubyte selection=RasterView!ubyte.init,scope RasterView!ubyte validity=RasterView!ubyte.init)
if(supported!T)
{
    alias R=Result!(RasterLease!T,RasterImageError);
    if(!plan.initialized)return R.failure(RasterImageError.invalidParameter);
    if(sharp.mode==UnsharpMode.luminance)
        return execute!(T,true,true)(source,roi,affected,plan.blur,sharp,options,limits,workspace,selection,validity,sharp.amount==0);
    return execute!(T,true,false)(source,roi,affected,plan.blur,sharp,options,limits,workspace,selection,validity,sharp.amount==0);
}

/++
Prepare the Gaussian and sharpen once. Coefficient construction and the live
plan/scratch fit the work cap. Valid amount-zero requests copy raw pixels without
building a kernel or requiring working allocation. Prefer the prepared overload
when grids share Gaussian settings. Other unsharp contracts are identical.
Params:
 T = ubyte, ushort, float or double.
 source = Stable borrowed source pixels.
 roi = Source-view-relative output rectangle.
 affected = Explicit numeric channel flags or exactly the declared RGB flags.
 kernel = Sigma/radius definition; no color or physical scale inference.
 sharp = Explicit amount, threshold/units, mode and transfer/indices.
 options = Border/raw constants and clipping; no bias.
 limits = Complete pixel/temporary payload caps and cancellation.
 selection = Optional full-source editing coverage.
 validity = Optional full-source strict availability.
Returns: Complete independent owner or RasterImageError; no partial owner on failure.
Throws: Allocation Errors and exceptions from the cancellation query.
+/
Result!(RasterLease!T,RasterImageError) tryUnsharpMaskOwned(T)(scope RasterView!T source,Region2D roi,
    scope const(bool)[] affected,UnsharpKernel kernel,UnsharpOptions sharp,scope SpatialFilterOptions options,
    scope ImageOperationLimits limits,scope RasterView!ubyte selection=RasterView!ubyte.init,
    scope RasterView!ubyte validity=RasterView!ubyte.init)
if(supported!T)
{
    alias R=Result!(RasterLease!T,RasterImageError);
    size_t radius;if(!gaussianShape(kernel,radius))return R.failure(RasterImageError.invalidParameter);
    ConvolutionWorkspace workspace;
    if(sharp.amount==0)
    {
        if(sharp.mode==UnsharpMode.luminance)return execute!(T,true,true)(source,roi,affected,ConvolutionPlan.init,sharp,options,limits,workspace,selection,validity,true);
        return execute!(T,true,false)(source,roi,affected,ConvolutionPlan.init,sharp,options,limits,workspace,selection,validity,true);
    }
    UnsharpPlan plan;const prepared=kernel.tryPrepareUnsharp(FilterPlanLimits(limits.maxWorkBytes,limits.maxWorkBytes,limits.cancelled),plan);
    if(prepared.hasError)return R.failure(prepared.error());
    auto remaining=limits;remaining.maxWorkBytes-=plan.payloadBytes;
    return source.tryUnsharpMaskOwned(roi,affected,plan,sharp,options,remaining,workspace,selection,validity);
}

/// Compose a supplied kernel and unsharp masking with UFCS, retaining independent owners.
@system unittest
{
    import core.stdc.stdlib : malloc;
    import std.exception : enforce;
    import raster : OwnedByteResource,PlaneByteLayout,tryAdoptMallocResource,tryImportOwnedRaster;
    auto memory=cast(ubyte*)malloc(3);enforce(memory !is null);memory[0..3]=[cast(ubyte)0,255,0];
    OwnedByteResource backing;enforce(tryAdoptMallocResource(memory,3,backing));
    PlaneByteLayout[1] layout=[PlaneByteLayout(0,3,1)];RasterLease!ubyte input;
    const roi=Region2D(0,0,3,1);enforce(tryImportOwnedRaster!ubyte(backing,layout[],roi,input).ok);
    bool[1] affected=[true];double[3] weights=[1,1,1];auto kernel=ConvolutionKernel(3,1,weights[]);kernel.normalization=KernelNormalization.sum;
    auto limits=ImageOperationLimits(4096,65536);
    auto smoothed=input.view.tryConvolveOwned(roi,affected[],kernel,SpatialFilterOptions.init,limits);
    enforce(smoothed.hasValue);auto output=smoothed.value();ubyte v;enforce(output.view.trySample(0,1,0,v)&&v==85);
    UnsharpOptions sharp;sharp.amount=1;
    auto sharpened=output.view.tryUnsharpMaskOwned(roi,affected[],UnsharpKernel(1,2),sharp,SpatialFilterOptions.init,limits);
    enforce(sharpened.hasValue);
}
