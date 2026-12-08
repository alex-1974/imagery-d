module watershed_unsupported;
import imagery.watershed;
import imagery.threshold : ThresholdInput;
import imagery.raster_ops : ImageOperationLimits;
import raster : RasterView,Region2D;
@safe void forbidden(scope RasterView!uint source)
{auto result=source.tryMarkerWatershedOwned(source,Region2D(0,0,1,1),ThresholdInput.init,WatershedOptions.init,ImageOperationLimits(12,37));}
