module raster_ops_borrow_escape;
import imagery.raster_ops;
import raster : RasterView, Region2D;
@safe RasterView!float escaped(scope RasterView!float source)
{
    auto result=source.tryResizeNearestOwned(Region2D(0,0,2,2),3,3,ImageOperationLimits(4096,0));
    scope auto owner=result.value();
    return owner.view(); // rejected: the owned result's borrow cannot escape its local owner
}
