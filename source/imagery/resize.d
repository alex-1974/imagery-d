/++
Resize supplied rasters, build thumbnails and generate caller-controlled overviews.
Start with `tryResizeOwned`; reuse `ResizePlan` and `ResizeWorkspace` for repeated
grids. Import `ImageOperationLimits` and `RasterImageError` from
`imagery.raster_ops`. All owners reuse raster-d; color math uses color-d.

No color/alpha meaning is inferred from plane count. Explicit color modes filter
in linear premultiplied light. Numeric planes retain raw units and sample type.
See ADR 0032 and the resize guide for geometry, payload and failure contracts.
+/
module imagery.resize;

import imagery.raster_ops : ImageOperationLimits, RasterImageError, payload, preflight,
    allocateRaster, validAt;
import imagery.result : Result, rasterSuccess;
import imagery.sampling : nearestAxis, linearAxis, areaOverlapWeight;
import raster : RasterView, WritableRasterView, RasterLease, Region2D, RasterPlaneWindow, withPlane;
import color : SRgbd, LinearSRgbd, makeSRgb8Decoder, toLinear, toSRgb;
import color.alpha : Alpha, Premultiplied, premultiply, unpremultiply;
import std.algorithm : min, max;
import std.math : abs, ceil, floor, isFinite, sin, PI;

@safe:
private alias Status=Result!(void,RasterImageError);
private enum supported(T)=is(T==ubyte)||is(T==ushort)||is(T==float)||is(T==double);
private enum maxExtent=1UL<<30;
private immutable decode8=makeSRgb8Decoder!double();

/// Same-extent filter. Weighted kernels use normalized separable coefficients.
enum ResizeFilter : ubyte
{
    /// Exact nearest center; halfway ties select the higher source index.
    nearest,
    /// Triangle kernel; support one before optional reduction widening.
    bilinear,
    /// Exact pixel-cell overlap; valid for reduction and enlargement.
    area,
    /// Catmull–Rom cubic, parameter a=-.5, support two; signed weights.
    bicubic,
    /// Three-lobe windowed sinc, support three; signed weights.
    lanczos3
}
/++
Declare sample roles and transfer/association; numeric accepts any plane count.
All color modes divide ubyte/ushort components, including alpha, by T.max.
Floating color components must already be finite [0,1]; no automatic scaling
of 0..255 floating images occurs. Linear-premultiplied RGB must also be at most
alpha. Numeric mode retains raw units and does not infer a color/alpha role.
`ResizeOptions.pixels` selects this contract; warp uses the same declaration.
+/
enum ResizePixels : ubyte
{
    /// Independent raw numeric planes, with no transfer or alpha inference.
    numeric,
    /// Exactly three encoded sRGB channels; opaque alpha is implicit.
    srgbRgb,
    /// Exactly four encoded sRGB/straight-alpha channels.
    srgbRgba,
    /// Exactly three linear-light RGB channels; opaque alpha is implicit.
    linearRgb,
    /// Exactly four linear-light RGB/straight-alpha channels.
    linearRgba,
    /// Exactly four linear-premultiplied RGBA channels; RGB must not exceed alpha.
    linearPremultipliedRgba
}
/// Availability is independent of alpha and numerical sample values.
enum ResizeValidity : ubyte
{
    /// Reject an unavailable tap with nonzero weight.
    strict,
    /// Renormalize available support; nearest/bilinear/area only, no empty support.
    exclude
}
/// Numerical output range; color always clips to its valid premultiplied cone.
enum ResizeClip : ubyte
{
    /// Saturate unsigned storage; preserve floating numeric overshoot.
    automatic,
    /// Clip numeric output to the explicit finite minimum/maximum before storage conversion.
    explicitRange
}
/// Per-operation sample interpretation; geometry plans can be reused across these policies.
struct ResizeOptions
{
    /// Roles/transfer/association; default independent raw numeric planes.
    ResizePixels pixels=ResizePixels.numeric;
    /// Strict availability by default; no numeric NoData inference.
    ResizeValidity validity=ResizeValidity.strict;
    /// Optional numeric clipping policy; explicitRange is unsupported for color.
    ResizeClip clipping=ResizeClip.automatic;
    /// Lower output bound in raw numeric units, used only with explicitRange.
    double minimum=0;
    /// Upper output bound in raw numeric units, used only with explicitRange.
    double maximum=1;
}
/// Explicit geometry, filter and plan-construction budgets. `.init` is invalid.
struct ResizePlanRequest
{
    /// Source ROI width, positive and at most 2^30.
    size_t sourceWidth;
    /// Source ROI height, positive and at most 2^30.
    size_t sourceHeight;
    /// Full target-grid width, positive and at most 2^30.
    size_t width;
    /// Full target-grid height, positive and at most 2^30.
    size_t height;
    /// Same-cell-extent reconstruction/integration filter; default bilinear.
    ResizeFilter filter=ResizeFilter.bilinear;
    /// Widen triangle/cubic/Lanczos support independently on reduced axes.
    bool antialias=true;
    /// Maximum immutable coefficient/offset payload; excludes scalar metadata.
    size_t maxPlanBytes;
    /// Maximum reachable construction payload, including mutable staging plus immutable copies.
    size_t maxWorkBytes;
    /// Optional synchronous cancellation; exceptions propagate without publication.
    bool delegate() @safe cancelled;
}

private struct Tap { size_t index;double weight; }
/// Immutable source-independent coefficient geometry; copying shares read-only GC storage.
struct ResizePlan
{
private:
    immutable(Tap)[] xt,yt;
    immutable(size_t)[] xo,yo;
    size_t sw,sh,tw,th,rows;
    ResizeFilter kind;
    bool aa,ready;
    this(immutable(Tap)[] x,immutable(Tap)[] y,immutable(size_t)[] ox,immutable(size_t)[] oy,
        scope ResizePlanRequest request,size_t cacheRows) pure nothrow @nogc
    {xt=x;yt=y;xo=ox;yo=oy;sw=request.sourceWidth;sh=request.sourceHeight;
     tw=request.width;th=request.height;kind=request.filter;aa=request.antialias;rows=cacheRows;ready=true;}
public:
    /++ Detect successful preparation, including identity grids.
    Returns: False for `.init`; true only after checked preparation.
    +/
    bool initialized() const scope pure nothrow @nogc{return ready;}
    /++ Inspect the full target width, independent of any output partition.
    Returns: Full target-grid width, zero for `.init`.
    +/
    size_t width() const scope pure nothrow @nogc{return tw;}
    /++ Inspect the full target height, independent of any output partition.
    Returns: Full target-grid height, zero for `.init`.
    +/
    size_t height() const scope pure nothrow @nogc{return th;}
    /++ Inspect the source-ROI width used to prepare this grid.
    Returns: Source width, zero for `.init`.
    +/
    size_t sourceWidth() const scope pure nothrow @nogc{return sw;}
    /++ Inspect the source-ROI height used to prepare this grid.
    Returns: Source height, zero for `.init`.
    +/
    size_t sourceHeight() const scope pure nothrow @nogc{return sh;}
    /++ Inspect retained coefficient/offset storage, excluding scalar metadata and GC overhead.
    Returns: Immutable payload bytes; shared copies do not duplicate this storage.
    +/
    size_t payloadBytes() const scope pure nothrow @nogc
    {return (xt.length+yt.length)*Tap.sizeof+(xo.length+yo.length)*size_t.sizeof;}
}
/// Reusable gather/output-row and horizontal-row-ring storage; one active operation at a time.
struct ResizeWorkspace
{
private:
    double[] gathered,cache,pixel;
    ubyte[] flags,cacheFlags;
    size_t[] keys;
    @disable this(double[] a,double[] b,double[] c,ubyte[] d,ubyte[] e,size_t[] f);
public:
    /// Mutable scratch cannot be copied; pass by ref and do not use reentrantly.
    @disable this(this);
    /++ Count all retained reusable array capacity, even for a smaller later operation.
    Returns: Reachable working payload bytes, excluding metadata/allocator overhead.
    +/
    size_t payloadBytes() const scope pure nothrow @nogc
    {return (gathered.length+cache.length+pixel.length)*double.sizeof+
        flags.length+cacheFlags.length+keys.length*size_t.sizeof;}
}

