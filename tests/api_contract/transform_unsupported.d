module transform_unsupported;
import imagery.transform;
import imagery.raster_ops : ImageOperationLimits;
import raster : RasterView,Region2D;
void main() { auto forbidden=RasterView!uint.init.tryOrientOwned(Region2D(0,0,1,1),ImageOrientation.identity,ImageOperationLimits(100,100)); }
