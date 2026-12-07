module mask_topology_borrow_escape;
import imagery.mask_topology;
import imagery.raster_ops;
import raster;
@safe RasterView!double forbidden(scope RasterView!ubyte source)
{
    auto result=source.tryDistanceTransformOwned(Region2D(0,0,1,1),MaskInput.init,DistanceOptions.init,ImageOperationLimits(4096,4096));
    auto owner=result.value();return owner.view;
}