private bool cancelled(scope ImageOperationLimits limits)
{return limits.cancelled !is null&&limits.cancelled();}
private bool cancelled(scope ResizePlanRequest r)
{return r.cancelled !is null&&r.cancelled();}
private bool extent(size_t n) pure nothrow @nogc {return n>0&&n<=maxExtent;}
package(imagery) double kernel(ResizeFilter filter,double x) pure nothrow @nogc
{
    x=abs(x);
    final switch(filter)
    {
        case ResizeFilter.nearest:return x<=.5?1:0;
        case ResizeFilter.area:return 0;
        case ResizeFilter.bilinear:return x<1?1-x:0;
        case ResizeFilter.bicubic:
            if(x<1)return ((1.5*x-2.5)*x)*x+1;
            return x<2?((-.5*x+2.5)*x-4)*x+2:0;
        case ResizeFilter.lanczos3:
            if(x==0)return 1;
            if(x>=3||x==floor(x))return 0;
            const a=x*cast(double)PI;
            return sin(a)/a*sin(a/3)/(a/3);
    }
}
private void bounds(size_t j,size_t source,size_t target,ResizeFilter filter,bool aa,
    out size_t first,out size_t last) pure nothrow @nogc
{
    if(filter==ResizeFilter.nearest){first=last=nearestAxis(j,target,source);return;}
    if(filter==ResizeFilter.area)
    {first=cast(size_t)(cast(ulong)j*source/target);last=cast(size_t)(((cast(ulong)j+1)*source-1)/target);return;}
    if(filter==ResizeFilter.bilinear&&(!aa||source<=target))
    {double f;linearAxis(j,source,target,first,last,f);return;}
    const scale=aa?max(1.0,cast(double)source/target):1.0;
    const support=(filter==ResizeFilter.bilinear?1:filter==ResizeFilter.bicubic?2:3)*scale;
    const center=(j+.5)*source/target-.5;
    first=cast(size_t)max(0.0,ceil(center-support));
    last=cast(size_t)min(cast(double)source-1,floor(center+support));
}
private double weight(size_t j,size_t i,size_t source,size_t target,ResizeFilter filter,bool aa)
pure nothrow @nogc
{
    if(filter==ResizeFilter.nearest)return 1;
    if(filter==ResizeFilter.area)return areaOverlapWeight(j,source,target,i);
    if(filter==ResizeFilter.bilinear&&(!aa||source<=target))
    {size_t a,b;double f;linearAxis(j,source,target,a,b,f);return a==b?1:i==a?1-f:f;}
    const scale=aa?max(1.0,cast(double)source/target):1.0;
    return kernel(filter,(i-((j+.5)*source/target-.5))/scale);
}

/++
Prepare immutable separable coefficients for a fixed source-ROI/target grid.
No pixels or callbacks are retained. Pixel centers map by
(j+.5)*source/target-.5; area uses exact integer cell overlap. Weighted kernels
truncate support at the ROI boundary and normalize retained weights. Reduced
axes widen reconstruction support when antialias is true. Nearest is exact;
unwidened bilinear reuses the qualified rational clamped-center mapping.

Preparation is O(target extents plus coefficient count), with at most twice
the retained plan payload during freezing. Failure preserves output. Allocation
Errors and cancellation-query exceptions propagate without publication.

Params:
 request = Explicit extents/filter, retained-plan/transient-work caps and cancellation.
 output = Atomically replaced after coefficient construction and final cancellation check.
Returns: Success or invalidParameter/budgetExceeded/cancelled/invalidSample.
+/
Result!(void,RasterImageError) tryPrepareResize(scope ResizePlanRequest request,ref ResizePlan output)
{
    if(!extent(request.sourceWidth)||!extent(request.sourceHeight)||!extent(request.width)||!extent(request.height)||
        cast(uint)request.filter>ResizeFilter.max)return Status.failure(RasterImageError.invalidParameter);
    const offsetBytes=(cast(ulong)request.width+request.height+2)*size_t.sizeof;
    if(offsetBytes>request.maxPlanBytes||offsetBytes>request.maxWorkBytes/2)
        return Status.failure(RasterImageError.budgetExceeded);
    if(cancelled(request))return Status.failure(RasterImageError.cancelled);
    size_t[2] totals;size_t rows=1;
    foreach(axis;0..2)
    {
        const source=axis?request.sourceHeight:request.sourceWidth,target=axis?request.height:request.width;
        foreach(j;0..target)
        {
            if((j&255)==0&&cancelled(request))return Status.failure(RasterImageError.cancelled);
            size_t lo,hi;bounds(j,source,target,request.filter,request.antialias,lo,hi);
            const n=hi-lo+1;
            const capacity=min(request.maxPlanBytes,request.maxWorkBytes/2);
            if(n>(capacity-offsetBytes)/Tap.sizeof-totals[0]-totals[1])
                return Status.failure(RasterImageError.budgetExceeded);
            totals[axis]+=n;if(axis)rows=max(rows,n);
        }
    }
    auto x=new Tap[totals[0]],y=new Tap[totals[1]];
    auto ox=new size_t[request.width+1],oy=new size_t[request.height+1];
    foreach(axis;0..2)
    {
        auto taps=axis?y:x;auto offsets=axis?oy:ox;
        const source=axis?request.sourceHeight:request.sourceWidth,target=axis?request.height:request.width;
        size_t used;
        foreach(j;0..target)
        {
            if((j&255)==0&&cancelled(request))return Status.failure(RasterImageError.cancelled);
            size_t lo,hi;bounds(j,source,target,request.filter,request.antialias,lo,hi);
            double sum=0;offsets[j]=used;
            foreach(i;lo..hi+1){const w=weight(j,i,source,target,request.filter,request.antialias);taps[used++]=Tap(i,w);sum+=w;}
            if(!isFinite(sum)||sum<=0)return Status.failure(RasterImageError.invalidSample);
            foreach(ref tap;taps[offsets[j]..used])tap.weight/=sum;
        }
        offsets[target]=used;
    }
    auto staged=ResizePlan(x.idup,y.idup,ox.idup,oy.idup,request,rows);
    if(cancelled(request))return Status.failure(RasterImageError.cancelled);
    output=staged;return Status.success();
}

/// Prepare once and share the immutable grid across frames or output partitions.
@safe unittest
{
    auto request=ResizePlanRequest(3,1,2,1,ResizeFilter.area,true,4096,8192);
    ResizePlan plan;
    assert(!plan.initialized&&request.tryPrepareResize(plan).hasValue);
    auto copy=plan;plan=ResizePlan.init;
    assert(copy.initialized&&copy.width==2&&copy.height==1&&copy.payloadBytes>0);
}

package(imagery) bool optionsValid(ResizeOptions o,ResizeFilter filter,size_t channels) pure nothrow @nogc
{
    if(cast(uint)o.pixels>ResizePixels.max||cast(uint)o.validity>ResizeValidity.max||cast(uint)o.clipping>ResizeClip.max)
        return false;
    if(o.validity==ResizeValidity.exclude&&(filter==ResizeFilter.bicubic||filter==ResizeFilter.lanczos3))return false;
    if(o.clipping==ResizeClip.explicitRange&&
        (o.pixels!=ResizePixels.numeric||!isFinite(o.minimum)||!isFinite(o.maximum)||o.minimum>o.maximum))return false;
    if(o.pixels!=ResizePixels.numeric)
    {
        const expected=o.pixels==ResizePixels.srgbRgb||o.pixels==ResizePixels.linearRgb?3:4;
        if(channels!=expected)return false;
    }
    return true;
}

