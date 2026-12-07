module color_ops_borrow_escape;
import imagery.color_ops;
import imagery.raster_ops;
import raster;
@safe RasterView!ubyte forbidden(scope RasterView!ubyte source)
{
 auto result=source.tryCorrectColorOwned(Region2D(0,0,1,1),ColorInput.init,ColorCorrection.init,ImageOperationLimits(4096,0));
 auto owner=result.value();return owner.view;
}
