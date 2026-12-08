module watershed_positive;
import imagery.watershed;
import imagery.threshold : ThresholdInput;
import imagery.raster_ops : ImageOperationLimits;
import raster : RasterView,Region2D;
@safe void admitted(scope RasterView!double elevation,scope RasterView!uint markers)
{
    auto result=elevation.tryMarkerWatershedOwned(markers,Region2D(0,0,2,2),ThresholdInput.init,WatershedOptions.init,ImageOperationLimits(1024,4096));
    if(result.hasValue){auto owner=result.value();auto retained=owner;scope auto view=retained.view();}
}