// Scale finite terms to avoid avoidable overflow when averaging large signed
// scientific samples. Constant support is exact, including at type extremes.
package(imagery) struct Sum
{
    double scale=0,total=0,reference=0;
    bool seen=false,constant=true;
    void add(double value,double coefficient) pure nothrow @nogc
    {
        if(coefficient==0)return;
        if(!seen){seen=true;reference=value;}else if(value!=reference)constant=false;
        const magnitude=abs(value);
        if(magnitude>scale){total=scale?total*(scale/magnitude):0;scale=magnitude;}
        if(scale)total+=(value/scale)*coefficient;
    }
    // A caller may use this only after establishing that its entire weighted
    // sum fits double (unsigned/f32 storage or normalized color, bounded taps).
    void addOrdinary(double value,double coefficient) pure nothrow @nogc
    {
        if(coefficient==0)return;
        if(!seen){seen=true;reference=value;}else if(value!=reference)constant=false;
        scale=1;total+=value*coefficient;
    }
    double value(double denominator=1) const pure nothrow @nogc
    {return constant&&seen?reference:scale*(total/denominator);}
}

// Float32/unsigned samples and normalized colors cannot overflow a double dot
// product at the admitted extents. Keep scaled accumulation for raw double only.
private struct OrdinarySum
{
    double total=0;
    void add(double value,double coefficient) pure nothrow @nogc
    {
        total+=value*coefficient;
    }
    double value(double denominator=1) const pure nothrow @nogc
    {return total/denominator;}
}

private T stored(T)(double value) pure nothrow @nogc
{
    static if(is(T==ubyte)||is(T==ushort))return cast(T)floor(min(cast(double)T.max,max(0.0,value))+.5);
    else return cast(T)value;
}

package(imagery) bool decode(T,ResizePixels pixels)(scope double[] values) pure nothrow @nogc
{
    static if(pixels!=ResizePixels.numeric)
    {
        foreach(v;values)if(!isFinite(v)||v<0||v>1)return false;
        static if(pixels==ResizePixels.linearPremultipliedRgba)
        {if(values[0]>values[3]||values[1]>values[3]||values[2]>values[3])return false;}
        else
        {
            auto rgb=LinearSRgbd(values[0],values[1],values[2]);
            static if(pixels==ResizePixels.srgbRgb||pixels==ResizePixels.srgbRgba)
            {
                static if(is(T==ubyte))
                    rgb=LinearSRgbd(decode8[stored!ubyte(values[0]*255)],decode8[stored!ubyte(values[1]*255)],decode8[stored!ubyte(values[2]*255)]);
                else rgb=SRgbd(values[0],values[1],values[2]).toLinear;
            }
            const p=premultiply(Alpha!LinearSRgbd(rgb,values[3]));
            values[0]=p.color.r;values[1]=p.color.g;values[2]=p.color.b;
        }
    }
    else foreach(v;values)if(!isFinite(v))return false;
    return true;
}

// Axis taps are consecutive by checked plan construction. Equal slice
// lengths expose the bounds proof to the optimizer without unsafe pointers.
private double dot(scope const(double)[] values,scope const(Tap)[] taps) pure nothrow @nogc
{
    if(values.length!=taps.length)return double.nan;
    double sum=0;
    foreach(i,t;taps)if(t.weight!=0)sum+=values[i]*t.weight;
    return sum;
}

private bool dotLanes(size_t C)(scope const(double)[] input,scope const(Tap)[] taps,
    scope double[] output) pure nothrow @nogc
{
    if(input.length/C!=taps.length||input.length%C||output.length!=C)return false;
    double[C] sums;sums[]=0;
    foreach(i,t;taps)
    {
        if(t.weight==0)continue;
        static foreach(c;0..C)sums[c]+=input[i*C+c]*t.weight;
    }
    output[]=sums[];
    return true;
}

private bool addRow(scope double[] output,scope const(double)[] input,double weight,size_t channels)
pure nothrow @nogc
{
    if(!channels||channels==size_t.max||input.length!=output.length||output.length%(channels+1))return false;
    // Fixed channel counts expose short independent lanes to the optimizer.
    switch(channels)
    {
        static foreach(C;[1,3,4])
        {
        case C:
            foreach(x;0..output.length/(C+1))
            {
                const pos=x*(C+1);
                static foreach(c;0..C)output[pos+c]+=input[pos+c]*weight;
            }
            return true;
        }
        default:
            foreach(x;0..output.length/(channels+1))
            {
                const pos=x*(channels+1);
                foreach(c;0..channels)output[pos+c]+=input[pos+c]*weight;
            }
    }
    return true;
}

private bool reserve(ref ResizeWorkspace w,size_t gathered,size_t cache,size_t pixel,
    size_t flags,size_t cacheFlags,size_t keys,size_t budget)
{
    const g=max(gathered,w.gathered.length),c=max(cache,w.cache.length),p=max(pixel,w.pixel.length);
    const f=max(flags,w.flags.length),cf=max(cacheFlags,w.cacheFlags.length),k=max(keys,w.keys.length);
    size_t after;
    bool add(size_t count,size_t bytes)
    {if(count>size_t.max/bytes||count*bytes>size_t.max-after)return false;after+=count*bytes;return true;}
    if(!add(g,8)||!add(c,8)||!add(p,8)||!add(f,1)||!add(cf,1)||!add(k,size_t.sizeof))return false;
    // Replacing a GC array briefly retains both the old and new storage.
    ulong replaced=0;
    if(g>w.gathered.length)replaced=max(replaced,cast(ulong)w.gathered.length*8);
    if(c>w.cache.length)replaced=max(replaced,cast(ulong)w.cache.length*8);
    if(p>w.pixel.length)replaced=max(replaced,cast(ulong)w.pixel.length*8);
    if(f>w.flags.length)replaced=max(replaced,cast(ulong)w.flags.length);
    if(cf>w.cacheFlags.length)replaced=max(replaced,cast(ulong)w.cacheFlags.length);
    if(k>w.keys.length)replaced=max(replaced,cast(ulong)w.keys.length*size_t.sizeof);
    if(after>budget||replaced>budget-after)return false;
    if(g>w.gathered.length)w.gathered=new double[g];if(c>w.cache.length)w.cache=new double[c];
    if(p>w.pixel.length)w.pixel=new double[p];if(f>w.flags.length)w.flags=new ubyte[f];
    if(cf>w.cacheFlags.length)w.cacheFlags=new ubyte[cf];if(k>w.keys.length)w.keys=new size_t[k];
    w.keys[]=size_t.max;return true;
}

private Result!(RasterLease!T,RasterImageError) render(T,ResizePixels pixels)(scope RasterView!T source,
    Region2D roi,scope ResizePlan plan,ResizeOptions options,scope ImageOperationLimits limits,
    ref ResizeWorkspace workspace,Region2D window,size_t destinationWidth,size_t destinationHeight,
    size_t offsetX,size_t offsetY,scope const(double)[] background,scope RasterView!ubyte validity)
