module color_ops_positive;
import imagery.color_ops;
import imagery.threshold : ThresholdInput;
import imagery.raster_ops : ImageOperationLimits;
import raster : RasterView,Region2D;
import std.meta : AliasSeq;
static foreach(T;AliasSeq!(ubyte,ushort,float,double))
{
 @safe void admitted(scope RasterView!T source,LutPlan lut,ColorLutPlan cube,PalettePlan palette)
 {
  const roi=Region2D(0,0,2,2);auto limits=ImageOperationLimits(4096,0);
  auto corrected=source.tryCorrectColorOwned(roi,ColorInput.init,ColorCorrection.init,limits);
  bool[3] selected=[true,true,true];auto numeric=source.tryApplyLutOwned(roi,selected[],lut,limits);
  auto mapped=source.tryApplyColorLutOwned(roi,ColorInput.init,cube,ColorGamut.clip,limits);
  auto pseudo=source.tryPseudocolorOwned(roi,ThresholdInput.init,palette,PseudocolorOptions.init,limits);
 }
}
