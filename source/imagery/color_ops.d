/++
Correct declared straight RGB, apply numeric/color lookup tables or colorize scalar data.
Start with `tryCorrectColorOwned`; use `tryApplyLutOwned` for independent numeric
planes, `tryApplyColorLutOwned` for a 3D RGB mapping and `tryPseudocolorOwned` for
scalar display. Import this module directly. All results reuse raster-d owners.

Notes:
Color requires three explicit, distinct RGB planes and a declared transfer.
Unsigned color normalizes by its maximum; floating color is finite [0,1].
Alpha and unrelated planes are copied exactly, not inferred or premultiplied.
Color edit coverage blends in linear light. Numeric LUTs have separate raw/unit
input/output domains. Scalar palettes blend in linear-premultiplied light and
return straight-sRGB RGBA with a separate availability plane.
+/
module imagery.color_ops;
import imagery.raster_ops : ImageOperationLimits,RasterImageError,ImageSampleDomain,
    preflight,payload,allocateRaster,validAt;
import imagery.result : Result,rasterSuccess;
import imagery.resize : Sum;
import imagery.threshold : ThresholdInput,ThresholdMissing,inputValid,measurement;
import raster : RasterView,RasterLease,Region2D;
import color : SRgbd,LinearSRgbd,Oklabd,toLinear,toSRgb,toXyzD65,toOklab,toLinearSRgb;
import std.math : isFinite,cos,sin,fmod,PI,floor;
import std.algorithm : min,max;
@safe:
private enum huePeriod=2*cast(double)PI;
private enum supported(T)=is(T==ubyte)||is(T==ushort)||is(T==float)||is(T==double);
private alias Status=Result!(void,RasterImageError);

/// RGB transfer; `.init` is encoded sRGB, never an inferred image profile.
enum ColorTransfer : ubyte
{
    /// IEC sRGB encoding; computation decodes to linear RGB.
    srgb,
    /// Linear sRGB primaries with D65 white.
    linear
}
/// Final linear RGB gamut policy; `.init` clips each component to [0,1].
enum ColorGamut : ubyte
{
    /// Clip components independently; this is not perceptual gamut mapping.
    clip,
    /// Return invalidSample if a component is outside [0,1].
    reject
}
/// Unavailable active color/numeric input; `.init` rejects it.
enum ColorMissing : ubyte
{
    /// Return invalidSample for active unavailable input.
    reject,
    /// Copy the original sample, including its bit pattern, without interpreting it.
    preserve
}
/// Straight-RGB channel declaration; `.init` reads sRGB planes 0,1,2.
struct ColorInput
{
    /// Red plane, distinct from green and blue.
    size_t red=0;
    /// Green plane.
    size_t green=1;
    /// Blue plane.
    size_t blue=2;
    /// Source/output transfer; never an implicit ICC profile conversion.
    ColorTransfer transfer=ColorTransfer.srgb;
}
/// Compose manual correction, numeric/color LUTs and scalar display with UFCS.
@system unittest
{
    import imagery.color_ops;
    import imagery.raster_ops : ImageOperationLimits,ImageSampleDomain;
    import imagery.threshold : ThresholdInput;
    import raster : RasterLease,Region2D,OwnedByteResource,PlaneByteLayout,tryAdoptMallocResource,tryImportOwnedRaster;
    import core.stdc.stdlib : malloc,free;
    import std.exception : enforce;
    auto memory=cast(ubyte*)malloc(4);enforce(memory !is null);
    memory[0..4]=[ubyte(32),64,96,128];OwnedByteResource backing;
    if(!tryAdoptMallocResource(memory,4,backing)){free(memory);enforce(false);}
    RasterLease!ubyte source;
    enforce(tryImportOwnedRaster!ubyte(backing,[PlaneByteLayout(0,4,4),PlaneByteLayout(1,4,4),PlaneByteLayout(2,4,4),PlaneByteLayout(3,4,4)],Region2D(0,0,1,1),source).ok);
    const roi=Region2D(0,0,1,1);auto limits=ImageOperationLimits(4096,0);auto plans=ColorPlanLimits(4096,8192);
    ColorCorrection correction;correction.gains=[1.1,1,.9];
    auto correctedStatus=source.view.tryCorrectColorOwned(roi,ColorInput.init,correction,limits);
    enforce(correctedStatus.hasValue);auto corrected=correctedStatus.value();ubyte alpha;
    enforce(corrected.view.trySample(3,0,0,alpha)&&alpha==128);
    double[][] table=[[0.,1.]];LutOptions options;options.inputDomain=ImageSampleDomain.normalized;options.outputDomain=ImageSampleDomain.normalized;
    LutPlan lut;enforce(table.tryPrepareLut(options,plans,lut).hasValue);
    bool[4] affected=[true,true,true,false];auto numeric=corrected.view.tryApplyLutOwned(roi,affected[],lut,limits);enforce(numeric.hasValue);
    double[24] cube=0;foreach(b;0..2)foreach(g;0..2)foreach(r;0..2){const i=3*(4*b+2*g+r);cube[i]=r;cube[i+1]=g;cube[i+2]=b;}
    ColorLutPlan colorLut;enforce(cube[].tryPrepareColorLut(2,ColorTransfer.linear,plans,colorLut).hasValue);
    auto mapped=source.view.tryApplyColorLutOwned(roi,ColorInput.init,colorLut,ColorGamut.clip,limits);enforce(mapped.hasValue);
    double[8] rgba=[0.,0,1,0,1,1,0,1];PalettePlan palette;enforce(rgba[].tryPreparePalette(plans,palette).hasValue);
    ThresholdInput input;input.domain=ImageSampleDomain.normalized;
    auto displayStatus=source.view.tryPseudocolorOwned(roi,input,palette,PseudocolorOptions.init,limits);
    enforce(displayStatus.hasValue);auto display=displayStatus.value();float available;
    enforce(display.view.trySample(4,0,0,available)&&available==1);
}