if(supported!T)
{
    alias R=Result!(RasterLease!T,RasterImageError);
    version(ImageryResizeProfile)
    {
        import core.time : MonoTime;
        long gatherNs=0,horizontalNs=0,verticalNs=0,writeNs=0;
    }
    const checked=preflight(source,roi,validity);
    if(checked.hasError)return R.failure(checked.error());
    if(!plan.ready||roi.width!=plan.sw||roi.height!=plan.sh||!optionsValid(options,plan.kind,source.planeCount))
        return R.failure(RasterImageError.invalidParameter);
    if(!window.width&&!window.height)window=Region2D(0,0,plan.tw,plan.th);
    if(!window.width||!window.height||window.x>plan.tw||window.y>plan.th||
        window.width>plan.tw-window.x||window.height>plan.th-window.y||
        offsetX>destinationWidth||offsetY>destinationHeight||window.width>destinationWidth-offsetX||
        window.height>destinationHeight-offsetY)return R.failure(RasterImageError.invalidRegion);
    size_t bytes;
    if(!payload(destinationWidth,destinationHeight,source.planeCount,T.sizeof,bytes))
        return R.failure(RasterImageError.invalidParameter);
    if(bytes>limits.maxResultBytes)return R.failure(RasterImageError.budgetExceeded);
    if(cancelled(limits))return R.failure(RasterImageError.cancelled);
    const padded=destinationWidth!=window.width||destinationHeight!=window.height||offsetX||offsetY;
    if(background.length&&background.length!=source.planeCount)return R.failure(RasterImageError.invalidChannels);
    const channels=pixels==ResizePixels.numeric?source.planeCount:4;
    if(channels>size_t.max/2)return R.failure(RasterImageError.budgetExceeded);
    size_t lo=plan.xt[plan.xo[window.x]].index,hi=lo;
    foreach(x;window.x..window.x+window.width)foreach(t;plan.xt[plan.xo[x]..plan.xo[x+1]])
    {lo=min(lo,t.index);hi=max(hi,t.index);}
    const span=hi-lo+1;
    size_t gatherBytes,cacheBytes,flagBytes;
    const rawNearest=plan.kind==ResizeFilter.nearest&&pixels==ResizePixels.numeric&&options.clipping==ResizeClip.automatic;
    if(!rawNearest)
    {
        if(!payload(span,1,channels,8,gatherBytes)||!payload(window.width,plan.rows,channels+1,8,cacheBytes)||
            !payload(window.width,plan.rows,1,1,flagBytes))return R.failure(RasterImageError.budgetExceeded);
        static if(!(is(T==double)&&pixels==ResizePixels.numeric))
        {
            size_t verticalBytes;
            if(!payload(window.width,1,channels+1,8,verticalBytes))return R.failure(RasterImageError.budgetExceeded);
            gatherBytes=max(gatherBytes,verticalBytes);
        }
        if(!reserve(workspace,gatherBytes/8,cacheBytes/8,channels,span,flagBytes,plan.rows,limits.maxWorkBytes))
            return R.failure(RasterImageError.budgetExceeded);
    }
    else if(!reserve(workspace,0,0,padded?channels:0,0,0,0,limits.maxWorkBytes))
        return R.failure(RasterImageError.budgetExceeded);
    RasterLease!T candidate;
    if(!allocateRaster(destinationWidth,destinationHeight,source.planeCount,bytes,candidate))
        return R.failure(RasterImageError.allocationFailed);
    bool writable;scope auto destination=candidate.tryWritableView(writable);
    if(!writable)return R.failure(RasterImageError.allocationFailed);
    if(padded)
    {
        auto value=workspace.pixel[0..channels];value[]=0;
        foreach(c;0..source.planeCount)
        {
            double v=background.length?background[c]:0;
            if(!isFinite(v))return R.failure(RasterImageError.invalidSample);
            static if(is(T==ubyte)||is(T==ushort))
            {if(v<0||v>T.max)return R.failure(RasterImageError.invalidSample);v=stored!T(v);}
            value[c]=v;
        }
        static if(pixels!=ResizePixels.numeric)
        {
            static if(is(T==ubyte)||is(T==ushort))foreach(c;0..source.planeCount)value[c]/=T.max;
            if(source.planeCount==3)value[3]=1;
        }
        if(!decode!(T,pixels)(value))return R.failure(RasterImageError.invalidSample);
        // Save the final representation once, not transfer-encode it for every pad cell.
        if(!writePixel!(T,pixels)(value,options,destination,0,0))return R.failure(RasterImageError.invalidSample);
        foreach(c;0..source.planeCount)
        {T v;if(!candidate.view.trySample(c,0,0,v))return R.failure(RasterImageError.sampleFailure);value[c]=v;}
        foreach(y;0..destinationHeight)
        {
            if(cancelled(limits))return R.failure(RasterImageError.cancelled);
            foreach(x;0..destinationWidth)
                if(y<offsetY||y>=offsetY+window.height||x<offsetX||x>=offsetX+window.width)
                    foreach(c;0..source.planeCount)
                        if(!destination.trySetSample(c,x,y,cast(T)value[c]))return R.failure(RasterImageError.sampleFailure);
        }
    }
    if(rawNearest)
    {
        foreach(y;0..window.height)
        {
            if(cancelled(limits))return R.failure(RasterImageError.cancelled);
            const sy=roi.y+nearestAxis(window.y+y,plan.th,roi.height);
            foreach(x;0..window.width)
            {
                const sx=roi.x+nearestAxis(window.x+x,plan.tw,roi.width);
                if(!validAt(validity,sx,sy))return R.failure(RasterImageError.invalidSample);
                foreach(c;0..source.planeCount)
                {T v;if(!source.trySample(c,sx,sy,v)||!destination.trySetSample(c,x+offsetX,y+offsetY,v))
                    return R.failure(RasterImageError.sampleFailure);}
            }
        }
    }
    else
    {
        static if(is(T==double)&&pixels==ResizePixels.numeric)alias Accumulator=Sum;
        else alias Accumulator=OrdinarySum;
        const rowStride=window.width*(channels+1);
        Status fill(size_t sy)
        {
            if(cancelled(limits))return Status.failure(RasterImageError.cancelled);
            const slot=sy%plan.rows;if(workspace.keys[slot]==sy)return Status.success();
            version(ImageryResizeProfile)auto gatherStart=MonoTime.currTime;
            if(!validity.planeCount)workspace.flags[0..span]=1;
            else foreach(x;lo..hi+1)
            {
                const index=x-lo;
                workspace.flags[index]=cast(ubyte)validAt(validity,roi.x+x,roi.y+sy);
            }
            // Raster-d validates this affine borrow once per plane/row. No
            // pointer or window escapes; all load coordinates are within the
            // preflighted ROI and the selected coefficient span.
            foreach(c;0..source.planeCount)
            {
                const loaded=source.withPlane(c,(scope ref const RasterPlaneWindow!T plane) @safe nothrow @nogc
                {
                    scope auto row=plane.row(roi.y+sy);
                    foreach(x;lo..hi+1)if(workspace.flags[x-lo])
                    {
                        const sample=row.load(roi.x+x),pos=(x-lo)*channels+c;
                        static if(pixels==ResizePixels.numeric)workspace.gathered[pos]=sample;
                        else static if(is(T==ubyte)&&(pixels==ResizePixels.srgbRgb||pixels==ResizePixels.srgbRgba))
                            workspace.gathered[pos]=c<3?decode8[sample]:cast(double)sample/255;
                        else static if(is(T==ubyte)||is(T==ushort))workspace.gathered[pos]=cast(double)sample/T.max;
                        else workspace.gathered[pos]=sample;
                    }
                });
                if(!loaded)return Status.failure(RasterImageError.sampleFailure);
            }
            bool complete=true;
            foreach(x;lo..hi+1)
            {
                if(!workspace.flags[x-lo]){complete=false;continue;}
                const index=x-lo;auto v=workspace.gathered[index*channels..(index+1)*channels];
                static if(pixels!=ResizePixels.numeric)if(source.planeCount==3)v[3]=1;
                static if(is(T==ubyte)&&(pixels==ResizePixels.srgbRgb||pixels==ResizePixels.srgbRgba))
                {
                    // Byte inputs are bounded; color-d's immutable decoder is
                    // finite in [0,1]. Avoid encoding their LUT indices again.
                    const p=premultiply(Alpha!LinearSRgbd(LinearSRgbd(v[0],v[1],v[2]),v[3]));
                    v[0]=p.color.r;v[1]=p.color.g;v[2]=p.color.b;
                }
                else static if(pixels==ResizePixels.numeric&&(is(T==ubyte)||is(T==ushort)))
                { /* Every value of these raw integer types is finite. */ }
                else if(!decode!(T,pixels)(v)){workspace.flags[index]=2;complete=false;}
            }
            version(ImageryResizeProfile)
            {gatherNs+=(MonoTime.currTime-gatherStart).total!"nsecs";}
            version(ImageryResizeProfile)auto horizontalStart=MonoTime.currTime;
            foreach(x;0..window.width)
            {
                const tx=window.x+x;const taps=plan.xt[plan.xo[tx]..plan.xo[tx+1]];
                const pos=slot*rowStride+x*(channels+1);
                if(complete)
                {
                    // Common finite/full-support rows need neither per-tap
                    // availability branches nor missing-support normalization.
                    double denominator=0;foreach(t;taps)denominator+=t.weight;
                    if(!isFinite(denominator)||denominator<=0)return Status.failure(RasterImageError.invalidSample);
                    workspace.cacheFlags[slot*window.width+x]=1;
                    static if(is(T==double)&&pixels==ResizePixels.numeric)
                    {
                        foreach(c;0..channels)
                        {
                            Accumulator sum;
                            foreach(t;taps)if(t.weight!=0)sum.add(workspace.gathered[(t.index-lo)*channels+c],t.weight);
                            const value=sum.value(denominator);
                            if(!isFinite(value))return Status.failure(RasterImageError.invalidSample);
                            workspace.cache[pos+c]=value;
                        }
                    }
                    else
                    {
                        auto values=workspace.cache[pos..pos+channels];values[]=0;
                        if(channels==1)
                        {
                            const first=taps[0].index-lo;
                            values[0]=dot(workspace.gathered[first..first+taps.length],taps);
                        }
                        else if(channels==3||channels==4)
                        {
                            const first=(taps[0].index-lo)*channels;
                            auto input=workspace.gathered[first..first+taps.length*channels];
                            const ok=channels==3?dotLanes!3(input,taps,values):dotLanes!4(input,taps,values);
                            if(!ok)return Status.failure(RasterImageError.invalidSample);
                        }
                        else foreach(t;taps)if(t.weight!=0)
                        {
                            const at=(t.index-lo)*channels;
                            foreach(c;0..channels)values[c]+=workspace.gathered[at+c]*t.weight;
                        }
                        foreach(ref value;values)
                        {
                            value/=denominator;
                            if(!isFinite(value))return Status.failure(RasterImageError.invalidSample);
                        }
                    }
                    workspace.cache[pos+channels]=options.validity==ResizeValidity.strict?1:denominator;
                    continue;
                }
                double denominator=0;
                foreach(t;taps)if(t.weight!=0)
                {
                    const flag=workspace.flags[t.index-lo];
                    if(flag==3)return Status.failure(RasterImageError.sampleFailure);
                    if(flag==2||(!flag&&options.validity==ResizeValidity.strict))return Status.failure(RasterImageError.invalidSample);
                    if(flag)denominator+=t.weight;
                }
                if(options.validity==ResizeValidity.strict&&(!isFinite(denominator)||denominator<=0))
                    return Status.failure(RasterImageError.invalidSample);
                workspace.cacheFlags[slot*window.width+x]=cast(ubyte)(denominator>0);
                foreach(c;0..channels)
                {
                    Accumulator sum;
                    foreach(t;taps)if(t.weight!=0&&workspace.flags[t.index-lo])
                        sum.add(workspace.gathered[(t.index-lo)*channels+c],t.weight);
                    const value=denominator>0?sum.value(denominator):0;
                    if(!isFinite(value))return Status.failure(RasterImageError.invalidSample);
                    workspace.cache[pos+c]=value;
                }
                workspace.cache[pos+channels]=options.validity==ResizeValidity.strict?1:denominator;
            }
            version(ImageryResizeProfile)horizontalNs+=(MonoTime.currTime-horizontalStart).total!"nsecs";
            workspace.keys[slot]=sy;return Status.success();
        }
        foreach(y;0..window.height)
        {
            if(cancelled(limits))return R.failure(RasterImageError.cancelled);
            const ty=window.y+y, taps=plan.yt[plan.yo[ty]..plan.yo[ty+1]];
            foreach(t;taps)if(t.weight!=0){const status=fill(t.index);if(status.hasError)return R.failure(status.error());}
            version(ImageryResizeProfile)auto verticalStart=MonoTime.currTime;
            static if(!(is(T==double)&&pixels==ResizePixels.numeric))
            {
                // All source-row gathers have finished. Reuse their storage
                // for one output row (sums plus support), never a full frame.
                auto output=workspace.gathered[0..rowStride];output[]=0;
                const dense=options.validity==ResizeValidity.strict;
                double fullSupport=0;
                foreach(t;taps)if(t.weight!=0)
                {
                    const slot=t.index%plan.rows,base=slot*rowStride;
                    if(dense)
                    {
                        // Successful strict horizontal rows have full support.
                        // Their support weight is exactly one for every pixel.
                        fullSupport+=t.weight;
                        if(!addRow(output,workspace.cache[base..base+rowStride],t.weight,channels))
                            return R.failure(RasterImageError.invalidSample);
                    }
                    else foreach(x;0..window.width)
                    {
                        if(!workspace.cacheFlags[slot*window.width+x])continue;
                        const pos=x*(channels+1),weight=t.weight*workspace.cache[base+pos+channels];
                        output[pos+channels]+=weight;
                        foreach(c;0..channels)output[pos+c]+=workspace.cache[base+pos+c]*weight;
                    }
                }
                foreach(x;0..window.width)
                {
                    const pos=x*(channels+1),denominator=dense?fullSupport:output[pos+channels];
                    if(!isFinite(denominator)||denominator<=0)return R.failure(RasterImageError.invalidSample);
                    auto v=workspace.pixel[0..channels];
                    foreach(c;0..channels)v[c]=output[pos+c]/denominator;
                    version(ImageryResizeProfile)auto writeStart=MonoTime.currTime;
                    if(!writePixel!(T,pixels)(v,options,destination,x+offsetX,y+offsetY))
                        return R.failure(RasterImageError.invalidSample);
                    version(ImageryResizeProfile)writeNs+=(MonoTime.currTime-writeStart).total!"nsecs";
                }
            }
            else foreach(x;0..window.width)
            {
                double denominator=0;
                foreach(t;taps)if(t.weight!=0)
                {const slot=t.index%plan.rows;if(workspace.cacheFlags[slot*window.width+x])
                    denominator+=t.weight*workspace.cache[slot*rowStride+x*(channels+1)+channels];}
                if(!isFinite(denominator)||denominator<=0)return R.failure(RasterImageError.invalidSample);
                auto v=workspace.pixel[0..channels];
                foreach(c;0..channels)
                {
                    Accumulator sum;
                    foreach(t;taps)if(t.weight!=0)
                    {
                        const slot=t.index%plan.rows,pos=slot*rowStride+x*(channels+1);
                        if(workspace.cacheFlags[slot*window.width+x])
                            sum.add(workspace.cache[pos+c],t.weight*workspace.cache[pos+channels]);
                    }
                    v[c]=sum.value(denominator);
                }
                version(ImageryResizeProfile)auto writeStart=MonoTime.currTime;
                if(!writePixel!(T,pixels)(v,options,destination,x+offsetX,y+offsetY))
                    return R.failure(RasterImageError.invalidSample);
                version(ImageryResizeProfile)writeNs+=(MonoTime.currTime-writeStart).total!"nsecs";
            }
            version(ImageryResizeProfile)verticalNs+=(MonoTime.currTime-verticalStart).total!"nsecs";
        }
    }
    version(ImageryResizeProfile)
    {
        import std.stdio : writeln;import std.json : JSONValue;
        JSONValue record;
        record["sample"]=JSONValue(T.stringof);record["pixels"]=JSONValue(cast(int)pixels);
        record["grid"]=JSONValue([roi.width,roi.height,window.width,window.height]);
        record["gather_ns"]=JSONValue(gatherNs);record["horizontal_ns"]=JSONValue(horizontalNs);
        record["vertical_exclusive_ns"]=JSONValue(verticalNs-writeNs);record["write_ns"]=JSONValue(writeNs);
        writeln("RESIZE_PROFILE="~record.toString);
    }
    if(cancelled(limits))return R.failure(RasterImageError.cancelled);
    return rasterSuccess!RasterImageError(candidate);
}

