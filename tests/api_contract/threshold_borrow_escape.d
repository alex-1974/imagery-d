module threshold_borrow_escape;
import imagery.threshold;
import imagery.raster_ops;
import raster;
@safe RasterView!ubyte forbidden(scope RasterView!float source)
{
    auto result=source.tryThresholdOwned(Region2D(0,0,1,1),ThresholdInput.init,ThresholdPredicate.init,ImageOperationLimits(4096,4096));
    auto owner=result.value();return owner.view;
}