/// Caller-chosen linear RGB and OKLab correction; `.init` is exact identity.
struct ColorCorrection
{
    /// Finite nonnegative linear RGB gains; no automatic illuminant estimate.
    double[3] gains=[1,1,1];
    /// Finite row-major linear RGB 3x3 matrix, applied after gains.
    double[9] matrix=[1,0,0,0,1,0,0,0,1];
    /// Finite linear RGB offsets, applied after the matrix.
    double[3] offsets=[0,0,0];
    /// Finite nonnegative OKLab a/b scale; one preserves chroma.
    double saturation=1;
    /// Finite counterclockwise rotation of the OKLab a/b plane, in radians modulo 2*pi.
    double hueRadians=0;
    /// Explicit final gamut policy.
    ColorGamut gamut=ColorGamut.clip;
}
/// LUT coordinate handling; `.init` clamps to the declared endpoints.
enum LutOutside : ubyte
{
    /// Use the nearest endpoint for a finite outlier.
    clamp,
    /// Return invalidSample for an active finite outlier.
    reject
}
/// One-dimensional table sampling; `.init` uses piecewise linear interpolation.
enum LutInterpolation : ubyte
{
    /// Interpolate between adjacent nodes.
    linear,
    /// Select nearest node, with exact halfway positions selecting the higher node.
    nearest
}
/// Bound immutable payload and conservative construction payload; `.init` admits none.
struct ColorPlanLimits
{
    /// New immutable double payload bytes, excluding plan metadata and old plans.
    size_t maxPlanBytes;
    /// Conservative construction payload, twice new immutable bytes; not an RSS bound.
    size_t maxWorkBytes;
    /// Optional query after the borrowed values have been snapshotted.
    bool delegate() @safe cancelled;
}
/// Numeric table coordinates/units; `.init` maps raw [0,1] to raw table values.
struct LutOptions
{
    /// Finite lower coordinate, strictly less than upper.
    double lower=0;
    /// Finite upper coordinate.
    double upper=1;
    /// Raw input or unsigned/max and unit floating input.
    ImageSampleDomain inputDomain=ImageSampleDomain.raw;
    /// Table-result units: raw storage, or normalized values converted to unsigned/max storage.
    ImageSampleDomain outputDomain=ImageSampleDomain.raw;
    /// Finite outlier handling.
    LutOutside outside=LutOutside.clamp;
    /// Table interpolation.
    LutInterpolation interpolation=LutInterpolation.linear;
}
/// Immutable copied numeric tables; `.init` is invalid, copying shares immutable data.
struct LutPlan
{
    private immutable(double)[] values;
    private size_t nodes,tables;
    private LutOptions options;
    private this(immutable(double)[] data,size_t nodeCount,size_t tableCount,LutOptions policy)
    {values=data;nodes=nodeCount;tables=tableCount;options=policy;}
    /// Inspect plan validity.
    /// Returns: True only after successful preparation.
    bool isValid() const pure nothrow @nogc{return nodes>=2&&tables!=0;}
    /// Measure retained numeric table storage.
    /// Returns: Double payload bytes, excluding metadata/allocator overhead.
    size_t payloadBytes() const pure nothrow @nogc{return values.length*double.sizeof;}
}
/// Immutable copied cubic RGB table; `.init` is invalid, copies share immutable data.
struct ColorLutPlan
{
    private immutable(double)[] values;
    private size_t edge;
    private ColorTransfer transfer;
    private this(immutable(double)[] data,size_t size,ColorTransfer working)
    {values=data;edge=size;transfer=working;}
    /// Inspect plan validity.
    /// Returns: True only after successful preparation.
    bool isValid() const pure nothrow @nogc{return edge>=2;}
    /// Measure retained cubic table storage.
    /// Returns: Double payload bytes, excluding metadata/allocator overhead.
    size_t payloadBytes() const pure nothrow @nogc{return values.length*double.sizeof;}
}
/// Immutable linear-premultiplied palette; `.init` is invalid, copies share immutable data.
struct PalettePlan
{
    private immutable(double)[] values;
    private this(immutable(double)[] data){values=data;}
    /// Inspect plan validity.
    /// Returns: True only after successful preparation.
    bool isValid() const pure nothrow @nogc{return values.length>=8;}
    /// Measure retained decoded palette storage.
    /// Returns: RGBA double payload bytes, excluding metadata/allocator overhead.
    size_t payloadBytes() const pure nothrow @nogc{return values.length*double.sizeof;}
}
/// Scalar range mapping; `.init` clamps [0,1] and excludes missing observations.
/// Palette entries are uniformly spaced: first at lower, last at upper.
/// Arbitrary per-entry stop coordinates are not accepted.
struct PseudocolorOptions
{
    /// Finite scalar lower endpoint in the ThresholdInput measurement units.
    double lower=0;
    /// Finite scalar upper endpoint, strictly greater than lower.
    double upper=1;
    /// Finite outlier handling.
    LutOutside outside=LutOutside.clamp;
    /// Availability/nonfinite/domain-invalid measurement policy.
    ThresholdMissing missing=ThresholdMissing.exclude;
}
private bool stopped(scope ImageOperationLimits limits)
{return limits.cancelled !is null&&limits.cancelled();}
private bool finite3(double[3] v) pure nothrow @nogc
{return isFinite(v[0])&&isFinite(v[1])&&isFinite(v[2]);}
private bool inputOK(ColorInput input,size_t planes) pure nothrow @nogc
{return input.red<planes&&input.green<planes&&input.blue<planes&&input.red!=input.green&&input.red!=input.blue&&input.green!=input.blue&&cast(uint)input.transfer<=ColorTransfer.max;}
private bool rangeOK(double lo,double hi,LutOutside outside) pure nothrow @nogc
{return isFinite(lo)&&isFinite(hi)&&lo<hi&&cast(uint)outside<=LutOutside.max;}
private double maximum(T)() pure nothrow @nogc
{static if(is(T==ubyte)||is(T==ushort))return T.max;else return 1;}
private T stored(T)(double value) pure nothrow @nogc
{static if(is(T==ubyte)||is(T==ushort))return cast(T)floor(min(cast(double)T.max,max(0.,value))+.5);else return cast(T)value;}
private double[3] linear(double[3] value,ColorTransfer transfer) pure nothrow @nogc
{if(transfer==ColorTransfer.linear)return value;const c=SRgbd(value[0],value[1],value[2]).toLinear;return [c.r,c.g,c.b];}
private double[3] encoded(double[3] value,ColorTransfer transfer) pure nothrow @nogc
{if(transfer==ColorTransfer.linear)return value;const c=LinearSRgbd(value[0],value[1],value[2]).toSRgb;return [c.r,c.g,c.b];}
private bool gamut(ref double[3] value,ColorGamut policy) pure nothrow @nogc
{
    if(!finite3(value))return false;
    foreach(ref v;value){if(policy==ColorGamut.reject&&(v<0||v>1))return false;v=min(1.,max(0.,v));}return true;
}
// Convex weights sum to one; use the existing complete scaled sum for raw doubles.
private double blend(double a,double b,double weight) pure nothrow @nogc
{if(weight==0)return a;if(weight==1)return b;Sum sum;sum.add(a,1-weight);sum.add(b,weight);return sum.value();}
private bool coordinate(double v,double lo,double hi,LutOutside outside,out double u) pure nothrow @nogc
{
    if(!isFinite(v))return false;
    if(v<=lo){u=0;return outside==LutOutside.clamp||v==lo;}
    if(v>=hi){u=1;return outside==LutOutside.clamp||v==hi;}
    const width=hi-lo;
    if(isFinite(width))u=(v-lo)/width;
    else {const scale=max(absValue(lo),absValue(hi));u=(v/scale-lo/scale)/(hi/scale-lo/scale);}
    u=min(1.,max(0.,u));return isFinite(u);
}
private double absValue(double v) pure nothrow @nogc{return v<0?-v:v;}
private Status planBudget(size_t count,scope ColorPlanLimits limits)
{
    if(count>size_t.max/(2*double.sizeof))return Status.failure(RasterImageError.invalidParameter);
    if(count*double.sizeof>limits.maxPlanBytes||count*2*double.sizeof>limits.maxWorkBytes)return Status.failure(RasterImageError.budgetExceeded);
    return Status.success();
}