private Result!(RasterLease!T,RasterImageError) dispatch(T)(scope RasterView!T source,Region2D roi,
    scope ResizePlan plan,ResizeOptions options,scope ImageOperationLimits limits,ref ResizeWorkspace workspace,
    Region2D window,size_t dw,size_t dh,size_t dx,size_t dy,scope const(double)[] background,scope RasterView!ubyte validity)
if(supported!T)
{
    switch(options.pixels)
    {
        static foreach(p;[ResizePixels.numeric,ResizePixels.srgbRgb,ResizePixels.srgbRgba,
            ResizePixels.linearRgb,ResizePixels.linearRgba,ResizePixels.linearPremultipliedRgba])
        case p:return render!(T,p)(source,roi,plan,options,limits,workspace,window,dw,dh,dx,dy,background,validity);
        default:return Result!(RasterLease!T,RasterImageError).failure(RasterImageError.invalidParameter);
    }
}

/++
Resize a fixed ROI through an immutable plan, optionally rendering one target-grid
partition. Coefficients and source ROI stay fixed across partitions. Returned
pixels have local origin zero. Weighted kernels use a gathered source-row span
and a bounded horizontal-row ring, not a full-frame intermediate.

Numeric nearest/automatic is a bit-preserving raw copy, including floating NaNs.
Other numeric filters require finite participating samples and preserve floating
overshoot unless explicitly clipped; unsigned storage saturates/rounds half-up.
Declared color divides unsigned storage by T.max and requires finite floating
[0,1] components (see ResizePixels), then transfer-decodes and premultiplies before filtering;
output clips to the premultiplied cone before encoding/unassociation. Zero alpha
canonicalizes RGB to zero. No roles, NoData or alpha are inferred.

