module threshold_unsupported;
import imagery.threshold;
import imagery.raster_ops;
import raster;
@safe void forbidden(scope RasterView!uint source)
{auto result=source.tryThresholdOwned(Region2D(0,0,1,1),ThresholdInput.init,ThresholdPredicate.init,ImageOperationLimits(4096,4096));}