/++
Copy one shared numeric table or one table per source plane into an immutable plan.
Params:
    tables = Equal-sized finite node arrays, 2..65536 nodes each; one shared array or one per application plane.
    options = Explicit coordinate, storage units, interpolation and outlier policy.
    limits = Immutable and conservative construction payload limits plus cancellation.
    plan = Existing plan, replaced only on success; unchanged on returned failure or exception.
Returns: Success or invalidParameter/budgetExceeded/cancelled. No borrowed table survives.
Throws: Allocation and cancellation-query exceptions propagate. Construction is linear in nodes.
+/
Result!(void,RasterImageError) tryPrepareLut(scope const(double[][]) tables,LutOptions options,
    scope ColorPlanLimits limits,ref LutPlan plan)
{
    if(!tables.length||tables[0].length<2||tables[0].length>65536||!rangeOK(options.lower,options.upper,options.outside)||
        cast(uint)options.interpolation>LutInterpolation.max||cast(uint)options.inputDomain>ImageSampleDomain.max||cast(uint)options.outputDomain>ImageSampleDomain.max||tables.length>size_t.max/tables[0].length)
        return Status.failure(RasterImageError.invalidParameter);
    const count=tables.length*tables[0].length;const budget=planBudget(count,limits);if(budget.hasError)return budget;
    foreach(table;tables){if(table.length!=tables[0].length)return Status.failure(RasterImageError.invalidParameter);foreach(v;table)if(!isFinite(v))return Status.failure(RasterImageError.invalidParameter);}
    auto copy=new double[count];foreach(i,table;tables)copy[i*table.length..(i+1)*table.length]=table[];
    LutPlan candidate;candidate.values=copy.idup;candidate.nodes=tables[0].length;candidate.tables=tables.length;candidate.options=options;
    if(limits.cancelled !is null&&limits.cancelled())return Status.failure(RasterImageError.cancelled);
    plan=candidate;return Status.success();
}
/// Prepare a shared identity table; default plan limits deliberately reject allocation.
@safe unittest
{
    double[][] table=[[0.,1.]];LutPlan plan;
    assert(table.tryPrepareLut(LutOptions.init,ColorPlanLimits(16,32),plan).hasValue);
    assert(plan.isValid&&plan.payloadBytes==16);
}