Strict validity rejects missing nonzero-weight support. Explicit exclusion is
available for positive kernels and requires nonempty support for every output.
Allocation/query exceptions and Errors propagate; failure publishes no partial
owner. Cancellation is checked per gather/output row and before publication.
The caller keeps source/backing stable; workspaces are single-active-call only.

Params:
 T = ubyte, ushort, float or double; output retains T.
 source = Synchronously borrowed source, any checked planar/strided layout.
 roi = Source-view-relative region, exactly the plan's source dimensions.
 plan = Successfully prepared full-grid coefficients, not charged as new scratch here.
 options = Explicit numeric/color, clipping and validity policies.
 limits = Result pixel and workspace payload admission plus cancellation.
 workspace = Reusable row/ring storage; growth admission includes old/new overlap.
 targetRegion = Rectangle on the full target grid; default zero shape means the full grid.
 validity = Absent or full-source single-plane byte availability mask.
Returns: Complete independent raster owner, or RasterImageError; source is unchanged.
+/
Result!(RasterLease!T,RasterImageError) tryResizeOwned(T)(scope RasterView!T source,Region2D roi,
    scope ResizePlan plan,ResizeOptions options,scope ImageOperationLimits limits,ref ResizeWorkspace workspace,
    Region2D targetRegion=Region2D.init,scope RasterView!ubyte validity=RasterView!ubyte.init)
if(supported!T)
{
    const w=targetRegion.width||targetRegion.height?targetRegion.width:plan.tw;
    const h=targetRegion.width||targetRegion.height?targetRegion.height:plan.th;
    return dispatch(source,roi,plan,options,limits,workspace,targetRegion,w,h,0,0,null,validity);
}

/++
Prepare geometry and resize once. Prefer the prepared overload for repeated
grids. The work limit includes plan preparation and the live plan plus workspace.
This operation owns all temporary state and retains no source.

Params:
 T = ubyte, ushort, float or double.
 source = Borrowed source pixels with stable backing.
 roi = Nonempty source-view-relative extent.
 width = Full target width, positive and at most 2^30.
 height = Full target height, positive and at most 2^30.
 filter = Explicit reconstruction/integration filter.
 options = Declared numeric/color/clipping/validity semantics.
 limits = Complete result-pixel and reachable temporary payload caps plus cancellation.
 antialias = Widen reconstruction kernels on reduced axes; area always integrates cells.
 validity = Absent or full-source single-plane byte availability mask.
Returns: Complete independent owner or RasterImageError; no partial owner on failure.
+/
Result!(RasterLease!T,RasterImageError) tryResizeOwned(T)(scope RasterView!T source,Region2D roi,
    size_t width,size_t height,ResizeFilter filter,ResizeOptions options,scope ImageOperationLimits limits,
    bool antialias=true,scope RasterView!ubyte validity=RasterView!ubyte.init)
if(supported!T)
{
    alias R=Result!(RasterLease!T,RasterImageError);
    const checked=preflight(source,roi,validity);if(checked.hasError)return R.failure(checked.error());
    auto request=ResizePlanRequest(roi.width,roi.height,width,height,filter,antialias,
        limits.maxWorkBytes/2,limits.maxWorkBytes,limits.cancelled);
    ResizePlan plan;const prepared=request.tryPrepareResize(plan);
    if(prepared.hasError)return R.failure(prepared.error());
    auto remaining=limits;remaining.maxWorkBytes-=plan.payloadBytes;
    ResizeWorkspace workspace;
    return source.tryResizeOwned(roi,plan,options,remaining,workspace,Region2D.init,validity);
}

/// Resize with UFCS, then build a padded thumbnail and retain an overview.
@system unittest
{
    import core.stdc.stdlib : malloc;
    import std.exception : enforce;
    import raster : OwnedByteResource,PlaneByteLayout,tryAdoptMallocResource,tryImportOwnedRaster;
    auto memory=cast(ubyte*)malloc(3);enforce(memory !is null);
    memory[0..3]=[cast(ubyte)0,255,0];
    OwnedByteResource bytes;enforce(tryAdoptMallocResource(memory,3,bytes));
    PlaneByteLayout[1] layout=[PlaneByteLayout(0,3,1)];RasterLease!ubyte input;
    const roi=Region2D(0,0,3,1);
    enforce(tryImportOwnedRaster!ubyte(bytes,layout[],roi,input).ok);
    const limits=ImageOperationLimits(4096,65536);
    auto resized=input.view.tryResizeOwned(roi,2,1,ResizeFilter.area,ResizeOptions.init,limits);
    enforce(resized.hasValue);auto output=resized.value();ubyte v;
    enforce(output.view.trySample(0,0,0,v)&&v==85);
    ThumbnailRequest request=ThumbnailRequest(2,2);request.fit=ThumbnailFit.pad;
    ThumbnailGeometry geometry;
    auto thumbnail=input.view.tryThumbnailOwned(roi,request,ResizeOptions.init,limits,geometry);
    enforce(thumbnail.hasValue&&geometry.width==2&&geometry.content.height==1);
    OverviewSize[2] grids=[OverviewSize(2,1),OverviewSize(1,1)];size_t delivered;
    RasterLease!ubyte retained;
    auto status=input.view.tryGenerateOverviews(roi,grids[],ResizeFilter.area,ResizeOptions.init,limits,
        (size_t index,RasterLease!ubyte level) @safe {retained=level;return true;},delivered);
    enforce(status.hasValue&&delivered==2&&retained.view.width==1);
}

