module review_public_positive;
import imagery.watershed;
import imagery.threshold : ThresholdInput;
import imagery.raster_ops : ImageOperationLimits;
import raster : RasterView,Region2D;
@safe auto retainedOutput(scope RasterView!double elevation,scope RasterView!uint markers) {
    auto status=elevation.tryMarkerWatershedOwned(markers,Region2D(0,0,1,1),ThresholdInput.init,WatershedOptions.init,ImageOperationLimits(12,37));
    return status.value();
}