/++
Copy a cubic RGB table with red index varying fastest, then green, then blue.
Params:
    values = Flat RGB triples, exactly edge cubed times three finite values; extended output values are allowed until application gamut policy.
    edge = Number of nodes per axis, 2..65, normalized coordinates [0,1].
    transfer = Linear or encoded sRGB working/table space.
    limits = Immutable and construction payload caps; query runs after snapshotting.
    plan = Output replaced on success only; previous plan survives failures/exceptions.
Returns: Status; no input borrow survives. Application uses trilinear interpolation.
Throws: Allocation and cancellation-query exceptions propagate. Preparation is linear in table size.
+/
Result!(void,RasterImageError) tryPrepareColorLut(scope const(double)[] values,size_t edge,
    ColorTransfer transfer,scope ColorPlanLimits limits,ref ColorLutPlan plan)
{
    if(edge<2||edge>65||values.length!=edge*edge*edge*3||cast(uint)transfer>ColorTransfer.max)return Status.failure(RasterImageError.invalidParameter);
    const budget=planBudget(values.length,limits);if(budget.hasError)return budget;
    foreach(v;values)if(!isFinite(v))return Status.failure(RasterImageError.invalidParameter);
    ColorLutPlan candidate;candidate.values=values.idup;candidate.edge=edge;candidate.transfer=transfer;
    if(limits.cancelled !is null&&limits.cancelled())return Status.failure(RasterImageError.cancelled);
    plan=candidate;return Status.success();
}
/// Cubic tables contain three values per grid node, in red-fastest order.
@safe unittest
{
    double[24] table=0;ColorLutPlan plan;
    assert(table[].tryPrepareColorLut(2,ColorTransfer.linear,ColorPlanLimits(192,384),plan).hasValue);
    assert(plan.isValid);
}

/++
Prepare finite unit straight-sRGB RGBA entries for scalar pseudocolor.
Entries are uniformly spaced over the application range: first at lower, last
at upper; intermediate stops divide that measurement interval equally.
Params:
    rgba = Flat RGBA quadruples, 2..65536 entries, each component finite [0,1].
    limits = Decoded immutable and conservative construction payload admission.
    plan = Existing plan, replaced only on success; failures/exceptions preserve it.
Returns: Status. Entries are copied and decoded to linear-premultiplied RGB/alpha;
valid transparent entries remain available but have zero color.
Throws: Allocation and cancellation-query exceptions propagate. Work is linear in entries.
+/
Result!(void,RasterImageError) tryPreparePalette(scope const(double)[] rgba,
    scope ColorPlanLimits limits,ref PalettePlan plan)
{
    if(rgba.length<8||rgba.length%4||rgba.length/4>65536)return Status.failure(RasterImageError.invalidParameter);
    const budget=planBudget(rgba.length,limits);if(budget.hasError)return budget;
    foreach(v;rgba)if(!isFinite(v)||v<0||v>1)return Status.failure(RasterImageError.invalidParameter);
    auto copy=new double[rgba.length];
    foreach(i;0..rgba.length/4){const c=linear([rgba[4*i],rgba[4*i+1],rgba[4*i+2]],ColorTransfer.srgb),a=rgba[4*i+3];foreach(k;0..3)copy[4*i+k]=c[k]*a;copy[4*i+3]=a;}
    PalettePlan candidate;candidate.values=copy.idup;
    if(limits.cancelled !is null&&limits.cancelled())return Status.failure(RasterImageError.cancelled);
    plan=candidate;return Status.success();
}
/// Transparent palette entries do not turn valid measurements into missing data.
@safe unittest
{
    double[8] rgba=[1.,0,0,0,0,0,1,1];PalettePlan plan;
    assert(rgba[].tryPreparePalette(ColorPlanLimits(64,128),plan).hasValue);
    assert(plan.isValid);
}

