module convolution_borrow_escape;
import imagery.convolution;
import imagery.raster_ops;
import raster;
@safe RasterView!float forbidden(scope RasterView!float source)
{
    bool[1] a=[true];double[1] k=[1];
    auto result=source.tryConvolveOwned(Region2D(0,0,1,1),a[],ConvolutionKernel(1,1,k[]),SpatialFilterOptions.init,ImageOperationLimits(4096,4096));
    auto owner=result.value();return owner.view;
}
