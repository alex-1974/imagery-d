# Correct color and map scalar measurements

This develop addition after v0.5.0 is a direct import: `imagery.color_ops`.
For exposure/contrast curves see Levels and brightness/contrast; for manual
white balance, channel mixing and hue/chroma changes use `tryCorrectColorOwned`.
There is no automatic illuminant estimator or inferred ICC/sensor profile.

| Task | Entry point |
| --- | --- |
| Linear RGB gains/matrix, then OKLab hue/chroma | `source.tryCorrectColorOwned(...)` |
| Shared or per-plane numeric lookup tables | `source.tryApplyLutOwned(...)` |
| RGB-to-RGB cubic color table | `source.tryApplyColorLutOwned(...)` |
| Scalar or luminance measurement to display RGBA | `source.tryPseudocolorOwned(...)` |

## Declare roles and units

ColorInput declares three distinct straight-RGB planes, default 0/1/2, and sRGB
or linear-sRGB transfer. Unsigned components divide by their maximum; float and
double RGB must already be finite [0,1]. Floating 0..255 color is not normalized
automatically. Alpha and unrelated channels are copied bit-for-bit, including
zero, NaN and signed zero. They do not weight RGB or determine input availability.
Unpremultiply associated input before declaring it straight RGB.

Correction applies finite nonnegative linear RGB gains, then a finite row-major
3x3 matrix and offsets, then an OKLab a/b rotation and chroma scale through
color-d. Hue is radians counterclockwise in the a/b plane, independent of image
axis orientation; its binary64 period is 2*double(pi). Saturation is nonnegative,
zero removes chroma, and one preserves it. This is not HSV saturation. Exact
achromatic RGB needs no hue. Fully neutral correction copies active, valid RGB
exactly. Final gamut clipping is componentwise, not perceptual gamut mapping;
choose reject to detect out-of-gamut results. Nonfinite arithmetic fails.

Numeric LUTs interpret selected planes independently, including alpha only when
its affected flag is true. InputDomain is raw storage or normalized unsigned/max
and unit floating values. OutputDomain describes **table-result units**: raw
storage, or normalized values converted back to unsigned storage. A normalized
table result must be [0,1]. Graded coverage then blends in storage units with
the original; unselected/partially retained raw source values are not globally
normalized. One shared table or one per source plane has 2..65536 equal-spaced
nodes. Coordinate endpoints, clamp/reject and nearest/linear interpolation are
explicit. Raw unsigned results saturate and round half-up; float overflow fails.

3D tables have edge size 2..65, RGB triples, red index fastest, then green and
blue. Coordinates are normalized RGB in declared sRGB or linear-sRGB working
space; interpolation is trilinear. The application converts from/to the source
transfer. No cube-file parser, tetrahedral interpolator or profile engine is
implied. Numeric and color LUTs intentionally have different transfer semantics.

## Compose manual correction, LUTs and a scalar display

This complete program uses public imports and retains each successful owner.
Replace fixture creation with a decoded raster owner in an application.