private bool correctionOK(ColorCorrection o) pure nothrow @nogc
{
    if(!isFinite(o.saturation)||o.saturation<0||!isFinite(o.hueRadians)||cast(uint)o.gamut>ColorGamut.max)return false;
    foreach(v;o.gains)if(!isFinite(v)||v<0)return false;
    foreach(v;o.matrix)if(!isFinite(v))return false;
    return finite3(o.offsets);
}
private struct Correction
{
    ColorCorrection options;
    bool neutral;
    bool apply(ref double[3] rgb) const pure nothrow @nogc
    {
        double[3] gained,mapped;
        foreach(i;0..3)gained[i]=rgb[i]*options.gains[i];if(!finite3(gained))return false;
        foreach(i;0..3){mapped[i]=options.offsets[i];foreach(j;0..3)mapped[i]+=options.matrix[3*i+j]*gained[j];}if(!finite3(mapped))return false;
        if(options.saturation!=1||(options.hueRadians % huePeriod)!=0)
        {
            // Achromatic RGB has no hue. Preserve it without a noisy matrix round trip.
            if(mapped[0]!=mapped[1]||mapped[1]!=mapped[2])
            {
                const lab=LinearSRgbd(mapped[0],mapped[1],mapped[2]).toXyzD65.toOklab;
                const angle=(options.hueRadians % huePeriod),c=cos(angle),s=sin(angle);
                const a=(lab.a*c-lab.b*s)*options.saturation,b=(lab.a*s+lab.b*c)*options.saturation;
                if(!isFinite(a)||!isFinite(b)||!isFinite(lab.l))return false;
                const changed=Oklabd(lab.l,a,b).toXyzD65.toLinearSRgb;mapped=[changed.r,changed.g,changed.b];
            }
        }
        rgb=mapped;return gamut(rgb,options.gamut);
    }
}
private struct Cube
{
    ColorLutPlan plan;
    ColorGamut policy;
    enum neutral=false;
    bool apply(ref double[3] rgb) const pure nothrow @nogc
    {
        auto value=encoded(rgb,plan.transfer);size_t[3] lo;double[3] t;
        foreach(k;0..3){const p=min(1.,max(0.,value[k]))*(plan.edge-1);lo[k]=min(cast(size_t)floor(p),plan.edge-2);t[k]=p-lo[k];}
        double[3] mapped=[0,0,0];
        foreach(b;0..2)foreach(g;0..2)foreach(r;0..2)
        {
            const weight=(r?t[0]:1-t[0])*(g?t[1]:1-t[1])*(b?t[2]:1-t[2]);
            if(weight==0)continue;const index=3*((lo[2]+b)*plan.edge*plan.edge+(lo[1]+g)*plan.edge+lo[0]+r);
            foreach(k;0..3)mapped[k]+=plan.values[index+k]*weight;
        }
        if(!finite3(mapped))return false;rgb=linear(mapped,plan.transfer);return gamut(rgb,policy);
    }
}
private auto renderColor(T,Op)(scope RasterView!T source,Region2D roi,ColorInput input,Op operation,
    scope ImageOperationLimits limits,ColorMissing missing,scope RasterView!ubyte coverage,scope RasterView!ubyte validity)
{
    alias R=Result!(RasterLease!T,RasterImageError);
    foreach(mask;[coverage,validity]){const status=preflight(source,roi,mask);if(status.hasError)return R.failure(status.error());}
    if(!inputOK(input,source.planeCount)||cast(uint)missing>ColorMissing.max)return R.failure(RasterImageError.invalidParameter);
    size_t bytes;if(!payload(roi.width,roi.height,source.planeCount,T.sizeof,bytes))return R.failure(RasterImageError.invalidRegion);
    if(bytes>limits.maxResultBytes)return R.failure(RasterImageError.budgetExceeded);
    if(stopped(limits))return R.failure(RasterImageError.cancelled);
    RasterLease!T owner;if(!allocateRaster(roi.width,roi.height,source.planeCount,bytes,owner))return R.failure(RasterImageError.allocationFailed);
    bool writable;scope auto output=owner.tryWritableView(writable);if(!writable)return R.failure(RasterImageError.sampleFailure);
    foreach(y;0..roi.height)
    {
        if(stopped(limits))return R.failure(RasterImageError.cancelled);
        foreach(x;0..roi.width)
        {
            const sx=roi.x+x,sy=roi.y+y;
            foreach(c;0..source.planeCount){T v;if(!source.trySample(c,sx,sy,v)||!output.trySetSample(c,x,y,v))return R.failure(RasterImageError.sampleFailure);}
            ubyte amount=255;if(coverage.planeCount&&!coverage.trySample(0,sx,sy,amount))return R.failure(RasterImageError.sampleFailure);
            if(!amount)continue;
            if(!validAt(validity,sx,sy)){if(missing==ColorMissing.preserve)continue;return R.failure(RasterImageError.invalidSample);}
            double[3] rgb;foreach(k,c;[input.red,input.green,input.blue]){T v;if(!source.trySample(c,sx,sy,v))return R.failure(RasterImageError.sampleFailure);rgb[k]=v/maximum!T;}
            if(!finite3(rgb)||rgb[0]<0||rgb[1]<0||rgb[2]<0||rgb[0]>1||rgb[1]>1||rgb[2]>1)return R.failure(RasterImageError.invalidSample);
            if(operation.neutral)continue;
            const original=linear(rgb,input.transfer);double[3] mapped=original;
            if(!operation.apply(mapped))return R.failure(RasterImageError.invalidSample);
            foreach(k;0..3)mapped[k]=blend(original[k],mapped[k],amount/255.);
            mapped=encoded(mapped,input.transfer);if(!finite3(mapped))return R.failure(RasterImageError.invalidSample);
            foreach(k,c;[input.red,input.green,input.blue])if(!output.trySetSample(c,x,y,stored!T(min(1.,max(0.,mapped[k]))*maximum!T)))return R.failure(RasterImageError.sampleFailure);
        }
    }
    if(stopped(limits))return R.failure(RasterImageError.cancelled);
    return rasterSuccess!RasterImageError(owner);
}

