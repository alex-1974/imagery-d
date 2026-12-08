module contours_unsupported;
import imagery.contours;
import imagery.threshold : ThresholdInput;
import raster : RasterView,Region2D;
@safe void forbidden(scope RasterView!uint source)
{auto result=source.tryIsolinesOwned(Region2D(0,0,1,1),ThresholdInput.init,IsolineOptions.init,ContourLimits.init);}