/// Deterministic aspect/canvas policy; fit explicitly stretches.
enum ThumbnailFit : ubyte
{
    /// Stretch to the exact requested dimensions.
    fit,
    /// Preserve aspect inside the box; return only the contained image.
    contain,
    /// Preserve aspect while covering the box, then crop a target-grid window.
    cover,
    /// Preserve aspect inside the box and fill the remaining canvas.
    pad
}
/// Place extra cells independently on each axis; center leaves an odd extra cell trailing.
enum ResizeAnchor : ubyte
{
    /// Leading edge, left or top.
    start,
    /// Floor of half the remaining extent.
    center,
    /// Trailing edge, right or bottom.
    end
}
/// Thumbnail geometry/pixel request. Default zero dimensions are invalid.
struct ThumbnailRequest
{
    /// Requested bounding/canvas width, positive and at most 2^30.
    size_t width;
    /// Requested bounding/canvas height, positive and at most 2^30.
    size_t height;
    /// Aspect/canvas policy; default contain.
    ThumbnailFit fit=ThumbnailFit.contain;
    /// Horizontal placement/crop anchor.
    ResizeAnchor horizontal=ResizeAnchor.center;
    /// Vertical placement/crop anchor.
    ResizeAnchor vertical=ResizeAnchor.center;
    /// Permit enlargement; otherwise contain/pad cap scale at one and fit/cover reject enlargement.
    bool allowUpscale=false;
    /// Reconstruction filter; default antialiased Lanczos3.
    ResizeFilter filter=ResizeFilter.lanczos3;
    /// Widen reconstruction support on reduced axes.
    bool antialias=true;
    /// Borrowed pad values in output sample units, one per plane; empty means zero.
    const(double)[] background;
}
/// Explicit pixel-grid handoff; `.init` is invalid, and no CRS is inferred.
struct ThumbnailGeometry
{
    /// Source-view-relative ROI used by the resize.
    Region2D source;
    /// Full resized-grid width before any cover crop.
    size_t resizedWidth;
    /// Full resized-grid height before any cover crop.
    size_t resizedHeight;
    /// Window on the resized grid; its origin records the cover crop.
    Region2D targetWindow;
    /// Content rectangle on the returned canvas; outside it is explicit padding.
    Region2D content;
    /// Returned canvas width.
    size_t width;
    /// Returned canvas height.
    size_t height;
}
private size_t anchored(size_t extra,ResizeAnchor anchor) pure nothrow @nogc
{return anchor==ResizeAnchor.start?0:anchor==ResizeAnchor.end?extra:extra/2;}

/++
Compute thumbnail grids without reading pixels or allocating. Contain rounds the
dependent extent to nearest, half up, with a minimum of one; cover uses ceiling.
Center offsets use floor, leaving an odd extra cell on the trailing side.
For content pixel (x,y), the source-center x coordinate is
source.x + (targetWindow.x + x-content.x + .5)*source.width/resizedWidth-.5,
and analogously for y. Padding has no source coordinate.

Params:
 roi = Nonempty source-view-relative extent; actual view bounds are checked during rendering.
 request = Box, aspect policy, anchors and explicit enlargement permission.
 output = Replaced only on success; unchanged on failure.
Returns: Success or invalidParameter for unsupported/unrepresentable geometry.
+/
Result!(void,RasterImageError) tryThumbnailGeometry(Region2D roi,scope ThumbnailRequest request,
    ref ThumbnailGeometry output) pure nothrow @nogc
{
    if(!extent(roi.width)||!extent(roi.height)||!extent(request.width)||!extent(request.height)||
        roi.x>cast(size_t)ptrdiff_t.max||roi.y>cast(size_t)ptrdiff_t.max||
        roi.width>cast(size_t)ptrdiff_t.max-roi.x||roi.height>cast(size_t)ptrdiff_t.max-roi.y||
        cast(uint)request.fit>ThumbnailFit.max||cast(uint)request.horizontal>ResizeAnchor.max||
        cast(uint)request.vertical>ResizeAnchor.max||cast(uint)request.filter>ResizeFilter.max)
        return Status.failure(RasterImageError.invalidParameter);
    size_t w=request.width,h=request.height;
    if(request.fit==ThumbnailFit.fit)
    {if(!request.allowUpscale&&(w>roi.width||h>roi.height))return Status.failure(RasterImageError.invalidParameter);}
    else if(request.fit==ThumbnailFit.cover)
    {
        if(!request.allowUpscale&&(w>roi.width||h>roi.height))return Status.failure(RasterImageError.invalidParameter);
        if(cast(ulong)w*roi.height>=cast(ulong)h*roi.width)
        {
            const value=(cast(ulong)roi.height*w+roi.width-1)/roi.width;
            if(value>maxExtent)return Status.failure(RasterImageError.invalidParameter);h=cast(size_t)value;
        }
        else
        {
            const value=(cast(ulong)roi.width*h+roi.height-1)/roi.height;
            if(value>maxExtent)return Status.failure(RasterImageError.invalidParameter);w=cast(size_t)value;
        }
    }
    else
    {
        if(cast(ulong)w*roi.height<=cast(ulong)h*roi.width)
        {if(!request.allowUpscale)w=min(w,roi.width);
         h=max(cast(size_t)1,cast(size_t)((cast(ulong)roi.height*w+roi.width/2)/roi.width));}
        else
        {if(!request.allowUpscale)h=min(h,roi.height);
         w=max(cast(size_t)1,cast(size_t)((cast(ulong)roi.width*h+roi.height/2)/roi.height));}
    }
    ThumbnailGeometry g;
    g.source=roi;g.resizedWidth=w;g.resizedHeight=h;g.targetWindow=Region2D(0,0,w,h);
    g.content=Region2D(0,0,w,h);g.width=w;g.height=h;
    if(request.fit==ThumbnailFit.cover)
    {
        g.targetWindow=Region2D(anchored(w-request.width,request.horizontal),anchored(h-request.height,request.vertical),request.width,request.height);
        g.content=Region2D(0,0,request.width,request.height);g.width=request.width;g.height=request.height;
    }
    else if(request.fit==ThumbnailFit.pad)
    {
        g.width=request.width;g.height=request.height;
        g.content=Region2D(anchored(g.width-w,request.horizontal),anchored(g.height-h,request.vertical),w,h);
    }
    output=g;return Status.success();
}

/// Compute contain, cover and padding metadata with explicit rounding and anchors.
@safe pure nothrow @nogc unittest
{
    ThumbnailRequest request=ThumbnailRequest(5,5);ThumbnailGeometry geometry;
    assert(Region2D(7,9,7,3).tryThumbnailGeometry(request,geometry).hasValue);
    assert(geometry.width==5&&geometry.height==2&&geometry.source.x==7);
    request.fit=ThumbnailFit.pad;
    assert(Region2D(7,9,7,3).tryThumbnailGeometry(request,geometry).hasValue);
    assert(geometry.height==5&&geometry.content.y==1&&geometry.content.height==2);
    request.fit=ThumbnailFit.cover;request.allowUpscale=true;
    assert(Region2D(0,0,7,3).tryThumbnailGeometry(request,geometry).hasValue);
    assert(geometry.resizedWidth==12&&geometry.targetWindow.x==3&&geometry.width==5);
}

/++
Render a thumbnail directly into its final owner, with no intermediate image.
Color/numeric behavior, masks and cancellation follow tryResizeOwned. Pad values
are explicitly in output-representation units (unsigned values round half-up);
zero defaults are transparent black for RGBA and opaque black for RGB.
The entire canvas pixel payload and geometry-plan/row workspace are admitted.

Params:
 T = ubyte, ushort, float or double.
 source = Borrowed source pixels, any checked layout.
 roi = Nonempty source-view-relative region.
 request = Bounding/canvas dimensions, aspect/crop/pad policy, filter and pad samples.
 options = Explicit numeric/color/clipping/validity semantics.
 limits = Final canvas pixel cap, complete temporary payload cap and cancellation.
 geometry = Grid handoff, replaced only on successful image publication.
 validity = Absent or full-source byte availability mask.