/++
Apply caller-chosen white-balance gains, channel mixing and OKLab hue/chroma correction.
See the $(LINK2 ColorInput.html, complete successful owned/UFCS example) for
checked owner extraction and composition.
Params:
    T = Source sample type: ubyte, ushort, float or double.
    source = Stable typed straight RGB raster; unrelated planes are copied bit-for-bit.
    roi = Nonempty output region in full-source pixel coordinates; owned result starts at zero.
    input = Three distinct RGB roles and sRGB/linear transfer; unsigned/max or unit floating color.
    correction = Gains then linear matrix/offset, then OKLab a/b rotation/scale and gamut policy.
    limits = New pixel payload and cancellation; no dynamic pixel scratch, so maxWorkBytes may be zero.
    missing = Reject active unavailable input or preserve its original bits.
    coverage = Optional full-source one-plane graded byte edit coverage, amount/255; zero copies without reading color semantics.
    validity = Optional full-source availability, independent of coverage/alpha.
Returns: Independently owned same-type/all-plane raster, or error without a partial
owner. Exact neutral settings copy active finite in-domain color unchanged.
Other active nonfinite/domain-invalid colors fail even under preserve (which only
covers unavailable observations). Source/backing must stay stable; no source is
changed. Budgets exclude metadata, scalar stack, allocator overhead and RSS.
Throws: Allocation and cancellation-query exceptions propagate. Work is linear
in output pixels/planes; cooperative cancellation is checked per row and publication.
+/
Result!(RasterLease!T,RasterImageError) tryCorrectColorOwned(T)(scope RasterView!T source,Region2D roi,
    ColorInput input,ColorCorrection correction,scope ImageOperationLimits limits,
    ColorMissing missing=ColorMissing.reject,scope RasterView!ubyte coverage=RasterView!ubyte.init,
    scope RasterView!ubyte validity=RasterView!ubyte.init) if(supported!T)
{
    alias R=Result!(RasterLease!T,RasterImageError);if(!correctionOK(correction))return R.failure(RasterImageError.invalidParameter);
    Correction op;op.options=correction;op.neutral=correction.gains==[1.,1,1]&&correction.matrix==[1.,0,0,0,1,0,0,0,1]&&correction.offsets==[0.,0,0]&&correction.saturation==1&&(correction.hueRadians % huePeriod)==0;
    return renderColor(source,roi,input,op,limits,missing,coverage,validity);
}
/// Preserve alpha and choose RGB roles explicitly when correcting a borrowed image.
@safe unittest
{
    auto r=RasterView!ubyte.init.tryCorrectColorOwned(Region2D(0,0,1,1),ColorInput.init,ColorCorrection.init,ImageOperationLimits(4096,0));
    assert(r.hasError);
}

/++
Apply a prepared 3D RGB table with trilinear interpolation in its declared working space.
See the $(LINK2 ColorInput.html, complete successful owned/UFCS example) for
checked owner extraction and composition.
Params:
    T = Source sample type: ubyte, ushort, float or double.
    source = Stable straight RGB typed view; alpha/unrelated planes copied exactly.
    roi = Complete point-operation output ROI, in source coordinates; output starts at zero.
    input = Explicit RGB roles and source/output transfer, unsigned/max or unit floating.
    plan = Valid immutable table; red varies fastest, then green, then blue.
    gamutPolicy = Clip or reject mapped linear RGB outside [0,1].
    limits = New pixel payload and cancellation, zero dynamic pixel scratch.
    missing = Unavailable active color policy.
    coverage = Optional full-source graded edit coverage, mixed in linear light.
    validity = Optional full-source availability independent of opacity.
Returns: Independent same-type/all-plane owner, or error without a partial owner.
Finite table outputs can extend gamut; nonfinite interpolation/conversion fails.
Keep all source/mask backing stable. Returned failures do not change source.
Budgets exclude metadata, stack, allocator overhead and RSS; table payload is existing input.
Throws: Allocation and query exceptions propagate. Work is pixels/planes plus eight table vertices per color.
+/
Result!(RasterLease!T,RasterImageError) tryApplyColorLutOwned(T)(scope RasterView!T source,Region2D roi,
    ColorInput input,ColorLutPlan plan,ColorGamut gamutPolicy,scope ImageOperationLimits limits,
    ColorMissing missing=ColorMissing.reject,scope RasterView!ubyte coverage=RasterView!ubyte.init,
    scope RasterView!ubyte validity=RasterView!ubyte.init) if(supported!T)
{
    alias R=Result!(RasterLease!T,RasterImageError);if(!plan.isValid||cast(uint)gamutPolicy>ColorGamut.max)return R.failure(RasterImageError.invalidParameter);
    return renderColor(source,roi,input,Cube(plan,gamutPolicy),limits,missing,coverage,validity);
}
/// A prepared color LUT is immutable shared data; default plans cannot be applied.
@safe unittest
{
    auto r=RasterView!float.init.tryApplyColorLutOwned(Region2D(0,0,1,1),ColorInput.init,ColorLutPlan.init,ColorGamut.clip,ImageOperationLimits(4096,0));
    assert(r.hasError);
}

