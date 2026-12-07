module color_ops_unsupported;
import imagery.color_ops;
import imagery.raster_ops;
import raster;
@safe void forbidden(scope RasterView!uint source)
{auto result=source.tryCorrectColorOwned(Region2D(0,0,1,1),ColorInput.init,ColorCorrection.init,ImageOperationLimits(4096,0));}
