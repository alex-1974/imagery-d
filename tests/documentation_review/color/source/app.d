module consumer;
import imagery.color_ops;
import imagery.raster_ops : ImageOperationLimits, ImageSampleDomain, RasterImageError;
import imagery.threshold : ThresholdInput, ThresholdSignal;
import raster : RasterLease, RasterView, OwnedByteResource, PlaneByteLayout,
    Region2D, tryAdoptMallocResource, tryImportOwnedRaster;
import core.stdc.stdlib : malloc, free;
import std.exception : enforce;
import std.stdio : writeln;

// Own initialized two-pixel interleaved fixtures through the documented raster API.
RasterLease!T fixture(T)(T[] values, size_t planes) @trusted
{
    const bytes=values.length*T.sizeof;
    auto memory=cast(T*)malloc(bytes); enforce(memory !is null);
    memory[0..values.length]=values[];
    OwnedByteResource resource;
    if (!tryAdoptMallocResource(memory,bytes,resource)) {free(memory);enforce(false);}
    PlaneByteLayout[] layouts;
    foreach(c;0..planes) layouts~=PlaneByteLayout(c*T.sizeof,bytes,planes*T.sizeof);
    RasterLease!T owner;
    enforce(tryImportOwnedRaster!T(resource,layouts,Region2D(0,0,2,1),owner).ok);
    return owner;
}
T sample(T)(RasterView!T view,size_t plane,size_t x) @safe
{ T value;enforce(view.trySample(plane,x,0,value));return value; }
void main() @safe
{
    auto source=fixture!ubyte([ubyte(255),0,0,7,0,255,0,9],4);
    auto cover=fixture!ubyte([ubyte(128),0],1);
    auto unavailable=fixture!ubyte([ubyte(0),1],1);
    const roi=Region2D(0,0,2,1);
    const pixels=ImageOperationLimits(8,0);
    const plans=ColorPlanLimits(192,384);
    ColorInput linearRGB;linearRGB.transfer=ColorTransfer.linear;

    ColorCorrection correction;correction.gains=[.5,1,1];
    auto correctedStatus=source.view.tryCorrectColorOwned(roi,linearRGB,correction,pixels);
    enforce(correctedStatus.hasValue);auto corrected=correctedStatus.value();
    assert(sample(corrected.view,0,0)==128&&sample(corrected.view,3,0)==7);
    auto preserveStatus=source.view.tryCorrectColorOwned(roi,linearRGB,correction,pixels,
        ColorMissing.preserve,cover.view,unavailable.view);
    enforce(preserveStatus.hasValue);auto preserved=preserveStatus.value();
    assert(sample(preserved.view,0,0)==255&&sample(preserved.view,1,1)==255);
    auto rejectStatus=source.view.tryCorrectColorOwned(roi,linearRGB,correction,pixels,
        ColorMissing.reject,cover.view,unavailable.view);
    assert(rejectStatus.hasError&&rejectStatus.error()==RasterImageError.invalidSample);
    auto shortStatus=source.view.tryCorrectColorOwned(roi,linearRGB,correction,ImageOperationLimits(7,0));
    assert(shortStatus.hasError&&shortStatus.error()==RasterImageError.budgetExceeded);

    LutOptions options;options.inputDomain=ImageSampleDomain.normalized;
    options.outputDomain=ImageSampleDomain.normalized;
    double[][] tables=[[1.,0.]];LutPlan lut;
    auto prepare=tables.tryPrepareLut(options,ColorPlanLimits(16,32),lut);enforce(prepare.hasValue);
    auto sharedLut=lut;assert(lut.isValid&&lut.payloadBytes==16);
    tables[0][]=0;
    auto denied=tables.tryPrepareLut(options,ColorPlanLimits.init,lut);
    assert(denied.hasError&&denied.error()==RasterImageError.budgetExceeded&&lut.isValid);
    bool[4] affected=[true,false,false,true];
    auto numericStatus=source.view.tryApplyLutOwned(roi,affected[],sharedLut,pixels);
    enforce(numericStatus.hasValue);auto numeric=numericStatus.value();
    assert(sample(numeric.view,0,0)==0&&sample(numeric.view,3,0)==248);
    assert(sample(numeric.view,1,1)==255);
    auto retainedStatus=source.view.tryApplyLutOwned(roi,affected[],lut,pixels);
    enforce(retainedStatus.hasValue);auto retained=retainedStatus.value();
    assert(sample(retained.view,0,0)==0);
    auto blendStatus=source.view.tryApplyLutOwned(roi,affected[],lut,pixels,ColorMissing.reject,cover.view);
    enforce(blendStatus.hasValue);auto blended=blendStatus.value();
    assert(sample(blended.view,0,0)==127&&sample(blended.view,0,1)==0);

    double[24] cube=0;
    foreach(b;0..2)foreach(g;0..2)foreach(r;0..2)
    { const i=3*(4*b+2*g+r);cube[i]=b;cube[i+1]=g;cube[i+2]=r; }
    ColorLutPlan colorLut;auto cp=cube[].tryPrepareColorLut(2,ColorTransfer.linear,plans,colorLut);
    enforce(cp.hasValue);assert(colorLut.payloadBytes==192);cube[]=0;
    auto colorStatus=source.view.tryApplyColorLutOwned(roi,linearRGB,colorLut,ColorGamut.clip,pixels);
    enforce(colorStatus.hasValue);auto color=colorStatus.value();
    assert(sample(color.view,0,0)==0&&sample(color.view,2,0)==255&&sample(color.view,3,0)==7);

    double[8] stops=[1.,0,0,0,0,0,1,1];PalettePlan palette;
    auto pp=stops[].tryPreparePalette(ColorPlanLimits(64,128),palette);enforce(pp.hasValue);
    assert(palette.payloadBytes==64);stops[]=0;
    ThresholdInput scalar;scalar.domain=ImageSampleDomain.normalized;
    auto ps=source.view.tryPseudocolorOwned(roi,scalar,palette,PseudocolorOptions.init,ImageOperationLimits(40,0));
    enforce(ps.hasValue);auto display=ps.value();
    assert(display.view.planeCount==5&&sample(display.view,2,0)==1&&sample(display.view,3,0)==1);
    foreach(c;0..4)assert(sample(display.view,c,1)==0);
    assert(sample(display.view,4,1)==1);
    auto membership=fixture!ubyte([ubyte(1),0],1);
    auto selectedStatus=source.view.tryPseudocolorOwned(roi,scalar,palette,PseudocolorOptions.init,
        ImageOperationLimits(40,0),membership.view);
    enforce(selectedStatus.hasValue);auto selected=selectedStatus.value();
    assert(sample(selected.view,3,0)==1);
    foreach(c;0..5)assert(sample(selected.view,c,1)==0);
    ThresholdInput luminance;luminance.signal=ThresholdSignal.srgbLuminance;
    auto ls=source.view.tryPseudocolorOwned(roi,luminance,palette,PseudocolorOptions.init,ImageOperationLimits(40,0));
    enforce(ls.hasValue);auto lum=ls.value();
    assert(sample(lum.view,4,0)==1&&sample(lum.view,4,1)==1);
    assert(sample(source.view,0,0)==255&&sample(source.view,3,1)==9);
    writeln("PASS: four public families, copied/shared plans, budgets, masks, alpha/availability");
}