/++
Map explicitly selected numeric planes through one shared or per-plane table.
See the $(LINK2 ColorInput.html, complete successful owned/UFCS example) for
checked owner extraction and composition.
Params:
    T = Source sample type: ubyte, ushort, float or double.
    source = Stable u8/u16/f32/f64 raster; active numeric observations must be finite.
    roi = Nonempty full-source ROI; owned result starts at zero.
    affected = Exactly one flag per source plane; alpha changes only when explicitly selected.
    plan = Valid immutable LUT, with one table or one table per source plane.
    limits = New same-type pixel payload and cancellation; no dynamic pixel scratch.
    missing = Reject active unavailable input or preserve original bits.
    coverage = Optional full-source graded byte amount/255; numeric blending uses declared output storage units.
    validity = Optional full-source availability independent of edit coverage.
Returns: Independent all-plane owner or error without a partial owner. Unselected
and zero-coverage samples preserve exact bits. Normalized input requires [0,1]
after unsigned/max; normalized table results must also be [0,1]. Raw unsigned
results saturate/round half-up; float overflow fails. Immutable plans retain no
source borrow. Source/mask/affected backing must remain stable. Caps exclude
metadata/stack/allocator/RSS; existing plans are not new working payload.
Throws: Allocation and cancellation-query exceptions propagate. Work is linear in pixels/planes.
+/
Result!(RasterLease!T,RasterImageError) tryApplyLutOwned(T)(scope RasterView!T source,Region2D roi,
    scope const(bool)[] affected,LutPlan plan,scope ImageOperationLimits limits,
    ColorMissing missing=ColorMissing.reject,scope RasterView!ubyte coverage=RasterView!ubyte.init,
    scope RasterView!ubyte validity=RasterView!ubyte.init) if(supported!T)
{
    alias R=Result!(RasterLease!T,RasterImageError);
    foreach(mask;[coverage,validity]){const s=preflight(source,roi,mask);if(s.hasError)return R.failure(s.error());}
    if(affected.length!=source.planeCount)return R.failure(RasterImageError.invalidChannels);
    if(!plan.isValid||(plan.tables!=1&&plan.tables!=source.planeCount)||cast(uint)missing>ColorMissing.max)return R.failure(RasterImageError.invalidParameter);
    size_t bytes;if(!payload(roi.width,roi.height,source.planeCount,T.sizeof,bytes))return R.failure(RasterImageError.invalidRegion);
    if(bytes>limits.maxResultBytes)return R.failure(RasterImageError.budgetExceeded);if(stopped(limits))return R.failure(RasterImageError.cancelled);
    RasterLease!T owner;if(!allocateRaster(roi.width,roi.height,source.planeCount,bytes,owner))return R.failure(RasterImageError.allocationFailed);
    bool writable;scope auto output=owner.tryWritableView(writable);if(!writable)return R.failure(RasterImageError.sampleFailure);
    foreach(y;0..roi.height)
    {
        if(stopped(limits))return R.failure(RasterImageError.cancelled);
        foreach(x;0..roi.width)
        {
            const sx=roi.x+x,sy=roi.y+y;ubyte amount=255;if(coverage.planeCount&&!coverage.trySample(0,sx,sy,amount))return R.failure(RasterImageError.sampleFailure);
            bool active=false;foreach(a;affected)active|=a;
            const available=!amount||!active||validAt(validity,sx,sy);if(!available&&missing==ColorMissing.reject)return R.failure(RasterImageError.invalidSample);
            foreach(c;0..source.planeCount)
            {
                T original;if(!source.trySample(c,sx,sy,original))return R.failure(RasterImageError.sampleFailure);T result=original;
                if(amount&&affected[c]&&available)
                {
                    double v=original;if(plan.options.inputDomain==ImageSampleDomain.normalized)v/=maximum!T;
                    if(!isFinite(v)||(plan.options.inputDomain==ImageSampleDomain.normalized&&(v<0||v>1)))return R.failure(RasterImageError.invalidSample);
                    double u;if(!coordinate(v,plan.options.lower,plan.options.upper,plan.options.outside,u))return R.failure(RasterImageError.invalidSample);
                    const p=u*(plan.nodes-1),index=min(cast(size_t)floor(p),plan.nodes-2),t=p-index;const start=(plan.tables==1?0:c)*plan.nodes;
                    double mapped=plan.options.interpolation==LutInterpolation.nearest?plan.values[start+cast(size_t)floor(p+.5)]:blend(plan.values[start+index],plan.values[start+index+1],t);
                    if(plan.options.outputDomain==ImageSampleDomain.normalized){if(mapped<0||mapped>1)return R.failure(RasterImageError.invalidSample);mapped*=maximum!T;}
                    mapped=blend(original,mapped,amount/255.);if(!isFinite(mapped))return R.failure(RasterImageError.invalidSample);
                    result=stored!T(mapped);static if(is(T==float))if(!isFinite(result))return R.failure(RasterImageError.invalidSample);
                }
                if(!output.trySetSample(c,x,y,result))return R.failure(RasterImageError.sampleFailure);
            }
        }
    }
    if(stopped(limits))return R.failure(RasterImageError.cancelled);return rasterSuccess!RasterImageError(owner);
}
/// Numeric selection includes alpha only when its flag is true.
@safe unittest
{
    bool[1] selected=[true];
    auto r=RasterView!double.init.tryApplyLutOwned(Region2D(0,0,1,1),selected[],LutPlan.init,ImageOperationLimits(4096,0));
    assert(r.hasError);
}