Returns: Complete independent thumbnail owner or RasterImageError; no partial owner.
+/
Result!(RasterLease!T,RasterImageError) tryThumbnailOwned(T)(scope RasterView!T source,Region2D roi,
    scope ThumbnailRequest request,ResizeOptions options,scope ImageOperationLimits limits,
    ref ThumbnailGeometry geometry,scope RasterView!ubyte validity=RasterView!ubyte.init)
if(supported!T)
{
    alias R=Result!(RasterLease!T,RasterImageError);
    const checked=preflight(source,roi,validity);if(checked.hasError)return R.failure(checked.error());
    ThumbnailGeometry g;const mapped=roi.tryThumbnailGeometry(request,g);if(mapped.hasError)return R.failure(mapped.error());
    ResizePlan plan;
    const prepared=ResizePlanRequest(roi.width,roi.height,g.resizedWidth,g.resizedHeight,
        request.filter,request.antialias,limits.maxWorkBytes/2,limits.maxWorkBytes,limits.cancelled).tryPrepareResize(plan);
    if(prepared.hasError)return R.failure(prepared.error());
    auto remaining=limits;remaining.maxWorkBytes-=plan.payloadBytes;ResizeWorkspace workspace;
    auto result=dispatch(source,roi,plan,options,remaining,workspace,g.targetWindow,g.width,g.height,
        g.content.x,g.content.y,request.background,validity);
    if(result.hasError)return R.failure(result.error());
    auto owner=result.value();geometry=g;
    return rasterSuccess!RasterImageError(owner);
}

/// An explicit overview grid. Dimensions need not be powers of two or even.
struct OverviewSize
{
    /// Full level width, positive and at most 2^30.
    size_t width;
    /// Full level height, positive and at most 2^30.
    size_t height;
}

/++
Generate caller-specified grids directly from the original ROI. Levels are not
chained through previously quantized outputs. A normal retained RasterLease is
handed to the synchronous sink; callers may keep/copy it under raster-d's
non-atomic, same-thread ownership contract. This function keeps no delivered
level. Sink false requests cancellation after receiving the current level.

The aggregate new pixel payload is checked before any delivery. Scratch is
reused, including existing retained capacity; each plan is temporary. A later
error/cancellation can leave an already delivered prefix. No rollback or
last-external-release accounting is claimed. Source backing remains stable
through the sequence; callbacks must not invalidate it or reenter its scratch.

Params:
 T = ubyte, ushort, float or double.
 source = Borrowed stable source pixels.
 roi = Fixed source-view-relative ROI for every level.
 levels = Explicit grid list, copied before callbacks so their mutation cannot change admission.
 filter = Same-extent filter for all levels.
 options = Explicit numeric/color/clipping/validity semantics.
 limits = Aggregate new pixel payload, temporary payload and cancellation.
 sink = Synchronous receiver of independent level owners; false cancels, exceptions propagate.
 delivered = Initialized to zero on entry; counts levels handed to the sink, including a rejecting/throwing call.
 antialias = Widen reconstruction support independently for reduced axes.
 validity = Absent or full-source byte availability mask.
Returns: Success or RasterImageError; handed owners remain valid after any later failure.
+/
Result!(void,RasterImageError) tryGenerateOverviews(T)(scope RasterView!T source,Region2D roi,
    scope const(OverviewSize)[] levels,ResizeFilter filter,ResizeOptions options,scope ImageOperationLimits limits,
    scope bool delegate(size_t index,RasterLease!T level) @safe sink,out size_t delivered,
    bool antialias=true,scope RasterView!ubyte validity=RasterView!ubyte.init)
if(supported!T)
{
    const checked=preflight(source,roi,validity);if(checked.hasError)return Status.failure(checked.error());
    if(sink is null||cast(uint)filter>ResizeFilter.max||!optionsValid(options,filter,source.planeCount))
        return Status.failure(RasterImageError.invalidParameter);
    if(levels.length>limits.maxWorkBytes/OverviewSize.sizeof)return Status.failure(RasterImageError.budgetExceeded);
    // Freeze before *any* user callback, including cancellation queries.
    // Admission and delivery must inspect the same grids even if a callback
    // changes the caller's original array.
    auto frozen=levels.idup;const metadata=frozen.length*OverviewSize.sizeof;
    size_t total;
    foreach(level;frozen)
    {
        size_t bytes;
        if(!extent(level.width)||!extent(level.height)||!payload(level.width,level.height,source.planeCount,T.sizeof,bytes))
            return Status.failure(RasterImageError.invalidParameter);
        if(bytes>limits.maxResultBytes-total)return Status.failure(RasterImageError.budgetExceeded);
        total+=bytes;
    }
    if(cancelled(limits))return Status.failure(RasterImageError.cancelled);
    ResizeWorkspace workspace;
    foreach(index,level;frozen)
    {
        if(cancelled(limits))return Status.failure(RasterImageError.cancelled);
        auto available=limits;available.maxWorkBytes-=metadata;
        if(workspace.payloadBytes>available.maxWorkBytes)return Status.failure(RasterImageError.budgetExceeded);
        const planning=available.maxWorkBytes-workspace.payloadBytes;
        ResizePlan plan;
        const prepared=ResizePlanRequest(roi.width,roi.height,level.width,level.height,filter,antialias,
            planning/2,planning,limits.cancelled).tryPrepareResize(plan);
        if(prepared.hasError)return prepared;
        available.maxWorkBytes-=plan.payloadBytes;
        auto status=source.tryResizeOwned(roi,plan,options,available,workspace,Region2D.init,validity);
        if(status.hasError)return Status.failure(status.error());
        auto owner=status.value();
        ++delivered;if(!sink(index,owner))return Status.failure(RasterImageError.cancelled);
    }
    if(cancelled(limits))return Status.failure(RasterImageError.cancelled);
    return Status.success();
}

package(imagery) bool writePixel(T,ResizePixels pixels)(scope double[] values,ResizeOptions options,
    scope WritableRasterView!T destination,size_t x,size_t y) nothrow @nogc
{
    static if(pixels==ResizePixels.numeric)
    {
        foreach(c;0..destination.planeCount)
        {
            double v=values[c];if(!isFinite(v))return false;
            if(options.clipping==ResizeClip.explicitRange)v=min(options.maximum,max(options.minimum,v));
            const result=stored!T(v);
            static if(is(T==float)||is(T==double))if(!isFinite(result))return false;
            if(!destination.trySetSample(c,x,y,result))return false;
        }
    }
    else
    {
        foreach(v;values)if(!isFinite(v))return false;
        values[3]=min(1.0,max(0.0,values[3]));
        static if(is(T==ubyte)||is(T==ushort))const alpha=stored!T(values[3]*T.max);
        else const alpha=cast(T)values[3];
        foreach(c;0..3)values[c]=alpha?min(values[3],max(0.0,values[c])):0;
        auto rgb=LinearSRgbd(values[0],values[1],values[2]);
        static if(pixels!=ResizePixels.linearPremultipliedRgba)
            rgb=unpremultiply(Premultiplied!LinearSRgbd(rgb,values[3])).color;
        static if(pixels==ResizePixels.srgbRgb||pixels==ResizePixels.srgbRgba)
        {const encoded=rgb.toSRgb;values[0]=encoded.r;values[1]=encoded.g;values[2]=encoded.b;}
        else {values[0]=rgb.r;values[1]=rgb.g;values[2]=rgb.b;}
        foreach(c;0..3)
        {
            static if(is(T==ubyte)||is(T==ushort))const v=stored!T(values[c]*T.max);
            else const v=cast(T)values[c];
            if(!destination.trySetSample(c,x,y,v))return false;
        }
        if(destination.planeCount==4&&!destination.trySetSample(3,x,y,alpha))return false;
    }
    return true;
}