```d
import imagery.color_ops;
import imagery.raster_ops : ImageOperationLimits, ImageSampleDomain;
import imagery.threshold : ThresholdInput, ThresholdSignal;
import raster : RasterLease, OwnedByteResource, PlaneByteLayout, Region2D,
    tryAdoptMallocResource, tryImportOwnedRaster;
import core.stdc.stdlib : malloc, free;
import std.exception : enforce;

RasterLease!ubyte fixture() @trusted
{
    // Example setup: twelve initialized bytes; validated layouts transfer ownership.
    auto memory=cast(ubyte*)malloc(12);enforce(memory !is null);
    memory[0..12]=[ubyte(32),64,96,0,128,32,16,128,220,220,220,255];
    OwnedByteResource backing;
    if(!tryAdoptMallocResource(memory,12,backing)){free(memory);enforce(false);}
    RasterLease!ubyte owner;
    enforce(tryImportOwnedRaster!ubyte(backing,
        [PlaneByteLayout(0,12,4),PlaneByteLayout(1,12,4),
         PlaneByteLayout(2,12,4),PlaneByteLayout(3,12,4)],
        Region2D(0,0,3,1),owner).ok);
    return owner;
}
void main() @safe
{
    auto source=fixture();const roi=Region2D(0,0,3,1);
    auto limits=ImageOperationLimits(4096,0);
    auto planLimits=ColorPlanLimits(65536,131072);
    ColorCorrection correction;correction.gains=[1.1,1,.9];
    correction.saturation=1.2;
    auto status=source.view.tryCorrectColorOwned(roi,ColorInput.init,correction,limits);
    enforce(status.hasValue);auto corrected=status.value();ubyte alpha;
    enforce(corrected.view.trySample(3,1,0,alpha)&&alpha==128);

    double[][] tables=[[0.,.25,1.]];LutOptions numeric;
    numeric.inputDomain=ImageSampleDomain.normalized;
    numeric.outputDomain=ImageSampleDomain.normalized;
    LutPlan lut;enforce(tables.tryPrepareLut(numeric,planLimits,lut).hasValue);
    bool[4] affected=[true,true,true,false];
    auto numericStatus=corrected.view.tryApplyLutOwned(roi,affected[],lut,limits);
    enforce(numericStatus.hasValue);auto mapped=numericStatus.value();

    double[24] cube=0;
    foreach(b;0..2)foreach(g;0..2)foreach(r;0..2)
    {const i=3*(4*b+2*g+r);cube[i]=b;cube[i+1]=g;cube[i+2]=r;}
    ColorLutPlan colorLut;
    enforce(cube[].tryPrepareColorLut(2,ColorTransfer.linear,planLimits,colorLut).hasValue);
    auto colorStatus=mapped.view.tryApplyColorLutOwned(roi,ColorInput.init,
        colorLut,ColorGamut.clip,limits);
    enforce(colorStatus.hasValue);auto color=colorStatus.value();

    double[12] rgba=[0.,0,1,0,0,1,1,.5,1,1,0,1];PalettePlan palette;
    enforce(rgba[].tryPreparePalette(planLimits,palette).hasValue);
    ThresholdInput luminance;luminance.signal=ThresholdSignal.srgbLuminance;
    auto displayStatus=color.view.tryPseudocolorOwned(roi,luminance,palette,
        PseudocolorOptions.init,limits);
    enforce(displayStatus.hasValue);auto display=displayStatus.value();float available;
    enforce(display.view.planeCount==5&&display.view.trySample(4,1,0,available)&&available==1);
}
```

ThresholdInput and its signal enum come from `imagery.threshold`;
ImageSampleDomain and ImageOperationLimits come from `imagery.raster_ops`.
LUT/palette preparation copies its inputs into immutable shared data. Changing
caller arrays afterward cannot change the plan. Default plans are invalid;
preparation limits default to zero and ref outputs are preserved on failure or
exception. Copying a plan shares immutable storage; there is no mutable scratch
workspace or borrowed table behind it.

## Coverage, availability and local output coordinates

Optional coverage for correction/numeric/3D LUT application is a full-source
one-plane byte mask. A byte amount weights edits by amount/255. Color operations
blend original/mapped RGB in **linear light**; numeric LUTs blend in storage
units. Zero coverage preserves exact original bits without interpreting them.
A separate availability mask has nonzero/zero semantics. Active unavailable
input either fails or is copied under ColorMissing.preserve. Active finite-domain
errors still fail. Alpha does not stand in for either mask.

Pseudocolor instead uses binary application membership: any nonzero byte selects
one complete measurement. ThresholdMissing excludes missing/nonfinite/domain-invalid
measurements or rejects them. Coordinate outliers clamp or fail separately.
Palette stops are uniformly spaced in measurement units: entry zero is at
`lower`, entry N-1 at `upper`; arbitrary per-entry stop coordinates are not
accepted. Palettes contain finite unit straight-sRGB RGBA, but interpolate in
linear-premultiplied light. Results have five float planes: straight-sRGB RGBA,
then 0/1 availability. Missing/unselected cells are five zeros. Valid zero alpha
has zero RGBA and availability one; its color does not leak into adjacent stops.

Every owner has ROI width/height and local origin zero. A following operation
uses the new owner's coordinates; preserve the source ROI/grid externally for
metadata. Source pixels and mask/affected backing remain stable during each
synchronous call. These point operations give the same pixels whether a fixed
source is sampled as one ROI or partitioned ROIs.

## Memory, failures and runtime

ImageOperationLimits bounds new pixel payload; correction and LUT application
preserve source type/all planes, while pseudocolor uses 20 bytes per output
pixel. Fixed scalar computation needs no dynamic pixel scratch, so maxWorkBytes
may be zero. Allocation is still needed for raster metadata and owned pixels.
ColorPlanLimits separately bounds new immutable doubles and conservative
construction payload (twice the new payload). Old plans/owners, inputs, metadata,
scalar stack, allocator overhead, unreachable GC blocks and RSS are excluded.

Returned errors publish no partial owner and never change source pixels.
Allocation and cancellation-query exceptions propagate. Plan queries run after
snapshotting inputs; application queries are cooperative per row and before
publication. No real-time interruption, zero-allocation or general frame-rate
promise is made. See source Ddoc for the authoritative contracts.