/++
Colorize an explicit scalar measurement with a linear-premultiplied palette.
See the $(LINK2 ColorInput.html, complete successful owned/UFCS example) for
checked owner extraction and composition.
Params:
    T = Source sample type: ubyte, ushort, float or double.
    source = Stable typed numeric or declared straight-RGB-luminance source.
    roi = Output ROI in full-source coordinates; result starts at zero.
    input = ThresholdInput measurement roles/units, not inferred bands.
    plan = Valid copied palette of straight-sRGB entries, decoded during preparation.
    options = Finite measurement range, outlier and missing policy.
    limits = New five-plane Float32 pixel payload and cancellation; no dynamic pixel scratch.
    application = Optional full-source binary byte selection; any nonzero value participates without grading.
    validity = Optional full-source input availability, separate from selection/alpha.
Returns: Independent float owner with normalized straight-sRGB R,G,B,A and 0/1
validity at indices 0..4, or error without partial owner. Palette stops are
uniformly spaced in the declared measurement interval, from lower to upper. Unselected/excluded
measurements emit five zeros. Valid transparent output emits zero RGBA and
validity one. Interpolation blends premultiplied linear RGB and alpha, then
unpremultiplies positive alpha and encodes sRGB. Source stays unchanged; all
backing stays stable during the synchronous call. Limits exclude metadata,
scalar stack, allocator overhead and total-process/RSS memory.
Throws: Allocation and cancellation-query exceptions propagate. Work is linear in pixels.
+/
Result!(RasterLease!float,RasterImageError) tryPseudocolorOwned(T)(scope RasterView!T source,Region2D roi,
    ThresholdInput input,PalettePlan plan,PseudocolorOptions options,scope ImageOperationLimits limits,
    scope RasterView!ubyte application=RasterView!ubyte.init,scope RasterView!ubyte validity=RasterView!ubyte.init) if(supported!T)
{
    alias R=Result!(RasterLease!float,RasterImageError);
    foreach(mask;[application,validity]){const s=preflight(source,roi,mask);if(s.hasError)return R.failure(s.error());}
    if(!plan.isValid||!inputValid(input,source.planeCount)||!rangeOK(options.lower,options.upper,options.outside)||cast(uint)options.missing>ThresholdMissing.max)return R.failure(RasterImageError.invalidParameter);
    size_t bytes;if(!payload(roi.width,roi.height,5,float.sizeof,bytes))return R.failure(RasterImageError.invalidRegion);
    if(bytes>limits.maxResultBytes)return R.failure(RasterImageError.budgetExceeded);if(stopped(limits))return R.failure(RasterImageError.cancelled);
    RasterLease!float owner;if(!allocateRaster(roi.width,roi.height,5,bytes,owner))return R.failure(RasterImageError.allocationFailed);
    bool writable;scope auto output=owner.tryWritableView(writable);if(!writable)return R.failure(RasterImageError.sampleFailure);
    foreach(y;0..roi.height)
    {
        if(stopped(limits))return R.failure(RasterImageError.cancelled);
        foreach(x;0..roi.width)
        {
            const sx=roi.x+x,sy=roi.y+y;double[5] values=[0,0,0,0,0];
            if(validAt(application,sx,sy))
            {
                double v;const available=validAt(validity,sx,sy)&&measurement(source,sx,sy,input,v);
                if(!available&&options.missing==ThresholdMissing.reject)return R.failure(RasterImageError.invalidSample);
                if(available)
                {
                    double u;if(!coordinate(v,options.lower,options.upper,options.outside,u))return R.failure(RasterImageError.invalidSample);
                    const nodes=plan.values.length/4,p=u*(nodes-1),i=min(cast(size_t)floor(p),nodes-2),t=p-i;
                    foreach(k;0..4)values[k]=blend(plan.values[4*i+k],plan.values[4*(i+1)+k],t);
                    if(values[3]>0){const rgb=encoded([values[0]/values[3],values[1]/values[3],values[2]/values[3]],ColorTransfer.srgb);foreach(k;0..3)values[k]=min(1.,max(0.,rgb[k]));}
                    else values[0..3]=0;
                    values[4]=1;
                }
            }
            foreach(c;0..5)if(!output.trySetSample(c,x,y,cast(float)values[c]))return R.failure(RasterImageError.sampleFailure);
        }
    }
    if(stopped(limits))return R.failure(RasterImageError.cancelled);return rasterSuccess!RasterImageError(owner);
}
/// Scalar validity is separate from zero alpha and from binary application membership.
@safe unittest
{
    auto r=RasterView!ushort.init.tryPseudocolorOwned(Region2D(0,0,1,1),ThresholdInput.init,PalettePlan.init,PseudocolorOptions.init,ImageOperationLimits(4096,0));
    assert(r.hasError);
}
